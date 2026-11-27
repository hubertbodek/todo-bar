import Foundation

/// Where a todo sits. `now` is what you're working on today; `later` is everything that isn't for now:
/// the backlog, plus todos waiting for a reminder (`Todo.remindAt`).
public enum Bucket: String, Codable, CaseIterable, Sendable {
    case now
    case later

    public var title: String {
        switch self {
        case .now: "Now"
        case .later: "Later"
        }
    }
}

public struct TodoLink: Codable, Hashable, Sendable {
    public var url: String
    public var title: String?

    public init(url: String, title: String? = nil) {
        self.url = url
        self.title = title
    }
}

public struct Todo: Codable, Identifiable, Hashable, Sendable {
    /// Short, human/agent friendly id (e.g. `k3x9p`).
    public var id: String
    /// One line, inline markdown allowed.
    public var title: String
    /// Longer markdown body (context, steps, quotes).
    public var notes: String?
    public var bucket: Bucket
    public var done: Bool
    public var links: [TodoLink]
    public var tags: [String]
    /// Where the todo came from, e.g. "Daily 2026-11-26 (Fireflies)".
    public var source: String?
    /// Manual sort key inside a bucket. Lower comes first.
    public var order: Double
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    /// When the todo comes back to Now. Until then it waits in Later.
    public var remindAt: Date?
    /// Set when a reminder went off (to the time it was due). The app marks the todo as due
    /// until it is done, moved, or given a new reminder.
    public var remindedAt: Date?
    /// Set when the user put the todo in Focus, the few Now todos they're working on.
    /// Only Now todos can be in Focus; moving to Later or completing takes it out.
    public var focusedAt: Date?

    public init(
        id: String,
        title: String,
        notes: String? = nil,
        bucket: Bucket = .now,
        done: Bool = false,
        links: [TodoLink] = [],
        tags: [String] = [],
        source: String? = nil,
        order: Double = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        completedAt: Date? = nil,
        remindAt: Date? = nil,
        remindedAt: Date? = nil,
        focusedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.bucket = bucket
        self.done = done
        self.links = links
        self.tags = tags
        self.source = source
        self.order = order
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.remindAt = remindAt
        self.remindedAt = remindedAt
        self.focusedAt = focusedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, notes, bucket, done, links, tags, source, order, createdAt, updatedAt, completedAt, remindAt, remindedAt, focusedAt
    }

    // Lenient decoding: the JSON file is meant to be hand- and agent-editable,
    // so missing fields fall back to defaults instead of failing the whole file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        let rawBucket = try c.decodeIfPresent(String.self, forKey: .bucket) ?? Bucket.now.rawValue
        bucket = Bucket(rawValue: rawBucket) ?? .now
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        links = try c.decodeIfPresent([TodoLink].self, forKey: .links) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        source = try c.decodeIfPresent(String.self, forKey: .source)
        order = try c.decodeIfPresent(Double.self, forKey: .order) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        remindAt = try c.decodeIfPresent(Date.self, forKey: .remindAt)
        remindedAt = try c.decodeIfPresent(Date.self, forKey: .remindedAt)
        focusedAt = try c.decodeIfPresent(Date.self, forKey: .focusedAt)
    }

    /// In Focus: an open Now todo the user picked to work on right now.
    public var isFocused: Bool { !done && bucket == .now && focusedAt != nil }

    /// Waiting in Later for its reminder.
    public var isScheduled: Bool { !done && remindAt != nil }

    /// Its reminder went off and it hasn't been dealt with yet.
    public var isDue: Bool { !done && remindedAt != nil }

    /// The reminder time has come, but `TodoStore.fireDueReminders` hasn't moved it to Now yet.
    public func reminderIsDue(at now: Date) -> Bool {
        guard !done, let remindAt else { return false }
        return remindAt <= now
    }

    /// Explicit links plus any links written inside the title or notes, deduplicated by URL.
    public var allLinks: [TodoLink] {
        var seen = Set<String>()
        var result: [TodoLink] = []
        for link in links + LinkClassifier.extractLinks(from: title) + LinkClassifier.extractLinks(from: notes ?? "") {
            if seen.insert(link.url).inserted { result.append(link) }
        }
        return result
    }

    /// GitHub-flavoured markdown task line, handy for pasting into Slack/Linear/PRs.
    public var markdown: String {
        var lines = ["- [\(done ? "x" : " ")] \(title)"]
        for link in links where !title.contains(link.url) {
            lines.append("  - [\(link.title ?? LinkClassifier.classify(link.url)?.label ?? link.url)](\(link.url))")
        }
        if let notes, !notes.isEmpty {
            lines.append(contentsOf: notes.split(separator: "\n", omittingEmptySubsequences: false).map { "  \($0)" })
        }
        return lines.joined(separator: "\n")
    }
}

/// Input for creating a todo.
public struct TodoDraft: Sendable {
    public var title: String
    public var notes: String?
    public var bucket: Bucket
    public var links: [TodoLink]
    public var tags: [String]
    public var source: String?
    /// Files the todo under Later until this time.
    public var remindAt: Date?

    public init(
        title: String,
        notes: String? = nil,
        bucket: Bucket = .now,
        links: [TodoLink] = [],
        tags: [String] = [],
        source: String? = nil,
        remindAt: Date? = nil
    ) {
        self.title = title
        self.notes = notes
        self.bucket = bucket
        self.links = links
        self.tags = tags
        self.source = source
        self.remindAt = remindAt
    }
}

/// How a patch changes a todo's reminder.
public enum ReminderChange: Sendable, Equatable {
    /// Moves the todo to Later until `date`.
    case set(Date)
    /// Removes the reminder and the due marker.
    case clear
}

/// Partial update. `nil` leaves a field alone; an empty string clears `notes`/`source`.
public struct TodoPatch: Sendable {
    public var title: String?
    public var notes: String?
    public var bucket: Bucket?
    public var done: Bool?
    /// Replaces the whole link list.
    public var links: [TodoLink]?
    /// Appended to the link list (after `links` is applied).
    public var addLinks: [TodoLink]
    public var tags: [String]?
    public var source: String?
    public var remindAt: ReminderChange?
    /// `true` puts the todo in Focus (moving it to Now), `false` takes it out.
    public var focus: Bool?

    public init(
        title: String? = nil,
        notes: String? = nil,
        bucket: Bucket? = nil,
        done: Bool? = nil,
        links: [TodoLink]? = nil,
        addLinks: [TodoLink] = [],
        tags: [String]? = nil,
        source: String? = nil,
        remindAt: ReminderChange? = nil,
        focus: Bool? = nil
    ) {
        self.title = title
        self.notes = notes
        self.bucket = bucket
        self.done = done
        self.links = links
        self.addLinks = addLinks
        self.tags = tags
        self.source = source
        self.remindAt = remindAt
        self.focus = focus
    }
}
