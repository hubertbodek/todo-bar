import Foundation

public enum TodoStoreError: Error, LocalizedError, Equatable {
    case notFound(String)
    case ambiguous(String, [String])
    case invalid(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let id): "No todo with id '\(id)'."
        case .ambiguous(let id, let matches): "Id '\(id)' matches several todos: \(matches.joined(separator: ", "))."
        case .invalid(let message): message
        case .io(let message): message
        }
    }
}

/// The single source of truth: a JSON file shared by the menu bar app and the MCP server.
///
/// Every read-modify-write runs under an exclusive `flock` on a sidecar lock file, so the
/// app and any number of agent processes can write at the same time without losing updates.
/// Writes are atomic (temp file + rename); the app watches the directory to pick them up.
public final class TodoStore: @unchecked Sendable {
    public let fileURL: URL
    public var directoryURL: URL { fileURL.deletingLastPathComponent() }
    private var lockURL: URL { directoryURL.appendingPathComponent(".todos.lock") }

    /// `$AGIDO_STORE` if set, else `~/Library/Application Support/Agido/todos.json`.
    public static var defaultFileURL: URL {
        if let path = ProcessInfo.processInfo.environment["AGIDO_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Agido/todos.json")
    }

    public init(fileURL: URL = TodoStore.defaultFileURL) {
        self.fileURL = fileURL
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    public func load() throws -> [Todo] {
        try withLock { try read() }
    }

    /// Runs `body` on the current todos under the lock and saves the result.
    /// Nothing is written if `body` throws.
    @discardableResult
    public func mutate<T>(_ body: (inout [Todo]) throws -> T) throws -> T {
        try withLock {
            var todos = try read()
            let result = try body(&todos)
            try write(todos)
            return result
        }
    }

    // MARK: - File access

    private struct StoreFile: Codable {
        var version: Int? = 1
        var todos: [Todo]
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private func read() throws -> [Todo] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x09 || $0 == 0x0D }) { return [] }
        do {
            return try Self.decoder.decode(StoreFile.self, from: data).todos
        } catch {
            throw TodoStoreError.io("Could not parse \(fileURL.path): \(error)")
        }
    }

    private func write(_ todos: [Todo]) throws {
        let data = try Self.encoder.encode(StoreFile(todos: todos))
        try data.write(to: fileURL, options: .atomic)
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { throw TodoStoreError.io("Could not open lock file \(lockURL.path) (errno \(errno)).") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw TodoStoreError.io("Could not lock \(lockURL.path) (errno \(errno)).") }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}

// MARK: - Operations

public enum TodoStatusFilter: String, Sendable {
    case open, done, all
}

