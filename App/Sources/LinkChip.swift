import AppKit
import SwiftUI
import TodoCore

extension LinkKind {
    var symbol: String {
        switch self {
        case .github: "chevron.left.forwardslash.chevron.right"
        case .linear: "circle.dashed.inset.filled"
        case .slack: "number"
        case .fireflies: "waveform"
        case .t3: "bubble.left.and.text.bubble.right"
        case .notion: "doc.text"
        case .figma: "paintpalette"
        case .vercel: "triangle.fill"
        case .google: "doc.richtext"
        case .web: "link"
        }
    }

    var tint: Color {
        switch self {
        case .github: .primary
        case .linear: Color(red: 0.37, green: 0.42, blue: 0.82)
        case .slack: Color(red: 0.88, green: 0.12, blue: 0.35)
        case .fireflies: Color(red: 0.55, green: 0.27, blue: 0.85)
        case .t3: .orange
        case .notion: .primary
        case .figma: Color(red: 0.95, green: 0.32, blue: 0.2)
        case .vercel: .primary
        case .google: .blue
        case .web: .secondary
        }
    }
}

struct LinkChip: View {
    let info: LinkInfo
    @State private var hovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(info.url)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: info.kind.symbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(info.kind.tint)
                Text(info.label)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(.caption)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .frame(maxWidth: 240)
            .background(Capsule().fill(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.quaternary.opacity(0.5))))
            .overlay(Capsule().strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(info.url.absoluteString)
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(info.url) }
            Button("Copy link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(info.url.absoluteString, forType: .string)
            }
        }
    }
}

/// Wraps children onto new lines when they run out of width.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for (index, size) in zip(row.indices, row.sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for (index, subview) in subviews.enumerated() {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, maxWidth)
            if !current.indices.isEmpty, current.width + spacing + size.width > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
            current.sizes.append(size)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
