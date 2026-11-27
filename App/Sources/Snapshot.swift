import AppKit
import SwiftUI
import TodoCore

/// UI state a snapshot sets on the real views: what the pointer, a drag or a click would otherwise do.
struct SnapshotState {
    var hoveredID: String?
    var editingID: String?
    var expanded: Set<String> = []
    var showDone = false
    var dragging = false
    /// Typed into the add field.
    var draft = ""
    /// Typed into the reminder picker's custom field.
    var reminderText = ""
}

extension EnvironmentValues {
    @Entry var snapshot: SnapshotState? = nil
}

/// `Agido --snapshot [--out DIR] [--store FILE] [--scene NAME]… [--appearance light|dark]`
///
/// Renders the real views to PNGs in an offscreen window and exits. Nothing appears on screen,
/// the pointer and keyboard focus stay with the user, and no MCP server or menu bar item starts.
/// Each scene works on its own copy of the store (built-in demo data unless `--store` is given),
/// so the source file is never written. The app is sandboxed: `--out` and `--store` must be inside
/// its container; `scripts/snapshot.sh` copies files in and out.
@MainActor
enum Snapshotter {
    struct Scene {
        let name: String
        let summary: String
        var size = CGSize(width: 400, height: 560)
        /// Changes the scene's copy of the todos before rendering.
        var prepare: (inout [Todo]) -> Void = { _ in }
        var state: ([Todo]) -> SnapshotState = { _ in SnapshotState() }
        /// The reminder picker for a todo, instead of the whole list.
        var pickerFor: (([Todo]) -> Todo?)?
    }

