import Foundation
import XCTest
@testable import TodoCore

final class TodoStoreTests: XCTestCase {
    var dir: URL!
    var store: TodoStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("todobar-\(UUID().uuidString)")
        store = TodoStore(fileURL: dir.appendingPathComponent("todos.json"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testAddListAndPersist() throws {
        let added = try store.add([
            TodoDraft(title: "  Review PR  ", links: [TodoLink(url: "https://github.com/o/r/pull/1")]),
            TodoDraft(title: "Maybe later", bucket: .later),
        ])
        XCTAssertEqual(added.map(\.title), ["Review PR", "Maybe later"])
        XCTAssertNotEqual(added[0].id, added[1].id)

        let reopened = TodoStore(fileURL: store.fileURL)
        XCTAssertEqual(try reopened.list().map(\.title), ["Review PR", "Maybe later"])
        XCTAssertEqual(try reopened.list(bucket: .later).map(\.title), ["Maybe later"])
    }

    func testEmptyTitleRejectedAndNothingWritten() throws {
        XCTAssertThrowsError(try store.add([TodoDraft(title: "ok"), TodoDraft(title: "   ")]))
        XCTAssertEqual(try store.list(status: .all).count, 0)
    }

    func testCompleteReopenAndFilters() throws {
        let todo = try store.add([TodoDraft(title: "Ship it")])[0]
        let done = try store.setDone(id: todo.id)
        XCTAssertTrue(done.done)
        XCTAssertNotNil(done.completedAt)
        XCTAssertEqual(try store.list(status: .open).count, 0)
        XCTAssertEqual(try store.list(status: .done).count, 1)

        let reopened = try store.setDone(id: todo.id, false)
        XCTAssertFalse(reopened.done)
        XCTAssertNil(reopened.completedAt)
    }

    func testUpdatePatchSemantics() throws {
        let todo = try store.add([TodoDraft(title: "A", notes: "n", links: [TodoLink(url: "https://a.dev")], source: "s")])[0]
        var updated = try store.update(id: todo.id, TodoPatch(title: "B", addLinks: [TodoLink(url: "https://a.dev"), TodoLink(url: "https://b.dev")]))
        XCTAssertEqual(updated.title, "B")
        XCTAssertEqual(updated.notes, "n")
        XCTAssertEqual(updated.links.map(\.url), ["https://a.dev", "https://b.dev"])

        updated = try store.update(id: todo.id, TodoPatch(notes: "", links: [], source: ""))
        XCTAssertNil(updated.notes)
        XCTAssertNil(updated.source)
        XCTAssertTrue(updated.links.isEmpty)

        XCTAssertThrowsError(try store.update(id: todo.id, TodoPatch(title: " ")))
    }

    func testIdPrefixResolution() throws {
        let todos: [Todo] = [Todo(id: "abc12", title: "1"), Todo(id: "abd34", title: "2")]
        XCTAssertEqual(try TodoStore.resolve("abc", in: todos), 0)
        XCTAssertEqual(try TodoStore.resolve("ABD34", in: todos), 1)
        XCTAssertThrowsError(try TodoStore.resolve("ab", in: todos)) { error in
            XCTAssertEqual(error as? TodoStoreError, .ambiguous("ab", ["abc12", "abd34"]))
        }
        XCTAssertThrowsError(try TodoStore.resolve("zzz", in: todos)) { error in
            XCTAssertEqual(error as? TodoStoreError, .notFound("zzz"))
        }
    }

    func testMoveBetweenBucketsAndReorder() throws {
        let added = try store.add([TodoDraft(title: "1"), TodoDraft(title: "2"), TodoDraft(title: "3")])
        try store.move(id: added[2].id, to: .now, before: added[0].id)
        XCTAssertEqual(try store.list(bucket: .now).map(\.title), ["3", "1", "2"])
        try store.move(id: added[0].id, to: .later, before: nil)
        XCTAssertEqual(try store.list(bucket: .now).map(\.title), ["3", "2"])
        XCTAssertEqual(try store.list(bucket: .later).map(\.title), ["1"])
    }

    func testQuerySearchesNotesLinksAndTags() throws {
        try store.add([
            TodoDraft(title: "One", notes: "talk to Matis"),
            TodoDraft(title: "Two", links: [TodoLink(url: "https://linear.app/x/issue/POL-471")]),
            TodoDraft(title: "Three", tags: ["newsdesk"]),
        ])
        XCTAssertEqual(try store.list(query: "matis").map(\.title), ["One"])
        XCTAssertEqual(try store.list(query: "pol-471").map(\.title), ["Two"])
        XCTAssertEqual(try store.list(query: "NewsDesk").map(\.title), ["Three"])
    }

    func testClearCompleted() throws {
        let added = try store.add([TodoDraft(title: "1"), TodoDraft(title: "2")])
        try store.setDone(id: added[0].id)
        XCTAssertEqual(try store.clearCompleted(), 1)
        XCTAssertEqual(try store.list(status: .all).map(\.title), ["2"])
    }

    func testLenientDecodingOfHandEditedFile() throws {
        try """
        {"todos":[{"id":"x1","title":"hand written","bucket":"someday"}]}
        """.write(to: store.fileURL, atomically: true, encoding: .utf8)
        let todos = try store.list()
        XCTAssertEqual(todos.first?.title, "hand written")
        XCTAssertEqual(todos.first?.bucket, .now)
    }

    func testCorruptFileIsNotOverwritten() throws {
        try "{ not json".write(to: store.fileURL, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try store.add([TodoDraft(title: "x")]))
        XCTAssertEqual(try String(contentsOf: store.fileURL, encoding: .utf8), "{ not json")
    }

    /// Two stores on the same file (like the app and an MCP process) must not lose writes.
    func testConcurrentWritersDoNotLoseUpdates() throws {
        let other = TodoStore(fileURL: store.fileURL)
        let stores = [store!, other]
        DispatchQueue.concurrentPerform(iterations: 40) { i in
            _ = try? stores[i % 2].add([TodoDraft(title: "t\(i)")])
        }
        XCTAssertEqual(try store.list().count, 40)
    }

    func testMarkdownExport() {
        let todo = Todo(id: "a", title: "Review", notes: "line 1\nline 2", links: [TodoLink(url: "https://github.com/o/repo/pull/7")])
        XCTAssertEqual(todo.markdown, """
        - [ ] Review
          - [repo#7](https://github.com/o/repo/pull/7)
          line 1
          line 2
        """)
    }
}
