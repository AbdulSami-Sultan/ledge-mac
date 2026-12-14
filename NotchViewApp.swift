import SwiftUI

@main
struct NotchViewApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The app runs as an agent (LSUIElement = YES): no Dock icon, just this menu bar item.
        MenuBarExtra("Notch View", systemImage: "rectangle.topthird.inset.filled") {
            MenuBarContent()
        }
    }
}

private struct MenuBarContent: View {
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        Toggle("Launch at Login", isOn: $launchAtLogin)
            .onChange(of: launchAtLogin) { _, enabled in
                LoginItem.setEnabled(enabled)
            }
        Divider()
        Button("Quit Notch View") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
