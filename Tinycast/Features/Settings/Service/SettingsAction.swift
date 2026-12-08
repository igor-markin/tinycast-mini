import Foundation

/// Work a pane asks of the main app, because the engine or surface it needs runs only there.
enum SettingsAction: Codable, Sendable {
    case resetLauncherRanking
    case inspectHyperKey(diagnostics: Bool)
    case restartHyperKey
    case setShortcut(HotKeyAction, HotKeyBinding?)
    case clearClipboardHistory
    case rebuildFileIndex
    case refreshFileAccess
    case setSettingsFile(SettingsFileChange)
    case discardBackup(UUID)
    case showOnboarding

    var presentsWindow: Bool {
        switch self {
        case .showOnboarding: true
        default: false
        }
    }
}

/// What the Backup pane decided about the settings file, after asking in its own window.
enum SettingsFileChange: Codable, Sendable {
    case stop
    case start(importing: Bool)
}
