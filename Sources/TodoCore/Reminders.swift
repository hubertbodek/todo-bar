import Foundation

/// The hours reminders should land in. The app moves a reminder picked outside them to the next start.
public struct WorkHours: Sendable, Equatable {
    public var startHour: Int
    public var endHour: Int
    /// `Calendar` weekdays: 1 is Sunday, 2 is Monday.
    public var weekdays: Set<Int>

    public init(startHour: Int = 9, endHour: Int = 17, weekdays: Set<Int> = [2, 3, 4, 5, 6]) {
        self.startHour = startHour
        self.endHour = endHour
        self.weekdays = weekdays
    }

    public static let standard = WorkHours()

    public func isWorkday(_ date: Date, calendar: Calendar) -> Bool {
        weekdays.contains(calendar.component(.weekday, from: date))
    }

    /// True from `startHour:00` up to and including `endHour:00` on a workday.
    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        guard isWorkday(date, calendar: calendar) else { return false }
        let start = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: date)!
        let end = calendar.date(bySettingHour: endHour, minute: 0, second: 0, of: date)!
        return date >= start && date <= end
    }

    /// The first `startHour:00` on a workday at or after `date`.
    public func nextStart(onOrAfter date: Date, calendar: Calendar) -> Date {
        var day = calendar.startOfDay(for: date)
        for _ in 0..<14 {
            let start = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: day)!
            if start >= date, isWorkday(start, calendar: calendar) { return start }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return date // no workdays configured
    }

    /// `date` itself when it falls in work hours, else the next start.
    public func clamp(_ date: Date, calendar: Calendar) -> Date {
        contains(date, calendar: calendar) ? date : nextStart(onOrAfter: date, calendar: calendar)
    }
}

/// One quick choice in the "Remind me" menu.
public struct ReminderPreset: Sendable, Equatable, Identifiable {
    public var title: String
    public var date: Date
    public var id: String { title }

    public init(title: String, date: Date) {
        self.title = title
        self.date = date
    }

    /// Only the choices that make sense right now. With `workHours`, choices that would land
    /// after hours are left out, and "Tomorrow" means the next workday.
    public static func presets(now: Date, workHours: WorkHours?, calendar: Calendar = .current) -> [ReminderPreset] {
        var result: [ReminderPreset] = []
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let fits = { (date: Date) in workHours?.contains(date, calendar: calendar) ?? true }

        if let workHours, workHours.isWorkday(now, calendar: calendar) {
            let start = calendar.date(bySettingHour: workHours.startHour, minute: 0, second: 0, of: now)!
            if now < start { result.append(ReminderPreset(title: "This morning", date: start)) }
        }
        for (title, hours) in [("In 1 hour", 1), ("In 3 hours", 3)] {
            let date = roundUpToFiveMinutes(now.addingTimeInterval(Double(hours) * 3600), calendar: calendar)
            if fits(date) { result.append(ReminderPreset(title: title, date: date)) }
        }

        let morning = workHours?.startHour ?? 9
        let next = workHours?.nextStart(onOrAfter: tomorrow, calendar: calendar)
            ?? calendar.date(bySettingHour: morning, minute: 0, second: 0, of: tomorrow)!
        let nextTitle = calendar.isDate(next, inSameDayAs: tomorrow)
            ? "Tomorrow"
            : calendar.weekdaySymbols[calendar.component(.weekday, from: next) - 1]
        result.append(ReminderPreset(title: nextTitle, date: next))

        // Monday morning of next week.
        let weekday = calendar.component(.weekday, from: now)
        let daysToMonday = (9 - weekday) % 7 == 0 ? 7 : (9 - weekday) % 7
        let monday = calendar.date(byAdding: .day, value: daysToMonday, to: today)!
        let nextWeek = calendar.date(bySettingHour: morning, minute: 0, second: 0, of: monday)!
        if !calendar.isDate(nextWeek, inSameDayAs: next) {
            result.append(ReminderPreset(title: "Next week", date: nextWeek))
        }
        return result
    }

    static func roundUpToFiveMinutes(_ date: Date, calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let minute = parts.minute ?? 0
        let roundUp = (parts.second ?? 0) > 0 || minute % 5 != 0
        parts.second = 0
        parts.minute = roundUp ? (minute / 5 + 1) * 5 : minute
        return calendar.date(from: parts)!
    }
}

