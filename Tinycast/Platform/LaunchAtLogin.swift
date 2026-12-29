import OSLog
import ServiceManagement

enum LaunchAtLogin {
    private static let logger = Logger(subsystem: "com.tinycast", category: "LaunchAtLogin")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// False when macOS kept the old state; one it holds for approval opens Login Items.
    static func set(_ enabled: Bool) -> Bool {
        guard enabled != isEnabled else { return true }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            logger.error("Launch at login change failed: \(error.localizedDescription, privacy: .public)")
        }
        if enabled, SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        return enabled == isEnabled
    }
}
