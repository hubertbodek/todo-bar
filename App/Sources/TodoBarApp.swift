import AppKit
import SwiftUI
import TodoCore

@main
struct TodoBarApp: App {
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
        let symbol = alert ? "bell.badge" : count > 0 ? "checklist" : "checklist.checked"
        if count > 0 {
            Label("\(count)", systemImage: symbol)
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: symbol)
        }
    }
}
