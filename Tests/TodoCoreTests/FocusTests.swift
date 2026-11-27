import Foundation
import XCTest
@testable import TodoCore

final class FocusTests: XCTestCase {
    var dir: URL!
    var store: TodoStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("agido-focus-\(UUID().uuidString)")
        store = TodoStore(fileURL: dir.appendingPathComponent("todos.json"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    private func titles(_ todos: [Todo]) -> [String] { todos.map(\.title) }

    func testFocusSitsOnTopOfNowAndCanBeListed() throws {
        let added = try store.add([
            TodoDraft(title: "Triage ENG-123"),
            TodoDraft(title: "Review acme/widgets#42"),
            TodoDraft(title: "Write release notes", bucket: .later),
        ])
        let focused = try store.update(id: added[1].id, TodoPatch(focus: true))
        XCTAssertTrue(focused.isFocused)
        XCTAssertNotNil(focused.focusedAt)

        XCTAssertEqual(titles(try store.list()), ["Review acme/widgets#42", "Triage ENG-123", "Write release notes"])
        XCTAssertEqual(titles(try store.list(focused: true)), ["Review acme/widgets#42"])
        XCTAssertEqual(titles(try store.list(focused: false)), ["Triage ENG-123", "Write release notes"])

        let unfocused = try store.update(id: added[1].id, TodoPatch(focus: false))
        XCTAssertFalse(unfocused.isFocused)
        XCTAssertNil(unfocused.focusedAt)
        XCTAssertEqual(unfocused.bucket, .now)
    }

    func testFocusingALaterTodoBringsItToNowAndDropsItsReminder() throws {
        let todo = try store.add([TodoDraft(title: "Ping design", remindAt: Date().addingTimeInterval(3600))])[0]
        XCTAssertEqual(todo.bucket, .later)
        let focused = try store.update(id: todo.id, TodoPatch(focus: true))
        XCTAssertEqual(focused.bucket, .now)
        XCTAssertNil(focused.remindAt)
        XCTAssertTrue(focused.isFocused)
    }

    func testLaterReminderAndDoneTakeATodoOutOfFocus() throws {
        let added = try store.add([TodoDraft(title: "a"), TodoDraft(title: "b"), TodoDraft(title: "c")])
        for todo in added { try store.update(id: todo.id, TodoPatch(focus: true)) }

        XCTAssertNil(try store.update(id: added[0].id, TodoPatch(bucket: .later)).focusedAt)
        XCTAssertNil(try store.update(id: added[1].id, TodoPatch(remindAt: .set(Date().addingTimeInterval(60)))).focusedAt)
        XCTAssertNil(try store.setDone(id: added[2].id).focusedAt)
        // Reopening doesn't put it back in Focus.
        XCTAssertFalse(try store.setDone(id: added[2].id, false).isFocused)
        XCTAssertTrue(try store.list(focused: true).isEmpty)
    }

    func testEditingOtherFieldsKeepsFocus() throws {
        let todo = try store.add([TodoDraft(title: "Fix flaky test")])[0]
        try store.update(id: todo.id, TodoPatch(focus: true))
        let edited = try store.update(id: todo.id, TodoPatch(title: "Fix flaky test in CI", bucket: .now))
        XCTAssertTrue(edited.isFocused)
    }

    func testDraggingIntoAndOutOfFocus() throws {
        let added = try store.add([
            TodoDraft(title: "a"),
            TodoDraft(title: "b"),
            TodoDraft(title: "c"),
            TodoDraft(title: "later", bucket: .later),
        ])
        try store.move(id: added[2].id, to: .now, focused: true, before: nil)
        XCTAssertEqual(titles(try store.list()), ["c", "a", "b", "later"])

        // Dropped on top of Focus, from Later.
        try store.move(id: added[3].id, to: .now, focused: true, before: added[2].id)
        XCTAssertEqual(titles(try store.list(focused: true)), ["later", "c"])

        // Dropped back into Now, between a and b.
        try store.move(id: added[2].id, to: .now, focused: false, before: added[1].id)
        XCTAssertEqual(titles(try store.list()), ["later", "a", "c", "b"])
        XCTAssertFalse(try store.list().first { $0.title == "c" }!.isFocused)

        // Dragged to Later.
        try store.move(id: added[3].id, to: .later, before: nil)
        XCTAssertTrue(try store.list(focused: true).isEmpty)
    }

    func testFiredReminderLandsUnderFocus() throws {
        let added = try store.add([TodoDraft(title: "Focused"), TodoDraft(title: "Plain")])
        try store.update(id: added[0].id, TodoPatch(focus: true))
        let soon = Date().addingTimeInterval(-1)
        try store.add([TodoDraft(title: "Reminder", remindAt: soon)])
        try store.fireDueReminders(now: Date())
        XCTAssertEqual(titles(try store.list()), ["Focused", "Reminder", "Plain"])
        XCTAssertFalse(try store.list().first { $0.title == "Reminder" }!.isFocused)
    }

    func testFocusedAtOnALaterTodoDoesNotCountAsFocus() throws {
        // A hand-edited file could leave focusedAt on a Later todo.
        let json = """
        {"todos":[{"id":"abcde","title":"Odd","bucket":"later","focusedAt":"2026-11-27T10:00:00Z"},{"id":"fghij","title":"Old"}]}
        """
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.fileURL)
        let todos = try store.list()
        XCTAssertFalse(todos.first { $0.id == "abcde" }!.isFocused)
        XCTAssertNil(todos.first { $0.id == "fghij" }!.focusedAt)
        XCTAssertTrue(try store.list(focused: true).isEmpty)
    }
}