extension TodoStore {
    @discardableResult
    public func add(_ drafts: [TodoDraft]) throws -> [Todo] {
        for draft in drafts where draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw TodoStoreError.invalid("A todo needs a non-empty title.")
        }
        return try mutate { todos in
            var ids = Set(todos.map(\.id))
            var added: [Todo] = []
            let now = Date()
            for draft in drafts {
                let id = Self.makeID(avoiding: ids)
                ids.insert(id)
                // A todo with a reminder waits in Later until it's due.
                let bucket = draft.remindAt == nil ? draft.bucket : .later
                let maxOrder = (todos + added).filter { $0.bucket == bucket }.map(\.order).max() ?? 0
                added.append(Todo(
                    id: id,
                    title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    notes: draft.notes.flatMap { $0.isEmpty ? nil : $0 },
                    bucket: bucket,
                    links: draft.links,
                    tags: draft.tags,
                    source: draft.source.flatMap { $0.isEmpty ? nil : $0 },
                    order: maxOrder + 1,
                    createdAt: now,
                    updatedAt: now,
                    remindAt: draft.remindAt
                ))
            }
            todos.append(contentsOf: added)
            return added
        }
    }

    @discardableResult
    public func update(id: String, _ patch: TodoPatch) throws -> Todo {
        try mutate { todos in
            let index = try Self.resolve(id, in: todos)
            var todo = todos[index]
            if let title = patch.title {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw TodoStoreError.invalid("Title cannot be empty.") }
                todo.title = trimmed
            }
            if let notes = patch.notes { todo.notes = notes.isEmpty ? nil : notes }
            if let source = patch.source { todo.source = source.isEmpty ? nil : source }
            if let tags = patch.tags { todo.tags = tags }
            if let links = patch.links { todo.links = links }
            for link in patch.addLinks where !todo.links.contains(where: { $0.url == link.url }) {
                todo.links.append(link)
            }
            if let bucket = patch.bucket, bucket != todo.bucket {
                todo.bucket = bucket
                todo.order = Self.endOrder(of: bucket, in: todos)
                Self.applyBucketChange(to: &todo)
            }
            if let focus = patch.focus {
                if focus {
                    if todo.bucket != .now {
                        todo.bucket = .now
                        todo.order = Self.endOrder(of: .now, in: todos)
                        Self.applyBucketChange(to: &todo)
                    }
                    if todo.focusedAt == nil { todo.focusedAt = Date() }
                } else {
                    todo.focusedAt = nil
                }
            }
            switch patch.remindAt {
            case .set(let date)?:
                todo.remindAt = date
                todo.remindedAt = nil
                todo.focusedAt = nil
                if todo.bucket != .later {
                    todo.bucket = .later
                    todo.order = Self.endOrder(of: .later, in: todos)
                }
            case .clear?:
                todo.remindAt = nil
                todo.remindedAt = nil
            case nil:
                break
            }
            if let done = patch.done, done != todo.done {
                todo.done = done
                todo.completedAt = done ? Date() : nil
                if done {
                    todo.remindAt = nil
                    todo.remindedAt = nil
                    todo.focusedAt = nil
                }
            }
            todo.updatedAt = Date()
            todos[index] = todo
            return todo
        }
    }

    @discardableResult
    public func setDone(id: String, _ done: Bool = true) throws -> Todo {
        try update(id: id, TodoPatch(done: done))
    }

    @discardableResult
    public func delete(id: String) throws -> Todo {
        try mutate { todos in
            let index = try Self.resolve(id, in: todos)
            return todos.remove(at: index)
        }
    }

    /// Deletes every completed todo. Returns how many were removed.
    @discardableResult
    public func clearCompleted() throws -> Int {
        try mutate { todos in
            let before = todos.count
            todos.removeAll(where: \.done)
            return before - todos.count
        }
    }

    /// Moves `id` to sit right before `beforeID` (or to the end of its group when `beforeID` is nil).
    /// The group is Focus when `focused` is true (always in Now), otherwise the rest of `bucket`.
    public func move(id: String, to bucket: Bucket, focused: Bool = false, before beforeID: String?) throws {
        let bucket = focused ? .now : bucket
        try mutate { todos in
            let index = try Self.resolve(id, in: todos)
            let siblings = todos.filter { $0.bucket == bucket && !$0.done && $0.isFocused == focused && $0.id != todos[index].id }
                .sorted { $0.order < $1.order }
            var newOrder: Double
            if let beforeID, let pos = siblings.firstIndex(where: { $0.id == beforeID }) {
                let next = siblings[pos].order
                let prev = pos > 0 ? siblings[pos - 1].order : next - 2
                newOrder = (prev + next) / 2
            } else {
                newOrder = (siblings.last?.order ?? 0) + 1
            }
            if todos[index].bucket != bucket {
                todos[index].bucket = bucket
                Self.applyBucketChange(to: &todos[index])
            }
            if focused {
                if todos[index].focusedAt == nil { todos[index].focusedAt = Date() }
            } else {
                todos[index].focusedAt = nil
            }
            todos[index].order = newOrder
            todos[index].updatedAt = Date()
        }
    }

    /// Moves every todo whose reminder time has come to the top of Now and marks it as due.
    /// Returns the todos it moved, latest reminder first. Writes nothing when none are due.
    @discardableResult
    public func fireDueReminders(now: Date = Date()) throws -> [Todo] {
        guard try load().contains(where: { $0.reminderIsDue(at: now) }) else { return [] }
        return try mutate { todos in
            let due = todos.indices
                .filter { todos[$0].reminderIsDue(at: now) }
                .sorted { todos[$0].remindAt! < todos[$1].remindAt! }
            // Top of Now, under Focus: reminders never put a todo in Focus.
            var top = todos.filter { $0.bucket == .now && !$0.done && !$0.isFocused }.map(\.order).min() ?? 1
            var fired: [Todo] = []
            for index in due {
                top -= 1
                todos[index].bucket = .now
                todos[index].order = top
                todos[index].remindedAt = todos[index].remindAt
                todos[index].remindAt = nil
                todos[index].focusedAt = nil
                todos[index].updatedAt = now
                fired.insert(todos[index], at: 0)
            }
            return fired
        }
    }

    public func list(status: TodoStatusFilter = .open, bucket: Bucket? = nil, focused: Bool? = nil, query: String? = nil) throws -> [Todo] {
        let query = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return Self.sorted(try load()).filter { todo in
            switch status {
            case .open: if todo.done { return false }
            case .done: if !todo.done { return false }
            case .all: break
            }
            if let bucket, todo.bucket != bucket { return false }
            if let focused, todo.isFocused != focused { return false }
            if let query, !query.isEmpty {
                let haystack = ([todo.title, todo.notes ?? "", todo.source ?? ""] + todo.tags + todo.links.map(\.url) + todo.links.compactMap(\.title))
                    .joined(separator: "\n").lowercased()
                if !haystack.contains(query) { return false }
            }
            return true
        }
    }

    // MARK: - Helpers

    /// Open todos first (now, then later), then done todos, most recently completed first.
    /// Inside Now, Focus comes first. Inside a bucket, todos with a reminder come first, soonest first;
    /// the rest keep their manual order.
    public static func sorted(_ todos: [Todo]) -> [Todo] {
        let bucketRank: [Bucket: Int] = [.now: 0, .later: 1]
        return todos.sorted { a, b in
            if a.done != b.done { return !a.done }
            if a.done { return (a.completedAt ?? .distantPast) > (b.completedAt ?? .distantPast) }
            if a.bucket != b.bucket { return bucketRank[a.bucket]! < bucketRank[b.bucket]! }
            if a.isFocused != b.isFocused { return a.isFocused }
            switch (a.remindAt, b.remindAt) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: break
            }
            if a.order != b.order { return a.order < b.order }
            return a.createdAt < b.createdAt
        }
    }

    static func endOrder(of bucket: Bucket, in todos: [Todo]) -> Double {
        (todos.filter { $0.bucket == bucket }.map(\.order).max() ?? 0) + 1
    }

    /// A todo moved by hand to another bucket loses its due marker; moved to Now, it also loses its
    /// reminder; moved to Later, it leaves Focus.
    static func applyBucketChange(to todo: inout Todo) {
        todo.remindedAt = nil
        if todo.bucket == .now { todo.remindAt = nil } else { todo.focusedAt = nil }
    }

    /// Exact id match, or a unique prefix (agents sometimes truncate ids).
    static func resolve(_ id: String, in todos: [Todo]) throws -> Int {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = todos.firstIndex(where: { $0.id == id }) { return exact }
        let matches = todos.indices.filter { !id.isEmpty && todos[$0].id.hasPrefix(id) }
        if matches.count == 1 { return matches[0] }
        if matches.isEmpty { throw TodoStoreError.notFound(id) }
        throw TodoStoreError.ambiguous(id, matches.map { todos[$0].id })
    }

    private static let idAlphabet = Array("23456789abcdefghjkmnpqrstuvwxyz")

    static func makeID(avoiding existing: Set<String>) -> String {
        while true {
            let id = String((0..<5).map { _ in idAlphabet.randomElement()! })
            if !existing.contains(id) { return id }
        }
    }
}
