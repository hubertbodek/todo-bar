import Foundation
import TodoCore

/// MCP request handling (JSON-RPC 2.0). Transport-agnostic: `handle(_:)` is a pure
/// request → response function; `MCPHTTPHandler` puts it on HTTP.
public final class MCPServer: Sendable {
    public static let serverName = "agido"
    public static let serverVersion = "0.4.0"
    static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    let store: TodoStore

    public init(store: TodoStore) {
        self.store = store
    }

    public func handle(_ message: JSONValue) -> JSONValue? {
        guard case .object(let object) = message else {
            return Self.error(id: .null, code: -32600, message: "Invalid request")
        }
        guard let id = object["id"] else { return nil } // notification (e.g. notifications/initialized)
        guard let method = object["method"]?.stringValue else {
            // A response to something we never sent, or garbage. Nothing sensible to reply to responses.
            return object["result"] != nil || object["error"] != nil
                ? nil
                : Self.error(id: id, code: -32600, message: "Invalid request")
        }
        let params = object["params"] ?? [:]

        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.stringValue ?? ""
            let version = Self.supportedProtocolVersions.contains(requested) ? requested : Self.supportedProtocolVersions[0]
            return Self.result(id: id, [
                "protocolVersion": .string(version),
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": .string(Self.serverName), "version": .string(Self.serverVersion)],
                "instructions": .string(Self.instructions),
            ])
        case "ping":
            return Self.result(id: id, [:])
        case "tools/list":
            return Self.result(id: id, ["tools": .array(Self.tools)])
        case "tools/call":
            guard let name = params["name"]?.stringValue else {
                return Self.error(id: id, code: -32602, message: "tools/call needs a tool name")
            }
            return Self.result(id: id, callTool(name, arguments: params["arguments"]?.objectValue ?? [:]))
        default:
            return Self.error(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tools

    func callTool(_ name: String, arguments args: [String: JSONValue]) -> JSONValue {
        do {
            switch name {
            case "list_todos":
                let status = try args["status"]?.stringValue.map { raw -> TodoStatusFilter in
                    guard let s = TodoStatusFilter(rawValue: raw) else { throw ToolError("status must be open, done or all") }
                    return s
                } ?? .open
                let todos = try store.list(
                    status: status,
                    bucket: try bucket(args["bucket"]),
                    focused: args["focused"]?.boolValue,
                    query: args["query"]?.stringValue
                )
                return Self.toolText(Self.encode(ListPayload(todos)))
            case "add_todos":
                guard let items = args["todos"]?.arrayValue, !items.isEmpty else { throw ToolError("todos must be a non-empty array") }
                let drafts = try items.map { item -> TodoDraft in
                    guard let title = item["title"]?.stringValue else { throw ToolError("every todo needs a title") }
                    return TodoDraft(
                        title: title,
                        notes: item["notes"]?.stringValue,
                        bucket: try bucket(item["bucket"]) ?? .now,
                        links: try links(item["links"]) ?? [],
                        tags: strings(item["tags"]) ?? [],
                        source: item["source"]?.stringValue,
                        remindAt: try reminderDate(item["remind_at"])
                    )
                }
                return Self.toolText(Self.encode(ListPayload(try store.add(drafts))))
            case "update_todo":
                let id = try requireID(args)
                let patch = TodoPatch(
                    title: args["title"]?.stringValue,
                    notes: args["notes"]?.stringValue,
                    bucket: try bucket(args["bucket"]),
                    done: args["done"]?.boolValue,
                    links: try links(args["links"]),
                    addLinks: try links(args["add_links"]) ?? [],
                    tags: strings(args["tags"]),
                    source: args["source"]?.stringValue,
                    remindAt: try reminderChange(args["remind_at"]),
                    focus: args["focus"]?.boolValue
                )
                return Self.toolText(Self.encode(try store.update(id: id, patch)))
            case "complete_todo":
                let todo = try store.setDone(id: try requireID(args), args["done"]?.boolValue ?? true)
                return Self.toolText(Self.encode(todo))
            case "delete_todo":
                let todo = try store.delete(id: try requireID(args))
                return Self.toolText("Deleted \(todo.id): \(todo.title)")
            default:
                return Self.toolText("Unknown tool: \(name)", isError: true)
            }
        } catch {
            return Self.toolText((error as? LocalizedError)?.errorDescription ?? "\(error)", isError: true)
        }
    }

    private struct ToolError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private func requireID(_ args: [String: JSONValue]) throws -> String {
        guard let id = args["id"]?.stringValue, !id.isEmpty else { throw ToolError("id is required") }
        return id
    }

    private func bucket(_ value: JSONValue?) throws -> Bucket? {
        guard let raw = value?.stringValue else { return nil }
        guard let bucket = Bucket(rawValue: raw.lowercased()) else { throw ToolError("bucket must be 'now' or 'later'") }
        return bucket
    }

    private func reminderDate(_ value: JSONValue?) throws -> Date? {
        guard let raw = value?.stringValue, !raw.isEmpty else { return nil }
        guard let date = ReminderParser.parseISO(raw) else {
            throw ToolError("remind_at must be an ISO 8601 date-time, e.g. 2026-11-28T09:00:00+01:00")
        }
        return date
    }

    /// An empty string clears the reminder.
    private func reminderChange(_ value: JSONValue?) throws -> ReminderChange? {
        guard let raw = value?.stringValue else { return nil }
        if raw.trimmingCharacters(in: .whitespaces).isEmpty { return .clear }
        return .set(try reminderDate(value)!)
    }

    private func strings(_ value: JSONValue?) -> [String]? {
        value?.arrayValue?.compactMap(\.stringValue)
    }

    /// Accepts `[{url, title?}]` or plain `["https://…"]`.
    private func links(_ value: JSONValue?) throws -> [TodoLink]? {
        guard let array = value?.arrayValue else { return nil }
        return try array.map { item in
            if let url = item.stringValue { return TodoLink(url: url) }
            guard let url = item["url"]?.stringValue else { throw ToolError("each link needs a url") }
            return TodoLink(url: url, title: item["title"]?.stringValue)
        }
    }

    private struct ListPayload: Encodable {
        let count: Int
        let todos: [Todo]
        init(_ todos: [Todo]) {
            self.count = todos.count
            self.todos = todos
        }
    }

    private static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: (try? encoder.encode(value)) ?? Data(), as: UTF8.self)
    }

