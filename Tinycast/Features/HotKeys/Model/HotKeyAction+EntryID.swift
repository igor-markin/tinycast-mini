import Foundation

extension HotKeyAction {
    /// A row's action from its ID alone; apps and panes are keyed by bundle ID instead.
    init?(entryID: String) {
        guard let command = CommandID(rawValue: entryID), let action = command.hotKeyAction
        else { return nil }
        self = action
    }

    /// The inverse of `init?(entryID:)`; nil for the actions no row ID names.
    var entryID: String? {
        switch self {
        case .command(let id): id.hotKeyAction == nil ? nil : id.rawValue
        case .togglePalette, .app, .settingsPane: nil
        }
    }
}
