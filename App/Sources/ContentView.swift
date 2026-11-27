import SwiftUI
import TodoCore

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var showDone = false
    @State private var expanded: Set<String> = []
    @State private var editingID: String?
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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                section(.now)
                section(.later)
                doneSection
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func section(_ bucket: Bucket) -> some View {
        let items = model.open(bucket)
        if !items.isEmpty || bucket == .now {
            SectionHeader(title: bucket.title, count: items.count)
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first else { return false }
                    withAnimation(.snappy) { model.reorder(id: id, to: bucket, before: items.first?.id) }
                    return true
                }
            if items.isEmpty {
                Text("Nothing here. Ask your agent, or type above.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            }
            ForEach(items) { todo in
                row(todo)
                    .draggable(todo.id)
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first, id != todo.id else { return false }
                        withAnimation(.snappy) { model.reorder(id: id, to: bucket, before: todo.id) }
                        return true
                    }
            }
        }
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

    var body: some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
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
            Button("Quit Todo Bar") { NSApplication.shared.terminate(nil) }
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
