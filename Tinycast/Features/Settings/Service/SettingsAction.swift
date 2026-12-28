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
    case showOnboarding

    var presentsWindow: Bool {
        switch self {
        case .showOnboarding: true
        default: false
        }
    }
}
