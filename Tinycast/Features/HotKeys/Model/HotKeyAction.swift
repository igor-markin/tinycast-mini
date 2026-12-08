import Foundation

enum HotKeyAction: Codable, Hashable, Sendable {
    /// Fixed actions with no command row of their own.
    case togglePalette
    /// Parameterised over the catalog, so a new built-in command is bindable with no case here.
    case command(CommandID)
    case app(bundleID: String)
    case settingsPane(bundleID: String)

    /// The UserDefaults key, and the `HotKeyCenter` registration id: one per action.
    var defaultsKey: String {
        switch self {
        case .togglePalette: "hotkey.togglePalette"
        case .command(let id): "hotkey." + id.rawValue
        case .app(let bundleID): "hotkey.app." + bundleID
        case .settingsPane(let bundleID): "hotkey.pane." + bundleID
        }
    }

    static let builtInActions: [HotKeyAction] =
        [.togglePalette] + CommandID.allCases.compactMap(\.hotKeyAction)
}
