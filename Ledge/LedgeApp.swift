import SwiftUI

@main
struct LedgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The app runs as an agent (LSUIElement = YES): no Dock icon, just this menu bar item.
        MenuBarExtra("Ledge", systemImage: "rectangle.topthird.inset.filled") {
            MenuBarContent()
        }
    }
}

private struct MenuBarContent: View {
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        Button("Settings…") { SettingsWindowController.shared?.show() }
            .keyboardShortcut(",")
        Button("Permissions…") { SettingsWindowController.shared?.show(.permissions) }
        Divider()
        Toggle("Launch at Login", isOn: $launchAtLogin)
            .onChange(of: launchAtLogin) { _, enabled in
                LoginItem.setEnabled(enabled)
            }
        Divider()
        Button("Quit Ledge") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
