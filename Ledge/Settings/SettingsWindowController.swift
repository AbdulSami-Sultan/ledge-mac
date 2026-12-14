import AppKit
import SwiftUI

/// Owns the Settings window. Ledge is a menu bar agent with no Dock icon, so the window is
/// managed here instead of with a SwiftUI `Settings` scene, and can be opened from the
/// menu bar item or from the gear in the notch.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static private(set) var shared: SettingsWindowController?

    private let model: NotchViewModel
    private let permissions: PermissionCenter
    private let navigation = SettingsNavigation()
    private var window: NSWindow?

    static func configure(model: NotchViewModel) {
        shared = SettingsWindowController(model: model)
    }

    private init(model: NotchViewModel) {
        self.model = model
        permissions = PermissionCenter(calendarStore: model.calendar)
        super.init()
    }

    func show(_ section: SettingsSection? = nil) {
        if let section { navigation.section = section }
        let window = window ?? makeWindow()
        self.window = window
        permissions.refresh()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Ledge Settings"
        window.isReleasedWhenClosed = false
        // Open on the Space you're on, even over a full-screen app, like other menu bar apps' windows.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.toolbarStyle = .unified
        window.contentViewController = NSHostingController(
            rootView: SettingsView(navigation: navigation, permissions: permissions, model: model)
        )
        window.setContentSize(NSSize(width: 760, height: 560))
        window.center()
        window.setFrameAutosaveName("LedgeSettings")
        window.delegate = self
        return window
    }
}
