import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var notchController: NotchWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController()
        controller.show()
        notchController = controller
        SettingsWindowController.configure(model: controller.model)
        // Development flag: -LedgeOpenSettings permissions|features|ambient|data|about
        if let page = UserDefaults.standard.string(forKey: "LedgeOpenSettings") {
            SettingsWindowController.shared?.show(SettingsSection(rawValue: page) ?? .permissions)
        }

        // Re-anchor the panel when displays are plugged in/out or resolution changes.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @objc private func screenParametersChanged() {
        notchController?.reposition()
    }
}
