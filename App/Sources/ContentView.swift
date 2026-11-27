import SwiftUI
import TodoCore

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.snapshot) private var snapshot
    @State private var draft = ""
    @State private var showDone = false
    @State private var expanded: Set<String> = []
    @State private var editingID: String?
    /// A row is being dragged. Shows the Focus drop zone when Focus is empty.
    @State private var dragging = false
    @FocusState private var addFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            addField
            Divider()
            if model.todos.isEmpty {
                emptyState
            } else {
                list
            }
            if let error = model.lastError {
                errorBar(error)
            }
        }
        .frame(width: 400, height: 560)
        .background(PanelBackground())
        .background(WindowVisibilityReader { model.popoverVisible = $0 })
        .onAppear {
            model.reload()
            addFocused = true
            if let snapshot {
                draft = snapshot.draft
                showDone = snapshot.showDone
                expanded = snapshot.expanded
                editingID = snapshot.editingID
                dragging = snapshot.dragging
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Todo").font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            SettingsMenu()
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var subtitle: String {
        let now = model.open(.now).count, later = model.open(.later).count
        if now + later == 0 { return "All clear" }
        return "\(now) now · \(later) later"
    }

    private var addField: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill").foregroundStyle(.secondary)
            TextField("Add a todo (markdown, links; “later:” for Later)", text: $draft)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .onSubmit {
                    withAnimation(.snappy) { model.add(draft) }
                    draft = ""
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    // MARK: - List

    private var list: some View {
        // A plain VStack, not a LazyVStack. Rows vary in height (wrapped chips, expanded
        // notes), and the lazy stack's height estimates kept shifting the scroll offset,
        // which swapped the visible rows and re-estimated, forever: the panel hung at
        // 100% CPU. The list is a few dozen rows, so laziness buys nothing.
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                section(.focus)
                section(.now)
                section(.later)
                doneSection
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func section(_ section: ListSection) -> some View {
        let items = model.items(section)
        let visible = !items.isEmpty || section == .now || (section == .focus && dragging)
        if visible {
            SectionHeader(title: section.title, count: items.count, prominent: section == .focus)
                .dropDestination(for: String.self) { ids, _ in
                    drop(ids, in: section, before: items.first?.id)
                }
            if items.isEmpty {
                if section == .focus {
                    FocusDropZone { drop($0, in: .focus, before: nil) }
                } else {
                    Text("Nothing here. Ask your agent, or type above.")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }
            }
            ForEach(items) { todo in
                row(todo)
                    .onDrag {
                        beginDrag()
                        return NSItemProvider(object: todo.id as NSString)
                    }
                    .dropDestination(for: String.self) { ids, _ in
                        guard ids.first != todo.id else { return false }
                        return drop(ids, in: section, before: todo.id)
                    }
            }
        }
    }

    private func drop(_ ids: [String], in section: ListSection, before beforeID: String?) -> Bool {
        guard let id = ids.first else { return false }
        withAnimation(.snappy) {
            model.reorder(id: id, to: section, before: beforeID)
            dragging = false
        }
        return true
    }

    /// SwiftUI has no drag-ended callback, so watch the mouse button until it's released.
    private func beginDrag() {
        guard !dragging else { return }
        withAnimation(.snappy) { dragging = true }
        let timer = Timer(timeInterval: 0.15, repeats: true) { timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            MainActor.assumeIsolated {
                withAnimation(.snappy) { dragging = false }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    @ViewBuilder
    private var doneSection: some View {
        let done = model.completed
        if !done.isEmpty {
            HStack {
                Button {
                    withAnimation(.snappy) { showDone.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(showDone ? 90 : 0))
                        SectionHeader(title: "Done", count: done.count, padded: false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if showDone {
                    Button("Clear") { withAnimation(.snappy) { model.clearCompleted() } }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 4)

            if showDone {
                ForEach(done) { row($0) }
            }
        }
    }

    @ViewBuilder
    private func row(_ todo: Todo) -> some View {
        if editingID == todo.id {
            TodoEditor(todo: todo) { patch in
                if let patch { model.update(todo, patch) }
                editingID = nil
            }
        } else {
            TodoRow(
                todo: todo,
                isExpanded: expanded.contains(todo.id),
                toggleExpanded: {
                    withAnimation(.snappy(duration: 0.2)) {
                        if expanded.contains(todo.id) { expanded.remove(todo.id) } else { expanded.insert(todo.id) }
                    }
                },
                edit: { editingID = todo.id }
            )
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "checklist.checked")
                .font(.system(size: 30))
                .foregroundStyle(.tertiary)
            Text("No todos yet").font(.headline)
            Text("Type one above, or connect your agent from the ⋯ menu.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    private func errorBar(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(message).font(.caption).lineLimit(3)
            Spacer()
            Button {
                model.lastError = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(.bar)
    }
}

/// The menu bar window's translucent material turns muddy grey in light mode
/// over a dark wallpaper, washing out secondary text and chips. Lay an
/// almost-opaque light backing over it; dark mode keeps the plain material.
struct PanelBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if colorScheme == .light {
            Color(nsColor: .textBackgroundColor).opacity(0.94)
        }
    }
}

struct SectionHeader: View {
    let title: String
    let count: Int
    var padded = true
    /// Accent-colored, for Focus.
    var prominent = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(prominent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .kerning(0.6)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            if padded { Spacer() }
        }
        .padding(.horizontal, padded ? 14 : 0)
        .padding(.top, padded ? 12 : 0)
        .padding(.bottom, padded ? 4 : 0)
        .contentShape(Rectangle())
    }
}

/// Stands in for an empty Focus while a row is dragged.
struct FocusDropZone: View {
    let onDrop: ([String]) -> Bool
    @State private var targeted = false

    var body: some View {
        Text("Drop here to focus on it")
            .font(.callout)
            .foregroundStyle(targeted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(targeted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .dropDestination(for: String.self) { ids, _ in onDrop(ids) } isTargeted: { targeted = $0 }
    }
}

struct SettingsMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Section(model.mcp.statusLine) {
                Button("Copy Claude Code command") { model.copy(model.mcp.claudeCommand) }
                Button("Copy Codex config (config.toml)") { model.copy(model.mcp.codexConfig) }
                Button("Copy MCP JSON config") { model.copy(model.mcp.jsonConfig) }
                Button("New token…") { model.mcp.regenerateToken() }
                if case .failed = model.mcp.status {
                    Button("Restart MCP server") { model.mcp.start() }
                }
            }
            Section {
                Button("Copy open todos as Markdown") {
                    model.copy(model.todos.filter { !$0.done }.map(\.markdown).joined(separator: "\n"))
                }
                Button("Show data file in Finder") { model.revealStore() }
                Button("Reload") { model.reload() }
            }
            Section("Reminders") {
                Toggle("Notifications", isOn: Binding(
                    get: { model.notificationsEnabled },
                    set: { model.notificationsEnabled = $0 }
                ))
                Toggle("Keep reminders in work hours (Mon–Fri, 9–17)", isOn: Binding(
                    get: { model.workHoursOnly },
                    set: { model.workHoursOnly = $0 }
                ))
            }
            if model.isBundled {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.launchAtLogin = $0 }
                ))
            }
            Divider()
            Button("Quit Agido") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 15))
        }
        .overlay(alignment: .topTrailing) {
            // Red dot when agents can't reach the app.
            if case .failed = model.mcp.status {
                Circle().fill(.red).frame(width: 6, height: 6).offset(x: 1, y: -1)
            }
        }
        .help(model.mcp.statusLine)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
