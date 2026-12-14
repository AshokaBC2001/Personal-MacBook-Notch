import Foundation
import ServiceManagement

/// "Open at Login" via the system login-items list (Settings → General → Login Items).
@MainActor
enum LoginItem {
    private static let setUpKey = "loginItem.didSetUp"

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
            NSLog("Personal Notch: login item change failed: \(error.localizedDescription)")
        }
    }

    /// Turns "Open at Login" on once, the first time the app runs from the
    /// Applications folder. After that it's left to the user's choice.
    static func enableOnFirstInstall() {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/"),
              !UserDefaults.standard.bool(forKey: setUpKey)
        else { return }
        UserDefaults.standard.set(true, forKey: setUpKey)
        if !isEnabled { setEnabled(true) }
    }
}