    // MARK: - JSON-RPC helpers

    static func result(id: JSONValue, _ result: JSONValue) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func error(id: JSONValue, code: Int, message: String) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "error": ["code": .int(code), "message": .string(message)]]
    }

    static func toolText(_ text: String, isError: Bool = false) -> JSONValue {
        ["content": [["type": "text", "text": .string(text)]], "isError": .bool(isError)]
    }

    // MARK: - Schema

    static let instructions = """
    Agido is the user's personal work todo list, shown in their macOS menu bar. \
    Use it when the user asks you to note, track or remind them of something, or to turn meeting notes, \
    reviews or threads into action items. Check list_todos before adding to avoid duplicates. \
    Titles are one short imperative line (inline markdown allowed, written in the user's language). \
    Put context in notes (markdown). Attach every relevant URL (GitHub PRs/issues, Linear issues, Slack \
    threads, Fireflies timestamps, T3 threads, docs) in links with a short title; the app renders them as \
    one-click chips. bucket 'now' = to do today/next, 'later' = not now (backlog, or waiting for a reminder). \
    Set source to where the todo came from (e.g. "Daily 2026-11-26"). When the user asks to be reminded \
    at a time, set remind_at: the todo waits in Later and comes back to the top of Now at that time, with a \
    quiet notification. Don't set remind_at unless the user asks for a reminder. \
    Focus is the few Now todos the user is working on right now (focusedAt is set); the user picks them. \
    list_todos with focused=true shows them. Set focus with update_todo only when the user asks.
    """

    static let linkSchema: JSONValue = [
        "type": "object",
        "properties": [
            "url": ["type": "string", "description": "Any URL: https://github.com/…/pull/1, https://linear.app/…/issue/ENG-1, Slack permalink, t3-thread://…"],
            "title": ["type": "string", "description": "Short chip label, e.g. 'PR #1283' or 'Daily 16:12'. Optional; derived from the URL when omitted."],
        ],
        "required": ["url"],
    ]

    static let todoProperties: [String: JSONValue] = [
        "title": ["type": "string", "description": "One short imperative line. Inline markdown allowed (**bold**, `code`, [text](url))."],
        "notes": ["type": "string", "description": "Optional markdown body: context, steps, quotes, sub-checklists (- [ ] …)."],
        "bucket": ["type": "string", "enum": ["now", "later"], "description": "now = do today/next (default), later = not now (backlog, or waiting for remind_at)."],
        "remind_at": ["type": "string", "description": "Only when the user asks to be reminded. ISO 8601 date-time, e.g. 2026-11-28T09:00:00+01:00 (without an offset: the user's local time). The todo waits in Later until then, then moves to the top of Now and the user gets a notification. In update_todo, an empty string removes the reminder."],
        "links": ["type": "array", "items": linkSchema, "description": "Related links shown as clickable chips."],
        "tags": ["type": "array", "items": ["type": "string"], "description": "Optional short tags, e.g. project names."],
        "source": ["type": "string", "description": "Where this came from, e.g. 'Daily 2026-11-26 (Fireflies)'."],
    ]

    static let tools: [JSONValue] = [
        [
            "name": "list_todos",
            "title": "List todos",
            "description": "List the user's todos. Returns JSON with ids you can pass to the other tools.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "status": ["type": "string", "enum": ["open", "done", "all"], "description": "Default: open."],
                    "bucket": ["type": "string", "enum": ["now", "later"]],
                    "focused": ["type": "boolean", "description": "true = only the todos in Focus (what the user is working on right now), false = everything else."],
                    "query": ["type": "string", "description": "Case-insensitive text search over title, notes, links, tags and source."],
                ],
            ],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "add_todos",
            "title": "Add todos",
            "description": "Add one or more todos in a single call (e.g. all action items from a meeting).",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "todos": [
                        "type": "array",
                        "minItems": 1,
                        "items": ["type": "object", "properties": .object(todoProperties), "required": ["title"]],
                    ],
                ],
                "required": ["todos"],
            ],
        ],
        [
            "name": "update_todo",
            "title": "Update a todo",
            "description": "Change fields of a todo. Omitted fields stay as they are. An empty string clears notes or source.",
            "inputSchema": [
                "type": "object",
                "properties": .object(todoProperties.merging([
                    "id": ["type": "string", "description": "Todo id (a unique prefix is enough)."],
                    "done": ["type": "boolean"],
                    "links": ["type": "array", "items": linkSchema, "description": "Replaces all links."],
                    "add_links": ["type": "array", "items": linkSchema, "description": "Appends links, skipping URLs already present."],
                    "focus": ["type": "boolean", "description": "Only when the user asks. true puts the todo in Focus (and in Now), false takes it out. Moving to Later, setting remind_at or completing also takes it out."],
                ]) { _, new in new }),
                "required": ["id"],
            ],
        ],
        [
            "name": "complete_todo",
            "title": "Complete a todo",
            "description": "Mark a todo done (or pass done=false to reopen it).",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "string"],
                    "done": ["type": "boolean", "description": "Default: true."],
                ],
                "required": ["id"],
            ],
        ],
        [
            "name": "delete_todo",
            "title": "Delete a todo",
            "description": "Permanently delete a todo. Prefer complete_todo for finished work.",
            "inputSchema": [
                "type": "object",
                "properties": ["id": ["type": "string"]],
                "required": ["id"],
            ],
            "annotations": ["destructiveHint": true],
        ],
    ]
}
