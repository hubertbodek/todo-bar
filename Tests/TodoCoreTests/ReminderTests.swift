import Foundation
import XCTest
@testable import TodoCore

final class ReminderPresetTests: XCTestCase {
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }()

    /// November 2026: the 26th is a Thursday.
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0, second: Int = 0, month: Int = 11) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    private func presets(_ now: Date, work: Bool = true) -> [ReminderPreset] {
        ReminderPreset.presets(now: now, workHours: work ? .standard : nil, calendar: Self.calendar)
    }

    private func d(_ day: Int, _ hour: Int, _ minute: Int = 0, second: Int = 0, month: Int = 11) -> Date {
        ReminderPresetTests.date(day, hour, minute, second: second, month: month)
    }

    func testAfternoonDropsWhatLandsAfterHours() {
        let result = presets(d(26, 14, 20))
        XCTAssertEqual(result.map(\.title), ["In 1 hour", "Tomorrow", "Next week"])
        XCTAssertEqual(result.map(\.date), [d(26, 15, 20), d(27, 9), d(30, 9)])
    }

    func testEveningOffersOnlyLaterDays() {
        XCTAssertEqual(presets(d(26, 19)).map(\.title), ["Tomorrow", "Next week"])
    }

    func testFridayAfternoonPointsToMonday() {
        let result = presets(d(27, 15))
        XCTAssertEqual(result.map(\.title), ["In 1 hour", "Monday"])
        XCTAssertEqual(result.last?.date, d(30, 9))
    }

    func testEarlyMorningOffersStartOfDay() {
        let result = presets(d(26, 8, 10))
        XCTAssertEqual(result.map(\.title), ["This morning", "In 1 hour", "In 3 hours", "Tomorrow", "Next week"])
        XCTAssertEqual(result.first?.date, d(26, 9))
    }

    func testSundayCollapsesTomorrowAndNextWeek() {
        let result = presets(d(29, 10))
        XCTAssertEqual(result.map(\.title), ["Tomorrow"])
        XCTAssertEqual(result.first?.date, d(30, 9))
    }

    func testWithoutWorkHoursEverythingIsOffered() {
        let result = presets(d(26, 19), work: false)
        XCTAssertEqual(result.map(\.title), ["In 1 hour", "In 3 hours", "Tomorrow", "Next week"])
        XCTAssertEqual(result.map(\.date), [d(26, 20), d(26, 22), d(27, 9), d(30, 9)])
    }

    func testRoundsUpToFiveMinutes() {
        XCTAssertEqual(presets(d(26, 14, 23, second: 10)).first?.date, d(26, 15, 25))
    }

    func testClampMovesToNextWorkStart() {
        let hours = WorkHours.standard, cal = Self.calendar
        XCTAssertEqual(hours.clamp(d(26, 20), calendar: cal), d(27, 9))
        XCTAssertEqual(hours.clamp(d(28, 12), calendar: cal), d(30, 9))
        XCTAssertEqual(hours.clamp(d(26, 7), calendar: cal), d(26, 9))
        XCTAssertEqual(hours.clamp(d(26, 17), calendar: cal), d(26, 17))
        XCTAssertEqual(hours.clamp(d(26, 11, 30), calendar: cal), d(26, 11, 30))
    }
}

final class ReminderParserTests: XCTestCase {
    private func d(_ day: Int, _ hour: Int, _ minute: Int = 0, second: Int = 0, month: Int = 11) -> Date {
        ReminderPresetTests.date(day, hour, minute, second: second, month: month)
    }
    private var now: Date { d(26, 14, 20) }

    private func parse(_ text: String) -> Date? {
        ReminderParser.parse(text, now: now, calendar: ReminderPresetTests.calendar)
    }

    func testRelative() {
        XCTAssertEqual(parse("in 20m"), d(26, 14, 40))
        XCTAssertEqual(parse("in 2h"), d(26, 16, 20))
        XCTAssertEqual(parse("za 2 godz"), d(26, 16, 20))
    }

    func testBareTimeIsTodayOrTomorrow() {
        XCTAssertEqual(parse("16:30"), d(26, 16, 30))
        XCTAssertEqual(parse("13:00"), d(27, 13))
        XCTAssertEqual(parse("9"), d(27, 9))
        XCTAssertEqual(parse("3pm"), d(26, 15))
    }

    func testDays() {
        XCTAssertEqual(parse("tomorrow"), d(27, 9))
        XCTAssertEqual(parse("Tomorrow 10"), d(27, 10))
        XCTAssertEqual(parse("jutro 9:30"), d(27, 9, 30))
        XCTAssertEqual(parse("fri 14:00"), d(27, 14))
        XCTAssertEqual(parse("pt 14"), d(27, 14))
        XCTAssertEqual(parse("mon at 3pm"), d(30, 15))
        XCTAssertEqual(parse("thu"), d(3, 9, month: 12), "today's weekday means next week")
    }

    func testRejectsNonsense() {
        XCTAssertNil(parse(""))
        XCTAssertNil(parse("banana"))
        XCTAssertNil(parse("25:00"))
        XCTAssertNil(parse("fri 14:99"))
    }

    func testISO() {
        let warsaw = TimeZone(identifier: "Europe/Warsaw")!
        XCTAssertEqual(ReminderParser.parseISO("2026-11-28T09:00:00+01:00"), d(28, 9))
        XCTAssertEqual(ReminderParser.parseISO("2026-11-28T08:00:00Z"), d(28, 9))
        XCTAssertEqual(ReminderParser.parseISO("2026-11-28T09:00:00.500+01:00")?.timeIntervalSince(d(28, 9)), 0.5)
        XCTAssertEqual(ReminderParser.parseISO("2026-11-28T09:00", timeZone: warsaw), d(28, 9))
        XCTAssertEqual(ReminderParser.parseISO("2026-11-28 09:30", timeZone: warsaw), d(28, 9, 30))
        XCTAssertNil(ReminderParser.parseISO("friday"))
    }
}

