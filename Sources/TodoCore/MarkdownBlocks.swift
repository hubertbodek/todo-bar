import Foundation

/// A deliberately small block-level markdown model for todo notes.
/// Inline formatting (bold, code, links) is left to `AttributedString(markdown:)` in the UI.
public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case bullet(indent: Int, text: String)
    case task(indent: Int, done: Bool, text: String)
    case numbered(indent: Int, marker: String, text: String)
    case quote(String)
    case code(String)
    case paragraph(String)
    case spacer

    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph = []
            }
        }

        for rawLine in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if code != nil {
                if rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    blocks.append(.code(code!.joined(separator: "\n")))
                    code = nil
                } else {
                    code!.append(rawLine)
                }
                continue
            }

            let indent = rawLine.prefix(while: { $0 == " " || $0 == "\t" }).count / 2
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") {
                flushParagraph()
                code = []
            } else if line.isEmpty {
                flushParagraph()
                if blocks.last != .spacer, !blocks.isEmpty { blocks.append(.spacer) }
            } else if let (level, text) = heading(line) {
                flushParagraph()
                blocks.append(.heading(level: level, text: text))
            } else if let (done, text) = task(line) {
                flushParagraph()
                blocks.append(.task(indent: indent, done: done, text: text))
            } else if let text = bullet(line) {
                flushParagraph()
                blocks.append(.bullet(indent: indent, text: text))
            } else if let (marker, text) = numbered(line) {
                flushParagraph()
                blocks.append(.numbered(indent: indent, marker: marker, text: text))
            } else if line.hasPrefix(">") {
                flushParagraph()
                blocks.append(.quote(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else {
                paragraph.append(line)
            }
        }
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        flushParagraph()
        while blocks.last == .spacer { blocks.removeLast() }
        return blocks
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return (hashes, String(line.dropFirst(hashes + 1)))
    }

    private static func bullet(_ line: String) -> String? {
        for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count))
        }
        return nil
    }

    private static func task(_ line: String) -> (Bool, String)? {
        guard let rest = bullet(line), rest.count >= 3, rest.hasPrefix("["), rest.dropFirst(2).hasPrefix("]") else { return nil }
        let mark = rest[rest.index(after: rest.startIndex)]
        guard " xX".contains(mark) else { return nil }
        return (mark != " ", String(rest.dropFirst(3)).trimmingCharacters(in: .whitespaces))
    }

    private static func numbered(_ line: String) -> (String, String)? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return ("\(digits).", String(rest.dropFirst(2)))
    }
}
