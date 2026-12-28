import Foundation

/// What the main app and Settings' own process say to each other over their link.
enum SettingsWire {
    enum ToSettings: Codable, Sendable {
        case show(UUID, SettingsRequest)
        case changed(SharedChange)
        case status(MainAppStatus)
        case readyToClose
    }

    enum ToMainApp: Codable, Sendable {
        case changed(SharedChange)
        /// Sent at once, never debounced: the main app's shortcuts go quiet before a key lands.
        case recordingShortcut(Bool)
        case perform(SettingsAction)
        /// The window is up; macOS lets only the app the user just addressed bring it forward.
        case activate(UUID)
        case closing
    }
}
