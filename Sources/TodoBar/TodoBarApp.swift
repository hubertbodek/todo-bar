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
            MenuBarLabel(count: model.nowCount)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // LSUIElement covers the bundled app; this keeps `swift run` out of the Dock too.
        NSApp.setActivationPolicy(.accessory)
    }
}

struct MenuBarLabel: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Label("\(count)", systemImage: "checklist")
                .labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "checklist.checked")
        }
    }
}
