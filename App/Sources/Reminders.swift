import AppKit
import SwiftUI
import TodoCore
import UserNotifications

// MARK: - Notifications

/// Posts at most one Agido notification at a time. A new reminder replaces the previous
/// notification instead of stacking up, it never plays a sound, and it disappears from
/// Notification Center once the list has been opened.
final class ReminderNotifier: NSObject, UNUserNotificationCenterDelegate {
    enum Action {
        case open
        case done(String)
        case inAnHour(String)
        case tomorrow(String)
    }

    static let shared = ReminderNotifier()

    private static let requestID = "agido.reminders"
    private static let singleCategory = "REMINDER"
    private static let groupCategory = "REMINDERS"

    @MainActor var onAction: ((Action) -> Void)?

    /// `UNUserNotificationCenter` needs a bundle; outside the .app (e.g. previews) we stay quiet.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    func activate() {
        guard let center else { return }
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.singleCategory, actions: [
                UNNotificationAction(identifier: "DONE", title: "Done"),
                UNNotificationAction(identifier: "IN_AN_HOUR", title: "In 1 hour"),
                UNNotificationAction(identifier: "TOMORROW", title: "Tomorrow"),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.groupCategory, actions: [], intentIdentifiers: []),
        ])
    }

    /// Asked the first time someone sets a reminder, not at launch.
    func requestAuthorization() {
        center?.requestAuthorization(options: [.alert]) { _, _ in }
    }

    /// One notification summing up every reminder the user hasn't seen yet.
    @MainActor
    func show(_ todos: [Todo]) {
        guard let center, let first = todos.first else { return }
        let title: String, body: String, category: String
        let todoID: String?
        if todos.count == 1 {
            title = Self.plain(first.title)
            body = first.remindedAt.map { "Reminder · \(ReminderText.time($0))" } ?? "Reminder"
            category = Self.singleCategory
            todoID = first.id
        } else {
            title = "\(todos.count) todos are due"
            let shown = todos.prefix(4).map { "• " + Self.plain($0.title) }
            body = (shown + (todos.count > 4 ? ["and \(todos.count - 4) more"] : [])).joined(separator: "\n")
            category = Self.groupCategory
            todoID = nil
        }

        center.getNotificationSettings { settings in
            let post = {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.categoryIdentifier = category
                content.threadIdentifier = Self.requestID
                content.interruptionLevel = .active
                if let todoID { content.userInfo = ["id": todoID] }
                center.add(UNNotificationRequest(identifier: Self.requestID, content: content, trigger: nil))
            }
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                post()
            case .notDetermined:
                center.requestAuthorization(options: [.alert]) { granted, _ in if granted { post() } }
            default:
                break // Denied: the menu bar icon is enough.
            }
        }
    }

    func clear() {
        center?.removeDeliveredNotifications(withIdentifiers: [Self.requestID])
    }

    private static func plain(_ markdown: String) -> String {
        (try? AttributedString(markdown: markdown)).map { String($0.characters) } ?? markdown
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = response.notification.request.content.userInfo["id"] as? String
        let action: Action = switch (response.actionIdentifier, id) {
        case ("DONE", let id?): .done(id)
        case ("IN_AN_HOUR", let id?): .inAnHour(id)
        case ("TOMORROW", let id?): .tomorrow(id)
        default: .open
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onAction?(action) }
        }
        completionHandler()
    }
}

// MARK: - Menu bar window

@MainActor
enum MenuBarPopover {
    /// `MenuBarExtra` has no API to open its window, so click its status item button.
    static func open() {
        for window in NSApp.windows {
            if let content = window.contentView, let button = statusButton(in: content) {
                button.performClick(nil)
                return
            }
        }
    }

    private static func statusButton(in view: NSView) -> NSStatusBarButton? {
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let button = statusButton(in: subview) { return button }
        }
        return nil
    }
}

/// Reports whether the window hosting this view is on screen.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityView {
        VisibilityView(onChange: onChange)
    }

    func updateNSView(_ view: VisibilityView, context: Context) {
        view.onChange = onChange
    }

    final class VisibilityView: NSView {
        var onChange: (Bool) -> Void
        private var observers: [NSObjectProtocol] = []

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                })
            }
            report()
        }

        private func report() {
            guard let window else { return }
            let visible = window.isVisible && window.occlusionState.contains(.visible)
            // Never change model state in the middle of a view update.
            DispatchQueue.main.async { [onChange] in onChange(visible) }
        }

        deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }
    }
}

// MARK: - Formatting

enum ReminderText {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "15:30", "Tomorrow 9:00", "Fri 9:00", "3 Dec 9:00".
    static func short(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch days(from: now, to: date, calendar: calendar) {
        case 0: time(date)
        case 1: "Tomorrow \(time(date))"
        case 2..<7: "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time(date))"
        default: "\(date.formatted(.dateTime.day().month(.abbreviated))) \(time(date))"
        }
    }

    /// Right-hand column of the picker: the time for today and tomorrow, else weekday and time.
    static func presetDetail(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        days(from: now, to: date, calendar: calendar) <= 1
            ? time(date)
            : "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time(date))"
    }

    static func full(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    private static func days(from now: Date, to date: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }
}

// MARK: - Picker

/// The "Remind me" popover: quick choices that fit the time of day, plus a typed time.
struct ReminderPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.snapshot) private var snapshot
    let todo: Todo
    var focusField = false
    let dismiss: () -> Void

    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        let now = Date()
        let resolved = model.resolveReminder(text, now: now)
        VStack(alignment: .leading, spacing: 1) {
            if let header {
                Text(header)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 3)
            }
            ForEach(model.reminderPresets(now: now)) { preset in
                PickerRow(title: preset.title, detail: ReminderText.presetDetail(preset.date, now: now)) {
                    pick(preset.date)
                }
            }
            Divider().padding(.vertical, 4)
            TextField("Custom: fri 14:00, tomorrow 10, in 2h", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onSubmit { if let resolved { pick(resolved.date) } }
                .padding(.horizontal, 4)
            if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                Group {
                    if let resolved {
                        Text("⏰ \(ReminderText.full(resolved.date))")
                            .foregroundStyle(Color.accentColor)
                        if resolved.moved {
                            Text("Moved to the next work hours")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Try “fri 14:00”, “tomorrow 10” or “in 2h”")
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.top, 3)
            }
            if todo.remindAt != nil || todo.isDue {
                Divider().padding(.vertical, 4)
                PickerRow(title: todo.isDue ? "Dismiss reminder" : "Clear reminder") {
                    model.clearReminder(todo)
                    dismiss()
                }
            }
        }
        .padding(6)
        .frame(width: 250)
        .onAppear {
            if focusField { fieldFocused = true }
            if let snapshot { text = snapshot.reminderText }
        }
    }

    private var header: String? {
        if let remindAt = todo.remindAt { return "Reminds \(ReminderText.short(remindAt))" }
        if todo.isDue, let remindedAt = todo.remindedAt { return "Was due \(ReminderText.short(remindedAt))" }
        return nil
    }

    private func pick(_ date: Date) {
        model.remind(todo, at: date)
        dismiss()
    }
}

/// A menu-like row: title on the left, detail on the right, accent highlight on hover.
struct PickerRow: View {
    let title: String
    var detail: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 16)
                if let detail {
                    Text(detail)
                        .monospacedDigit()
                        .foregroundStyle(hovering ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                }
            }
            .foregroundStyle(hovering ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
