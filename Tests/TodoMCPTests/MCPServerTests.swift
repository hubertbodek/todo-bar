import Foundation
import XCTest
@testable import TodoCore
@testable import TodoMCP

final class MCPServerTests: XCTestCase {
    var dir: URL!
    var store: TodoStore!
    var server: MCPServer!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("agido-mcp-\(UUID().uuidString)")
        store = TodoStore(fileURL: dir.appendingPathComponent("todos.json"))
        server = MCPServer(store: store)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    private func request(_ method: String, _ params: JSONValue = [:], id: JSONValue = 1) -> JSONValue? {
        server.handle(["jsonrpc": "2.0", "id": id, "method": .string(method), "params": params])
    }

    private func call(_ tool: String, _ arguments: JSONValue) -> (text: String, isError: Bool) {
        let result = request("tools/call", ["name": .string(tool), "arguments": arguments])?["result"]
        return (result?["content"]?.arrayValue?.first?["text"]?.stringValue ?? "", result?["isError"]?.boolValue ?? false)
    }

    func testInitializeNegotiatesVersion() {
        let known = request("initialize", ["protocolVersion": "2025-03-26", "capabilities": [:], "clientInfo": ["name": "t", "version": "1"]])
        XCTAssertEqual(known?["result"]?["protocolVersion"], "2025-03-26")
        XCTAssertEqual(known?["result"]?["serverInfo"]?["name"], "agido")
        XCTAssertNotNil(known?["result"]?["capabilities"]?["tools"])

        let unknown = request("initialize", ["protocolVersion": "1999-01-01"])
        XCTAssertEqual(unknown?["result"]?["protocolVersion"], "2025-06-18")
    }

    func testNotificationsGetNoResponse() {
        XCTAssertNil(server.handle(["jsonrpc": "2.0", "method": "notifications/initialized"]))
    }

    func testUnknownMethodAndStringIds() {
        let response = request("resources/list", id: "abc")
        XCTAssertEqual(response?["id"], "abc")
        XCTAssertEqual(response?["error"]?["code"], .int(-32601))
    }

    func testToolsListSchemasAreObjects() {
        let tools = request("tools/list")?["result"]?["tools"]?.arrayValue ?? []
        XCTAssertEqual(tools.compactMap { $0["name"]?.stringValue }, ["list_todos", "add_todos", "update_todo", "complete_todo", "delete_todo"])
        for tool in tools {
            XCTAssertEqual(tool["inputSchema"]?["type"], "object")
        }
    }

    func testAddListCompleteFlow() throws {
        let add = call("add_todos", ["todos": [
            [
                "title": "Review PR",
                "notes": "Check comments",
                "links": [["url": "https://github.com/o/r/pull/1", "title": "PR #1"], "https://linear.app/x/issue/ENG-1"],
                "source": "Daily",
            ],
            ["title": "Icons", "bucket": "later", "tags": ["ads"]],
        ]])
        XCTAssertFalse(add.isError, add.text)
        XCTAssertTrue(add.text.contains("\"count\" : 2"))

        let stored = try store.list()
        XCTAssertEqual(stored.map(\.title), ["Review PR", "Icons"])
        XCTAssertEqual(stored[0].links, [TodoLink(url: "https://github.com/o/r/pull/1", title: "PR #1"), TodoLink(url: "https://linear.app/x/issue/ENG-1")])
        XCTAssertEqual(stored[1].bucket, .later)

        let list = call("list_todos", ["bucket": "later"])
        XCTAssertTrue(list.text.contains("Icons"))
        XCTAssertFalse(list.text.contains("Review PR"))

        let complete = call("complete_todo", ["id": .string(stored[0].id)])
        XCTAssertFalse(complete.isError, complete.text)
        XCTAssertEqual(try store.list(status: .done).map(\.id), [stored[0].id])

        let update = call("update_todo", ["id": .string(stored[1].id), "bucket": "now", "add_links": ["https://acme.slack.com/archives/C1/p1"]])
        XCTAssertFalse(update.isError, update.text)
        XCTAssertEqual(try store.list(bucket: .now).first?.links.map(\.url), ["https://acme.slack.com/archives/C1/p1"])

        let delete = call("delete_todo", ["id": .string(stored[1].id)])
        XCTAssertTrue(delete.text.hasPrefix("Deleted"))
        XCTAssertEqual(try store.list(status: .open).count, 0)
    }

    func testToolErrorsAreReportedAsToolResults() {
        XCTAssertTrue(call("add_todos", ["todos": []]).isError)
        XCTAssertTrue(call("add_todos", ["todos": [["title": "x", "bucket": "someday"]]]).isError)
        XCTAssertTrue(call("complete_todo", ["id": "nope"]).isError)
        XCTAssertTrue(call("list_todos", ["status": "weird"]).isError)
        XCTAssertTrue(call("no_such_tool", [:]).isError)
    }

    func testRemindAt() throws {
        let add = call("add_todos", ["todos": [["title": "Check deploy", "remind_at": "2026-11-28T09:00:00+01:00"]]])
        XCTAssertFalse(add.isError, add.text)
        XCTAssertTrue(add.text.contains("\"remindAt\" : \"2026-11-28T08:00:00Z\""), add.text)
        let todo = try store.list()[0]
        XCTAssertEqual(todo.bucket, .later)
        XCTAssertEqual(todo.remindAt, ReminderParser.parseISO("2026-11-28T08:00:00Z"))

        XCTAssertTrue(call("update_todo", ["id": .string(todo.id), "remind_at": "next friday"]).isError)

        let cleared = call("update_todo", ["id": .string(todo.id), "remind_at": ""])
        XCTAssertFalse(cleared.isError, cleared.text)
        XCTAssertNil(try store.list()[0].remindAt)
        XCTAssertEqual(try store.list()[0].bucket, .later)

        let set = call("update_todo", ["id": .string(todo.id), "remind_at": "2026-12-01T10:00"])
        XCTAssertFalse(set.isError, set.text)
        XCTAssertNotNil(try store.list()[0].remindAt)
    }

    func testFocus() throws {
        let added = call("add_todos", ["todos": [["title": "Review ENG-123"], ["title": "Update acme/widgets docs", "bucket": "later"]]])
        XCTAssertFalse(added.isError, added.text)
        let later = try store.list(bucket: .later)[0]

        let focused = call("update_todo", ["id": .string(later.id), "focus": true])
        XCTAssertFalse(focused.isError, focused.text)
        XCTAssertTrue(focused.text.contains("\"focusedAt\""), focused.text)

        let list = call("list_todos", ["focused": true])
        XCTAssertTrue(list.text.contains("\"count\" : 1"), list.text)
        XCTAssertTrue(list.text.contains("Update acme/widgets docs"), list.text)
        XCTAssertEqual(try store.list(focused: true).first?.bucket, .now)

        XCTAssertFalse(call("update_todo", ["id": .string(later.id), "focus": false]).isError)
        XCTAssertTrue(try store.list(focused: true).isEmpty)
    }
}
