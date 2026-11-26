import Foundation

/// The services a technical todo usually points at. Drives the chip icon and label.
public enum LinkKind: String, Sendable, CaseIterable {
    case github, linear, slack, fireflies, t3, notion, figma, vercel, google, web
}

public struct LinkInfo: Hashable, Sendable {
    public let url: URL
    public let kind: LinkKind
    /// Short chip label: `widgets#1283`, `ENG-471`, `Fireflies 16:12`, …
    public let label: String
}

public enum LinkClassifier {
    public static func classify(_ urlString: String, title: String? = nil) -> LinkInfo? {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased() else { return nil }

        let host = (url.host ?? "").lowercased()
        let path = url.pathComponents.filter { $0 != "/" }
        let (kind, derived) = classify(scheme: scheme, host: host, path: path, url: url)
        let label = title.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? derived
        return LinkInfo(url: url, kind: kind, label: label)
    }

    private static func classify(scheme: String, host: String, path: [String], url: URL) -> (LinkKind, String) {
        if scheme.hasPrefix("t3") { return (.t3, "T3 thread") }
        if scheme == "slack" { return (.slack, "Slack") }
        if scheme == "linear" { return (.linear, "Linear") }

        if host == "github.com" || host.hasSuffix(".github.com") {
            if path.count >= 4, ["pull", "issues"].contains(path[2]) { return (.github, "\(path[1])#\(path[3])") }
            if path.count >= 4, path[2] == "commit" { return (.github, "\(path[1])@\(path[3].prefix(7))") }
            if path.count >= 3, path[2] == "actions" { return (.github, "\(path[1]) CI") }
            if path.count >= 2 { return (.github, "\(path[0])/\(path[1])") }
            return (.github, "GitHub")
        }
        if host == "linear.app" {
            if let i = path.firstIndex(of: "issue"), i + 1 < path.count { return (.linear, path[i + 1].uppercased()) }
            if path.contains("project") { return (.linear, "Linear project") }
            return (.linear, "Linear")
        }
        if host.hasSuffix("slack.com") {
            return (.slack, path.first == "archives" ? "Slack thread" : "Slack")
        }
        if host.hasSuffix("fireflies.ai") {
            let t = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "t" })?.value.flatMap(Int.init)
            if let t { return (.fireflies, "Fireflies \(timestamp(t))") }
            return (.fireflies, "Fireflies")
        }
        if host.hasSuffix("notion.so") || host.hasSuffix("notion.site") { return (.notion, "Notion") }
        if host.hasSuffix("figma.com") { return (.figma, "Figma") }
        if host.hasSuffix("vercel.com") || host.hasSuffix("vercel.app") { return (.vercel, host.hasSuffix("vercel.app") ? host : "Vercel") }
        if host.hasSuffix("google.com") {
            if host.hasPrefix("docs.") { return (.google, "Google Doc") }
            if host.hasPrefix("meet.") { return (.google, "Meet") }
            return (.google, "Google")
        }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return (.web, bare.isEmpty ? url.absoluteString : bare)
    }

    private static func timestamp(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    // MARK: - Extraction

    private static let markdownLink = try! NSRegularExpression(pattern: #"\[([^\]\n]+)\]\(([a-zA-Z][a-zA-Z0-9+.\-]*://[^)\s]+)\)"#)
    private static let bareURL = try! NSRegularExpression(pattern: #"[a-zA-Z][a-zA-Z0-9+.\-]*://[^\s<>()\[\]"'`]+"#)

    /// `[title](url)` links and bare `scheme://…` URLs found in markdown, in order of appearance.
    public static func extractLinks(from text: String) -> [TodoLink] {
        guard !text.isEmpty else { return [] }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var found: [(Int, TodoLink)] = []
        var covered: [NSRange] = []

        for m in markdownLink.matches(in: text, range: full) {
            found.append((m.range.location, TodoLink(url: ns.substring(with: m.range(at: 2)), title: ns.substring(with: m.range(at: 1)))))
            covered.append(m.range)
        }
        for m in bareURL.matches(in: text, range: full) where !covered.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) {
            found.append((m.range.location, TodoLink(url: trimTrailingPunctuation(ns.substring(with: m.range)))))
        }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Ranges of bare URLs (not already inside a markdown link), for autolinking in the UI.
    public static func bareURLs(in text: String) -> [String] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let covered = markdownLink.matches(in: text, range: full).map(\.range)
        return bareURL.matches(in: text, range: full)
            .filter { m in !covered.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) }
            .map { trimTrailingPunctuation(ns.substring(with: $0.range)) }
    }

    private static func trimTrailingPunctuation(_ s: String) -> String {
        var s = s
        while let last = s.last, ".,;:!?".contains(last) { s.removeLast() }
        return s
    }
}
