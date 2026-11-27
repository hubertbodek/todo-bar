import SwiftUI
import TodoCore

enum InlineMarkdown {
    /// Inline markdown (bold, italic, `code`, [links](…)) with bare URLs turned into links too.
    static func attributed(_ text: String) -> AttributedString {
        var attributed = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        )) ?? AttributedString(text)

        for urlString in LinkClassifier.bareURLs(in: text) {
            guard let url = URL(string: urlString) else { continue }
            var searchStart = attributed.startIndex
            while let range = attributed[searchStart...].range(of: urlString) {
                if attributed[range].link == nil {
                    attributed[range].link = url
                }
                searchStart = range.upperBound
            }
        }
        for run in attributed.runs where run.link != nil {
            attributed[run.range].foregroundColor = .accentColor
        }
        return attributed
    }
}

/// Renders todo notes: headings, bullets, task lists, numbered lists, quotes, code blocks.
struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(InlineMarkdown.attributed(text))
                .font(level <= 2 ? .callout.weight(.semibold) : .callout.weight(.medium))
                .padding(.top, 2)
        case .paragraph(let text):
            Text(InlineMarkdown.attributed(text))
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let indent, let text):
            listItem(indent: indent, marker: Text("•").foregroundStyle(.secondary), text: text)
        case .numbered(let indent, let marker, let text):
            listItem(indent: indent, marker: Text(marker).foregroundStyle(.secondary).monospacedDigit(), text: text)
        case .task(let indent, let done, let text):
            listItem(
                indent: indent,
                marker: Image(systemName: done ? "checkmark.square.fill" : "square").foregroundStyle(done ? Color.accentColor : .secondary),
                text: text
            )
        case .quote(let text):
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 1).fill(.tertiary).frame(width: 2)
                Text(InlineMarkdown.attributed(text)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .code(let code):
            Text(code)
                .font(.system(.caption, design: .monospaced))
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary.opacity(0.6)))
        case .spacer:
            Color.clear.frame(height: 2)
        }
    }

    private func listItem(indent: Int, marker: some View, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            marker
            Text(InlineMarkdown.attributed(text))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, CGFloat(indent) * 12)
    }
}
