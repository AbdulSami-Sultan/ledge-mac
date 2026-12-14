import Foundation
import ServiceManagement

/// Thin wrapper around `SMAppService` for the "Launch at Login" toggle.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Notch View: could not update login item: \(error.localizedDescription)")
        }
    }
}
