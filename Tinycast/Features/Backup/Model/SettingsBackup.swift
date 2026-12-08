import Foundation

/// A readable configuration snapshot; every field is optional, so an import merges.
struct SettingsBackup: Codable {

    var settings: SettingsData?
    var hotkeys: HotkeyBackup?
    var favoriteApps: [String]?
    var hiddenLauncherItems: [String]?
    var hiddenLauncherKinds: [String]?
    var launcherAliases: [String: String]?
    var pinnedEmoji: [String]?

    /// Enums store by raw value, so an unknown one is ignored rather than failing.
    struct SettingsData: Codable {
        // Adding a field here means adding it to SettingsBackupCoverage too, or `SettingsBackupTests` fails.
        // Carried, unlike the consent flags: recording your own copies grants no permission class.
        var clipboardEnabled: Bool?
        var clipboardRetentionDays: Int?
        var clipboardDefaultAction: String?
        var clipboardDisabledApps: [String]?
        var launchAtLogin: Bool?
        var hyperKey: String?
        var hyperKeyIncludesShift: Bool?
        var hyperKeyQuickPress: String?
        var hyperKeySecureInputCompatibility: Bool?
        var emojiSkinTone: String?
        var emojiGridColumns: Int?
        var showInMenuBar: Bool?
        var popToRootSeconds: Int?
        var escapeKeyBehavior: String?
        var appearance: String?
        var language: String?
        var calcNumberStyle: String?
        var interfaceSize: String?
        var compactMode: Bool?
        var compactBarCommands: [String]?
        var searchScopes: [String]?
        var launcherShowsSuggestions: Bool?
        var rootSearchSensitivity: String?
        var openOnCursorScreen: Bool?
        // Safe to carry: it grants no permission class, just repositions the window.
        var paletteDraggable: Bool?
        var animationsEnabled: Bool?
        var iconStyle: String?
        var fileSearchEnabled: Bool?
        var fileSearchScopes: [String]?
        var fileSearchIgnorePatterns: [String]?
        var fileSearchRemovedDefaultPatterns: [String]?
        var fileSearchShowInLauncher: Bool?
        var fileSearchIncludesHiddenFiles: Bool?
    }

    struct HotkeyBackup: Codable {
        /// Named apart from `commands`: the launcher toggle is the one action with no command row.
        var togglePalette: HotKeyBinding?
        var commands: [String: HotKeyBinding]?
        var apps: [String: HotKeyBinding]?
        var panes: [String: HotKeyBinding]?

        var count: Int {
            (togglePalette == nil ? 0 : 1) + (commands?.count ?? 0) + (apps?.count ?? 0)
                + (panes?.count ?? 0)
        }
    }

    struct ApplySummary {
        var settingsFields = 0
        var hotkeys = 0
        var favorites = 0
        var hiddenItems = 0
        var aliases = 0
        var pinnedEmoji = 0
    }
}

// MARK: - Slices

extension SettingsBackup {
    static let sliceCategories: [BackupCategory] = [.configuration]

    /// Sliced again on read, so a file can only apply the fields its own category owns.
    static func read(_ category: BackupCategory, from bundle: BackupBundle) -> SettingsBackup? {
        guard let data = try? Data(contentsOf: bundle.location(of: category)),
            let backup = try? SettingsBackup(json: data)
        else { return nil }
        return backup.slice(for: category)
    }

    func slice(for category: BackupCategory) -> SettingsBackup? {
        var part = SettingsBackup()
        switch category {
        case .configuration:
            part.settings = settings
            part.hotkeys = hotkeys
            part.favoriteApps = favoriteApps
            part.hiddenLauncherItems = hiddenLauncherItems
            part.hiddenLauncherKinds = hiddenLauncherKinds
            part.launcherAliases = launcherAliases
            part.pinnedEmoji = pinnedEmoji
        case .clipboard, .learning:
            return nil
        }
        return part
    }
}

// MARK: - Serialization

extension SettingsBackup {
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    init(json: Data) throws {
        self = try JSONDecoder().decode(SettingsBackup.self, from: json)
    }
}