final class ReminderStoreTests: XCTestCase {
    var dir: URL!
    var store: TodoStore!
    private func d(_ day: Int, _ hour: Int, _ minute: Int = 0, second: Int = 0, month: Int = 11) -> Date {
        ReminderPresetTests.date(day, hour, minute, second: second, month: month)
    }

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("todobar-rem-\(UUID().uuidString)")
        store = TodoStore(fileURL: dir.appendingPathComponent("todos.json"))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testDraftWithReminderWaitsInLater() throws {
        let todo = try store.add([TodoDraft(title: "Check deploy", bucket: .now, remindAt: d(26, 15))])[0]
        XCTAssertEqual(todo.bucket, .later)
        XCTAssertEqual(todo.remindAt, d(26, 15))
        XCTAssertTrue(todo.isScheduled)
    }

    func testSettingReminderMovesToLaterAndFiringBringsItBackOnTop() throws {
        let todos = try store.add([TodoDraft(title: "First"), TodoDraft(title: "Snoozed"), TodoDraft(title: "Third")])
        let snoozed = try store.update(id: todos[1].id, TodoPatch(remindAt: .set(d(26, 15))))
        XCTAssertEqual(snoozed.bucket, .later)

        XCTAssertEqual(try store.fireDueReminders(now: d(26, 14, 59)), [])
        let fired = try store.fireDueReminders(now: d(26, 15, 0, second: 30))
        XCTAssertEqual(fired.map(\.id), [snoozed.id])

        let now = try store.list(bucket: .now)
        XCTAssertEqual(now.map(\.title), ["Snoozed", "First", "Third"])
        XCTAssertNil(now[0].remindAt)
        XCTAssertEqual(now[0].remindedAt, d(26, 15))
        XCTAssertTrue(now[0].isDue)

        XCTAssertEqual(try store.fireDueReminders(now: d(26, 16)), [], "fires once")
    }

    func testSeveralFireTogetherLatestOnTop() throws {
        let a = try store.add([TodoDraft(title: "A", remindAt: d(26, 15)), TodoDraft(title: "B", remindAt: d(26, 15, 5))])
        let fired = try store.fireDueReminders(now: d(26, 16))
        XCTAssertEqual(fired.map(\.title), ["B", "A"])
        XCTAssertEqual(try store.list(bucket: .now).map(\.id), [a[1].id, a[0].id])
    }

    func testDoneMoveAndClearDropTheReminder() throws {
        let todos = try store.add([
            TodoDraft(title: "Done", remindAt: d(26, 15)),
            TodoDraft(title: "Moved", remindAt: d(26, 15)),
            TodoDraft(title: "Dragged", remindAt: d(26, 15)),
            TodoDraft(title: "Cleared", remindAt: d(26, 15)),
        ])
        let done = try store.setDone(id: todos[0].id)
        XCTAssertNil(done.remindAt)

        let moved = try store.update(id: todos[1].id, TodoPatch(bucket: .now))
        XCTAssertNil(moved.remindAt)

        try store.move(id: todos[2].id, to: .now, before: nil)
        XCTAssertNil(try store.list(bucket: .now).first { $0.title == "Dragged" }?.remindAt)

        let cleared = try store.update(id: todos[3].id, TodoPatch(remindAt: .clear))
        XCTAssertNil(cleared.remindAt)
        XCTAssertEqual(cleared.bucket, .later, "clearing keeps the todo where it is")

        XCTAssertEqual(try store.fireDueReminders(now: d(26, 16)), [])
    }

    func testDueMarkerStaysUntilDealtWith() throws {
        let todo = try store.add([TodoDraft(title: "Ping", remindAt: d(26, 15))])[0]
        try store.fireDueReminders(now: d(26, 16))

        let edited = try store.update(id: todo.id, TodoPatch(title: "Ping design", bucket: .now))
        XCTAssertTrue(edited.isDue, "editing without moving keeps the marker")

        let later = try store.update(id: todo.id, TodoPatch(bucket: .later))
        XCTAssertFalse(later.isDue)
    }

    func testSnoozingADueTodoReschedulesIt() throws {
        let todo = try store.add([TodoDraft(title: "Ping", remindAt: d(26, 15))])[0]
        try store.fireDueReminders(now: d(26, 16))
        let snoozed = try store.update(id: todo.id, TodoPatch(remindAt: .set(d(27, 9))))
        XCTAssertEqual(snoozed.bucket, .later)
        XCTAssertFalse(snoozed.isDue)
        XCTAssertTrue(snoozed.isScheduled)
    }

    func testLaterListsRemindersFirstBySoonest() throws {
        try store.add([
            TodoDraft(title: "Backlog", bucket: .later),
            TodoDraft(title: "Friday", remindAt: d(27, 9)),
            TodoDraft(title: "Today", remindAt: d(26, 15)),
        ])
        XCTAssertEqual(try store.list(bucket: .later).map(\.title), ["Today", "Friday", "Backlog"])
    }

    func testOldFilesStillDecodeAndNewFieldsAreOmittedWhenEmpty() throws {
        let json = #"{"version":1,"todos":[{"id":"abcde","title":"Old","bucket":"later"}]}"#
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.fileURL)
        let todo = try store.list()[0]
        XCTAssertNil(todo.remindAt)
        XCTAssertNil(todo.remindedAt)

        try store.update(id: todo.id, TodoPatch(title: "Old, edited"))
        XCTAssertFalse(try String(contentsOf: store.fileURL, encoding: .utf8).contains("remind"))
    }
}