/// Turns short typed times ("fri 14:00", "tomorrow 10", "in 2h", "16:30", "jutro 9") into dates.
public enum ReminderParser {
    public static func parse(_ text: String, now: Date, calendar: Calendar = .current) -> Date? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !input.isEmpty else { return nil }
        return parseShort(input, now: now, calendar: calendar) ?? detect(text, now: now)
    }

    private static let weekdays: [(String, Int)] = [
        ("sunday", 1), ("sun", 1), ("niedziela", 1), ("niedz", 1), ("nd", 1),
        ("monday", 2), ("mon", 2), ("poniedziałek", 2), ("pon", 2), ("pn", 2),
        ("tuesday", 3), ("tue", 3), ("wtorek", 3), ("wt", 3),
        ("wednesday", 4), ("wed", 4), ("środa", 4), ("śr", 4), ("sr", 4),
        ("thursday", 5), ("thu", 5), ("czwartek", 5), ("czw", 5), ("cz", 5),
        ("friday", 6), ("fri", 6), ("piątek", 6), ("pt", 6),
        ("saturday", 7), ("sat", 7), ("sobota", 7), ("sob", 7), ("sb", 7),
    ]

    private static func parseShort(_ input: String, now: Date, calendar: Calendar) -> Date? {
        // "in 20m", "in 2h", "za 2 godz"
        if let match = input.firstMatch(of: #/^(?:in|za)\s*(\d+)\s*(m|min|mins|minutes?|h|hrs?|hours?|godz\w*)$/#) {
            guard let amount = Int(match.1) else { return nil }
            let minutes = match.2.hasPrefix("m") ? amount : amount * 60
            return now.addingTimeInterval(Double(minutes) * 60)
        }

        var rest = Substring(input)
        var day: Date?
        let today = calendar.startOfDay(for: now)
        if let match = rest.prefixMatch(of: #/(today|dziś|dzis)\b\s*/#) {
            day = today
            rest = rest[match.range.upperBound...]
        } else if let match = rest.prefixMatch(of: #/(tomorrow|tmr|jutro)\b\s*/#) {
            day = calendar.date(byAdding: .day, value: 1, to: today)
            rest = rest[match.range.upperBound...]
        } else if let match = rest.prefixMatch(of: #/(\p{L}+)\s*/#) {
            guard let weekday = weekdays.first(where: { $0.0 == String(match.1) })?.1 else { return nil }
            let current = calendar.component(.weekday, from: now)
            let ahead = (weekday - current + 7) % 7
            day = calendar.date(byAdding: .day, value: ahead == 0 ? 7 : ahead, to: today)
            rest = rest[match.range.upperBound...]
        }
        if let match = rest.prefixMatch(of: #/(at|o)\s+/#) { rest = rest[match.range.upperBound...] }

        var hour: Int?
        var minute = 0
        if !rest.isEmpty {
            guard let match = rest.wholeMatch(of: #/(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)?/#) else { return nil }
            hour = Int(match.1)
            minute = match.2.flatMap { Int($0) } ?? 0
            if match.3 == "pm", let h = hour, h < 12 { hour = h + 12 }
            if match.3 == "am", hour == 12 { hour = 0 }
            guard let h = hour, h <= 23, minute <= 59 else { return nil }
        }

        guard let day else {
            // A bare time is today, or tomorrow once it has passed.
            guard let hour else { return nil }
            let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
            return date > now ? date : calendar.date(byAdding: .day, value: 1, to: date)
        }
        return calendar.date(bySettingHour: hour ?? 9, minute: minute, second: 0, of: day)
    }

    /// Falls back to Foundation's date detector for longer English phrases ("next friday at 3pm").
    private static func detect(_ text: String, now: Date) -> Date? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = detector.firstMatch(in: text, range: range), match.range == range,
              let date = match.date, date > now else { return nil }
        return date
    }

    /// ISO 8601 for agents. Without an offset ("2026-11-28T09:00") the time is local.
    public static func parseISO(_ text: String, timeZone: TimeZone = .current) -> Date? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return date }
        }
        return nil
    }
}