    static let scenes: [Scene] = [
        Scene(name: "list", summary: "The list as it opens"),
        Scene(name: "hover", summary: "Pointer over the first Now row (alarm and pencil showing)",
              state: { SnapshotState(hoveredID: firstOpen($0, focused: false)?.id) }),
        Scene(name: "notes", summary: "Notes expanded on every todo that has them",
              state: { SnapshotState(expanded: Set($0.filter { !($0.notes ?? "").isEmpty }.map(\.id))) }),
        Scene(name: "editor", summary: "Editing the first Now todo",
              state: { SnapshotState(editingID: firstOpen($0, focused: false)?.id) }),
        Scene(name: "drag-focus", summary: "Dragging a row while Focus is empty (drop zone showing)",
              prepare: { todos in for i in todos.indices { todos[i].focusedAt = nil } },
              state: { _ in SnapshotState(dragging: true) }),
        Scene(name: "done", summary: "Done section expanded",
              state: { _ in SnapshotState(showDone: true) }),
        Scene(name: "empty", summary: "No todos at all",
              prepare: { $0 = [] }),
        Scene(name: "reminder-picker", summary: "Reminder picker with a typed time",
              state: { _ in SnapshotState(reminderText: "tomorrow 10") },
              pickerFor: { firstOpen($0, focused: false) }),
    ]

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        DispatchQueue.main.async {
            do {
                try run(Array(CommandLine.arguments.dropFirst()))
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("snapshot: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        app.run()
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static func run(_ args: [String]) throws {
        var out = FileManager.default.temporaryDirectory.appendingPathComponent("agido-snapshots")
        var source: URL?
        var names: [String] = []
        var appearances: [NSAppearance.Name] = [.aqua, .darkAqua]
        var iterator = args.makeIterator()
        while let arg = iterator.next() {
            switch arg {
            case "--snapshot": break
            case "--out": out = URL(fileURLWithPath: try value(&iterator, arg))
            case "--store": source = URL(fileURLWithPath: try value(&iterator, arg))
            case "--scene": names.append(try value(&iterator, arg))
            case "--appearance":
                switch try value(&iterator, arg) {
                case "light": appearances = [.aqua]
                case "dark": appearances = [.darkAqua]
                default: throw Failure("--appearance is light or dark")
                }
            case "--list":
                for scene in scenes { print("\(scene.name)\t\(scene.summary)") }
                return
            default: throw Failure("unknown argument \(arg)")
            }
        }
        let selected = names.isEmpty ? scenes : try names.map { name in
            guard let scene = scenes.first(where: { $0.name == name }) else {
                throw Failure("no scene '\(name)'. Scenes: \(scenes.map(\.name).joined(separator: ", "))")
            }
            return scene
        }

        let base = try source.map { try TodoStore(fileURL: $0).load() } ?? demoTodos()
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("agido-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }

        for scene in selected {
            var todos = base
            scene.prepare(&todos)
            let store = TodoStore(fileURL: work.appendingPathComponent(scene.name).appendingPathComponent("todos.json"))
            try store.mutate { $0 = todos }
            let model = AppModel(store: store, live: false)
            let state = scene.state(model.todos)
            for appearance in appearances {
                let suffix = appearances.count > 1 && appearance == .darkAqua ? "-dark" : ""
                let file = out.appendingPathComponent("\(scene.name)\(suffix).png")
                if let pickerFor = scene.pickerFor {
                    guard let todo = pickerFor(model.todos) else { throw Failure("scene \(scene.name) found no todo") }
                    try render(
                        ReminderPicker(todo: todo, dismiss: {}).environment(model).environment(\.snapshot, state),
                        size: nil, appearance: appearance, to: file
                    )
                } else {
                    try render(
                        ContentView().environment(model).environment(\.snapshot, state),
                        size: scene.size, appearance: appearance, to: file
                    )
                }
                print(file.path)
            }
        }
    }

    private static func value(_ iterator: inout IndexingIterator<[String]>, _ flag: String) throws -> String {
        guard let value = iterator.next() else { throw Failure("\(flag) needs a value") }
        return value
    }

    /// Lays the view out in a borderless window far off every screen and draws it into a bitmap.
    private static func render<V: View>(_ view: V, size: CGSize?, appearance: NSAppearance.Name, to url: URL) throws {
        // The real panel sits on the menu bar window's material; give the snapshot a solid stand-in.
        let root = view.background(Color(nsColor: .windowBackgroundColor))
        let hosting = NSHostingView(rootView: root)
        let fitted = size ?? hosting.fittingSize
        let window = NSWindow(
            contentRect: CGRect(x: -20_000, y: -20_000, width: fitted.width, height: fitted.height),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        // Let onAppear state changes and layout settle.
        for _ in 0..<3 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            hosting.layoutSubtreeIfNeeded()
        }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw Failure("could not allocate a bitmap")
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw Failure("could not encode PNG") }
        try png.write(to: url)
    }

    private static func firstOpen(_ todos: [Todo], focused: Bool) -> Todo? {
        todos.first { !$0.done && $0.bucket == .now && $0.isFocused == focused }
    }

    /// Demo data only (`acme/widgets`, `ENG-…`): snapshots end up in public PRs.
    static func demoTodos(now: Date = Date()) -> [Todo] {
        let calendar = Calendar.current
        let hour: TimeInterval = 3600
        let monday = calendar.nextDate(after: now, matching: DateComponents(hour: 9, weekday: 2), matchingPolicy: .nextTime)!
        func todo(_ id: String, _ title: String, _ bucket: Bucket, _ order: Double,
                  links: [TodoLink] = [], notes: String? = nil, source: String? = nil,
                  focused: Bool = false, remindAt: Date? = nil, done: Bool = false) -> Todo {
            Todo(id: id, title: title, notes: notes, bucket: bucket, done: done, links: links, source: source,
                 order: order, createdAt: now - 3 * hour, updatedAt: now,
                 completedAt: done ? now - hour : nil, remindAt: remindAt,
                 focusedAt: focused ? now - hour : nil)
        }
        return [
            todo("k3x9p", "Review PR acme/widgets#42", .now, 1,
                 links: [TodoLink(url: "https://github.com/acme/widgets/pull/42")],
                 source: "Daily 2026-11-27", focused: true),
            todo("f4q8t", "Fix flaky `checkout` test in CI", .now, 2,
                 links: [TodoLink(url: "https://github.com/acme/widgets/actions/runs/123", title: "CI run")],
                 notes: "Fails about 1 in 5 runs.\n\n- [x] Reproduce locally\n- [ ] Pin the clock in `CheckoutTests`",
                 source: "Claude Code"),
            todo("m2a7q", "Reply to ENG-123 thread", .now, 3,
                 links: [TodoLink(url: "https://linear.app/acme/issue/ENG-123")]),
            todo("p8d1z", "Write release notes for v1.4", .now, 4),
            todo("h7c4n", "Follow up with design on ENG-130", .later, 5,
                 links: [TodoLink(url: "https://linear.app/acme/issue/ENG-130")], remindAt: monday),
            todo("d5n2k", "Look into slow `search` endpoint", .later, 6),
            todo("e9r4m", "Try the new linter config", .later, 7),
            todo("a1b2c", "Merge acme/widgets#40", .now, 0,
                 links: [TodoLink(url: "https://github.com/acme/widgets/pull/40")], done: true),
        ]
    }
}
