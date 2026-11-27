import AppKit
import SwiftUI
import TodoCore

@main
enum Main {
    static func main() {
        // `--snapshot` renders the list to PNGs offscreen and exits, without a menu bar item.
        if CommandLine.arguments.contains("--snapshot") {
            Snapshotter.main()
        } else {
            AgidoApp.main()
        }
    }
}

struct AgidoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environment(model)
        } label: {
            MenuBarLabel(count: model.nowCount, alert: model.hasUnseenReminders)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Belt and braces next to LSUIElement: never show a Dock icon.
        NSApp.setActivationPolicy(.accessory)
    }
}

struct MenuBarLabel: View {
    let count: Int
    /// A reminder went off and the list hasn't been opened since.
    var alert = false

    var body: some View {
        // The brand glyph is a template image, so macOS tints it like any menu bar icon.
        let icon = alert ? Image(systemName: "bell.badge") : Image("MenuBarIcon")
        if count > 0 {
            Label { Text("\(count)") } icon: { icon }
                .labelStyle(.titleAndIcon)
        } else {
            icon
        }
    }
}
