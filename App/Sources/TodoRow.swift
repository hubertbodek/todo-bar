import AppKit
import SwiftUI
import TodoCore

struct TodoRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.snapshot) private var snapshot
    let todo: Todo
    let isExpanded: Bool
    let toggleExpanded: () -> Void
    let edit: () -> Void
    @State private var hovering = false
    @State private var showingReminder = false
    @State private var focusCustomTime = false

    private var chips: [LinkInfo] {
        todo.allLinks.compactMap { LinkClassifier.classify($0.url, title: $0.title) }
    }

    private var hasNotes: Bool { !(todo.notes ?? "").isEmpty }
    private var showActions: Bool { hovering || showingReminder }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Button {
                withAnimation(.snappy) { model.toggle(todo) }
            } label: {
                Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(todo.done ? Color.accentColor : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            .help(todo.done ? "Mark as not done" : "Mark as done")

            VStack(alignment: .leading, spacing: 5) {
                Text(InlineMarkdown.attributed(todo.title))
                    .strikethrough(todo.done, color: .secondary)
                    .foregroundStyle(todo.done ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if !chips.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(chips, id: \.url) { LinkChip(info: $0) }
                    }
                }

                if isExpanded, let notes = todo.notes, !notes.isEmpty {
                    MarkdownView(text: notes)
                        .font(.callout)
                        .padding(.top, 2)
                }

                if todo.isDue, let due = todo.remindedAt {
                    Text("Due \(ReminderText.short(due))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                } else if isExpanded {
                    // Only expanding changes the row's height. Hovering must not, or every row
                    // below jumps as the pointer moves down the list; the tooltip covers hover.
                    Text(metaLine)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(metaLine)

            HStack(alignment: .top, spacing: 4) {
                // The reminder time and the hover actions share one spot, so hovering doesn't reflow the title.
                ZStack(alignment: .topTrailing) {
                    if let remindAt = todo.remindAt, !todo.done {
                        Text(ReminderText.short(remindAt))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.top, 1)
                            .opacity(showActions ? 0 : 1)
                    }
                    HStack(spacing: 2) {
                        if !todo.done {
                            iconButton("alarm", help: "Remind me") {
                                focusCustomTime = false
                                showingReminder = true
                            }
                            .popover(isPresented: $showingReminder, arrowEdge: .bottom) {
                                ReminderPicker(todo: todo, focusField: focusCustomTime) { showingReminder = false }
                                    .environment(model)
                            }
                        }
                        iconButton("pencil", help: "Edit", action: edit)
                    }
                    .opacity(showActions ? 1 : 0)
                    .allowsHitTesting(showActions)
                }
                if hasNotes {
                    Button(action: toggleExpanded) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(isExpanded ? "Hide notes" : "Show notes")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .overlay(alignment: .topLeading) {
            if todo.isDue {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
                    .offset(x: 5, y: 13)
                    .help("Reminder")
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(hovering ? AnyShapeStyle(.quaternary.opacity(0.45)) : AnyShapeStyle(.clear))
                .padding(.horizontal, 4)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onAppear { if let snapshot { hovering = snapshot.hoveredID == todo.id } }
        .contextMenu { contextMenu }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }

    private var metaLine: String {
        var parts: [String] = []
        if let remindAt = todo.remindAt, !todo.done { parts.append("Reminds \(ReminderText.short(remindAt))") }
        if let source = todo.source { parts.append(source) }
        if !todo.tags.isEmpty { parts.append(todo.tags.map { "#\($0)" }.joined(separator: " ")) }
        if todo.done, let completed = todo.completedAt {
            parts.append("done \(completed.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))")
        } else {
            parts.append(todo.createdAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
        }
        parts.append(todo.id)
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button(todo.done ? "Mark as not done" : "Mark as done") { model.toggle(todo) }
        Button("Edit…", action: edit)
        if !todo.done {
            if todo.isFocused {
                Button("Remove from Focus") { withAnimation(.snappy) { model.setFocus(todo, false) } }
            } else {
                Button("Focus") { withAnimation(.snappy) { model.setFocus(todo, true) } }
            }
            Menu("Remind me") {
                ForEach(model.reminderPresets()) { preset in
                    Button("\(preset.title)  (\(ReminderText.presetDetail(preset.date)))") {
                        model.remind(todo, at: preset.date)
                    }
                }
                Divider()
                Button("Custom…") {
                    // Let the context menu close before the popover opens.
                    DispatchQueue.main.async {
                        focusCustomTime = true
                        showingReminder = true
                    }
                }
                if todo.remindAt != nil || todo.isDue {
                    Button(todo.isDue ? "Dismiss reminder" : "Clear reminder") { model.clearReminder(todo) }
                }
            }
            if todo.bucket == .now {
                Button("Move to Later") { withAnimation(.snappy) { model.move(todo, to: .later) } }
            } else {
                Button("Move to Now") { withAnimation(.snappy) { model.move(todo, to: .now) } }
            }
        }
        if !chips.isEmpty {
            Menu("Open link") {
                ForEach(chips, id: \.url) { info in
                    Button(info.label) { NSWorkspace.shared.open(info.url) }
                }
            }
            Button("Open all links") { chips.forEach { NSWorkspace.shared.open($0.url) } }
        }
        Divider()
        Button("Copy as Markdown") { model.copy(todo.markdown) }
        Button("Copy id (\(todo.id))") { model.copy(todo.id) }
        Divider()
        Button("Delete", role: .destructive) { withAnimation(.snappy) { model.delete(todo) } }
    }
}

/// Inline editor. Links are one per line, either a bare URL or `[title](url)`.
struct TodoEditor: View {
    let todo: Todo
    /// `nil` means cancelled.
    let onFinish: (TodoPatch?) -> Void

    @State private var title: String
    @State private var notes: String
    @State private var links: String
    @State private var bucket: Bucket
    @FocusState private var titleFocused: Bool

    init(todo: Todo, onFinish: @escaping (TodoPatch?) -> Void) {
        self.todo = todo
        self.onFinish = onFinish
        _title = State(initialValue: todo.title)
        _notes = State(initialValue: todo.notes ?? "")
        _links = State(initialValue: todo.links.map { link in
            link.title.map { "[\($0)](\(link.url))" } ?? link.url
        }.joined(separator: "\n"))
        _bucket = State(initialValue: todo.bucket)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Title", text: $title, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .focused($titleFocused)
                .onSubmit(save)

            label("Notes (markdown)")
            TextEditor(text: $notes)
                .font(.callout)
                .frame(height: 90)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.background))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))

            label("Links (one per line: url or [title](url))")
            TextEditor(text: $links)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 54)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.background))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))

            HStack {
                Picker("", selection: $bucket) {
                    ForEach(Bucket.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
                Spacer()
                Button("Cancel") { onFinish(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .onAppear { titleFocused = true }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func save() {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        onFinish(TodoPatch(
            title: title,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            bucket: bucket,
            links: LinkClassifier.extractLinks(from: links)
        ))
    }
}
