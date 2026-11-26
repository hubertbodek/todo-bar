import AppKit
import Observation
import ServiceManagement
import TodoCore

@MainActor
@Observable
final class AppModel {
    private(set) var todos: [Todo] = []
    var lastError: String?

    let store: TodoStore
    @ObservationIgnored private var watcher: DirectoryWatcher?

    init(store: TodoStore = TodoStore()) {
        self.store = store
        reload()
        // Agents write through the MCP server in another process; pick their changes up live.
        watcher = DirectoryWatcher(url: store.directoryURL) { [weak self] in
            self?.reload()
        }
    }

    // MARK: - Derived

    func open(_ bucket: Bucket) -> [Todo] {
        todos.filter { !$0.done && $0.bucket == bucket }
    }

    var completed: [Todo] { todos.filter(\.done) }
    var nowCount: Int { open(.now).count }

    // MARK: - Actions

    func reload() {
        do {
            let fresh = TodoStore.sorted(try store.load())
            if fresh != todos { todos = fresh }
            lastError = nil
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

    func reorder(id: String, to bucket: Bucket, before beforeID: String?) {
        perform { try $0.move(id: id, to: bucket, before: beforeID) }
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

    // MARK: - Integrations

    /// The MCP binary shipped inside the app bundle (or next to the app binary during `swift run`).
    var mcpBinaryPath: String {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/todo-bar-mcp")
        if FileManager.default.fileExists(atPath: bundled.path) { return bundled.path }
        return Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("todo-bar-mcp").path
    }

    var claudeCommand: String {
        "claude mcp add --scope user todo-bar -- \"\(mcpBinaryPath)\""
    }

    var mcpJSONConfig: String {
        """
        {
          "mcpServers": {
            "todo-bar": { "command": "\(mcpBinaryPath)" }
          }
        }
        """
    }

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
