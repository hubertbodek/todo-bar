import AppKit
import Observation
import ServiceManagement
import TodoCore

@MainActor
@Observable
final class AppModel {
    private(set) var todos: [Todo] = []
    var lastError: String?

    /// Todos whose reminder went off while the list was closed. Drives the menu bar bell.
    private(set) var unseenReminderIDs: Set<String> = []
    /// Whether the menu bar window is on screen. Opening it counts as seeing the reminders.
    var popoverVisible = false {
        didSet { if popoverVisible, !oldValue { markRemindersSeen() } }
    }
    var notificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: Self.notificationsKey) }
    }
    var workHoursOnly: Bool {
        didSet { UserDefaults.standard.set(workHoursOnly, forKey: Self.workHoursKey) }
    }

    let store: TodoStore
    let mcp: MCPHost
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored private var reminderTimer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private let notifier = ReminderNotifier.shared

    private static let notificationsKey = "reminderNotifications"
    private static let workHoursKey = "reminderWorkHoursOnly"

    /// `live: false` is for snapshots: no MCP server, notifications or file watching.
    init(store: TodoStore = TodoStore(), live: Bool = true) {
        self.store = store
        let defaults = UserDefaults.standard
        notificationsEnabled = defaults.object(forKey: Self.notificationsKey) as? Bool ?? true
        workHoursOnly = defaults.object(forKey: Self.workHoursKey) as? Bool ?? true
        mcp = MCPHost(store: store, startServer: live)
        reload()
        guard live else { return }
        notifier.activate()
        notifier.onAction = { [weak self] in self?.handle($0) }
        // The MCP server writes from its own queue, and people may edit the file by hand.
        watcher = DirectoryWatcher(url: store.directoryURL) { [weak self] in
            self?.reload()
        }
        // Timers don't run while the Mac sleeps; catch up on anything that came due.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkReminders() }
        }
    }

    // MARK: - Derived

    func open(_ bucket: Bucket) -> [Todo] {
        todos.filter { !$0.done && $0.bucket == bucket }
    }

    /// Open todos in one section of the list. Now excludes what's in Focus.
    func items(_ section: ListSection) -> [Todo] {
        switch section {
        case .focus: todos.filter(\.isFocused)
        case .now: open(.now).filter { !$0.isFocused }
        case .later: open(.later)
        }
    }

    var completed: [Todo] { todos.filter(\.done) }
    var nowCount: Int { open(.now).count }

    // MARK: - Actions

    func reload() {
        do {
            let fresh = TodoStore.sorted(try store.load())
            if fresh != todos { todos = fresh }
            lastError = nil
            scheduleReminderCheck()
            pruneUnseenReminders()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func add(_ text: String) {
        var title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var bucket = Bucket.now
        // "later: something" files straight into Later.
        if title.lowercased().hasPrefix("later:") {
            bucket = .later
            title = String(title.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        }
        guard !title.isEmpty else { return }
        perform { try $0.add([TodoDraft(title: title, bucket: bucket, source: "Added by hand")]) }
    }

    func toggle(_ todo: Todo) {
        perform { try $0.setDone(id: todo.id, !todo.done) }
    }

    func move(_ todo: Todo, to bucket: Bucket) {
        perform { try $0.update(id: todo.id, TodoPatch(bucket: bucket)) }
    }

    func reorder(id: String, to section: ListSection, before beforeID: String?) {
        perform { try $0.move(id: id, to: section.bucket, focused: section == .focus, before: beforeID) }
    }

    func setFocus(_ todo: Todo, _ focused: Bool) {
        perform { try $0.update(id: todo.id, TodoPatch(focus: focused)) }
    }

    func update(_ todo: Todo, _ patch: TodoPatch) {
        perform { try $0.update(id: todo.id, patch) }
    }

    func delete(_ todo: Todo) {
        perform { try $0.delete(id: todo.id) }
    }

    func clearCompleted() {
        perform { try $0.clearCompleted() }
    }

    private func perform(_ action: (TodoStore) throws -> Any) {
        do {
            _ = try action(store)
            reload()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Reminders

    var hasUnseenReminders: Bool { !unseenReminderIDs.isEmpty }

    var workHours: WorkHours? { workHoursOnly ? .standard : nil }

    func reminderPresets(now: Date = Date()) -> [ReminderPreset] {
        ReminderPreset.presets(now: now, workHours: workHours)
    }

    /// A typed time, moved into work hours when needed.
    func resolveReminder(_ text: String, now: Date = Date()) -> (date: Date, moved: Bool)? {
        guard let date = ReminderParser.parse(text, now: now) else { return nil }
        let clamped = workHours?.clamp(date, calendar: .current) ?? date
        return (clamped, clamped != date)
    }

    func remind(_ todo: Todo, at date: Date) {
        remind(id: todo.id, at: date)
        if notificationsEnabled { notifier.requestAuthorization() }
    }

    func clearReminder(_ todo: Todo) {
        perform { try $0.update(id: todo.id, TodoPatch(remindAt: .clear)) }
    }

    private func remind(id: String, at date: Date) {
        perform { try $0.update(id: id, TodoPatch(remindAt: .set(date))) }
    }

    /// Moves due todos to Now and, if the list is closed, rings the bell and posts one notification.
    func checkReminders() {
        do {
            let fired = try store.fireDueReminders(now: Date())
            reload()
            guard !fired.isEmpty, !popoverVisible else { return }
            unseenReminderIDs.formUnion(fired.map(\.id))
            if notificationsEnabled {
                notifier.show(todos.filter { unseenReminderIDs.contains($0.id) })
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// One timer for the next reminder, rebuilt on every reload.
    private func scheduleReminderCheck() {
        reminderTimer?.invalidate()
        reminderTimer = nil
        guard let next = todos.filter({ !$0.done }).compactMap(\.remindAt).min() else { return }
        let timer = Timer(timeInterval: max(next.timeIntervalSinceNow, 0) + 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkReminders() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        reminderTimer = timer
    }

    private func markRemindersSeen() {
        unseenReminderIDs = []
        notifier.clear()
    }

    /// Forget reminders that were dealt with elsewhere (e.g. completed by an agent).
    private func pruneUnseenReminders() {
        let due = Set(todos.filter(\.isDue).map(\.id))
        let remaining = unseenReminderIDs.intersection(due)
        guard remaining != unseenReminderIDs else { return }
        unseenReminderIDs = remaining
        if remaining.isEmpty { notifier.clear() }
    }

    private func handle(_ action: ReminderNotifier.Action) {
        let calendar = Calendar.current
        switch action {
        case .open:
            if !popoverVisible { MenuBarPopover.open() }
        case .done(let id):
            perform { try $0.setDone(id: id) }
        case .inAnHour(let id):
            let date = Date().addingTimeInterval(3600)
            remind(id: id, at: workHours?.clamp(date, calendar: calendar) ?? date)
        case .tomorrow(let id):
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
            let date = workHours?.nextStart(onOrAfter: tomorrow, calendar: calendar)
                ?? calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)!
            remind(id: id, at: date)
        }
    }

    // MARK: - Integrations

    func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    func revealStore() {
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
    }

    // MARK: - Launch at login

    var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                lastError = "Launch at login: \(error.localizedDescription)"
            }
        }
    }
}

/// The list's sections, top to bottom. Focus is the part of Now the user is working on.
enum ListSection: Hashable {
    case focus, now, later

    var bucket: Bucket { self == .later ? .later : .now }

    var title: String {
        switch self {
        case .focus: "Focus"
        case .now: "Now"
        case .later: "Later"
        }
    }
}

/// Fires `onChange` (debounced, on the main actor) when entries in a directory change.
/// Atomic writes rename a temp file over `todos.json`, which shows up as a directory write.
final class DirectoryWatcher {
    private let source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    init(url: URL, onChange: @escaping @MainActor () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            source = nil
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend], queue: .main)
        self.source = source
        source.setEventHandler { [weak self] in
            self?.pending?.cancel()
            let work = DispatchWorkItem { MainActor.assumeIsolated { onChange() } }
            self?.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
        }
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit {
        source?.cancel()
    }
}
