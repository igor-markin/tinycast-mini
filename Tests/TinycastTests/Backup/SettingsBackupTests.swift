import Foundation
import Testing

@testable import Tinycast

struct SettingsBackupTests {
    @Test func everyPreferenceIsClassifiedExactlyOnce() {
        let keys = Set(AppSettingsKey.allCases.map(\.rawValue))
        let mirrored = SettingsBackupCoverage.mirrored.values.map(\.rawValue)
        let excluded = Set(SettingsBackupCoverage.deliberatelyExcluded.keys)
        #expect(keys.subtracting(mirrored).subtracting(excluded).isEmpty)
        #expect(excluded.subtracting(keys).isEmpty)
        #expect(excluded.isDisjoint(with: mirrored))
        #expect(Dictionary(grouping: mirrored, by: { $0 }).filter { $0.value.count > 1 }.keys.isEmpty)
    }

    @Test(arguments: [
        ("fileSearchEnabled", AppSettingsKey.fileSearchEnabled),
        ("fileSearchScopes", .fileSearchScopes),
        ("fileSearchIgnorePatterns", .fileSearchIgnorePatterns),
        ("fileSearchRemovedDefaultPatterns", .fileSearchRemovedDefaultPatterns),
        ("compactBarCommands", .compactBarCommands),
        ("clipboardEnabled", .clipboardEnabled),
        ("emojiGridColumns", .emojiGridColumns)
    ])
    func backedUpFieldsReadTheMatchingPreference(_ field: String, _ key: AppSettingsKey) {
        #expect(SettingsBackupCoverage.mirrored[field] == key)
    }

    @Test(arguments: [
        AppSettingsKey.clipboardTextSearchEnabled, .allowedDeepLinks, .settingsFileEnabled
    ])
    func capabilityGrantsStayOutOfBackups(_ key: AppSettingsKey) {
        #expect(SettingsBackupCoverage.deliberatelyExcluded[key.rawValue] != nil)
        #expect(!SettingsBackupCoverage.mirrored.values.contains(key))
    }

    @Test(arguments: SettingsBackupCoverage.deliberatelyExcluded.sorted { $0.key < $1.key })
    func eachExclusionExplainsItsReason(_ key: String, _ reason: String) {
        let trimmed = reason.trimmingCharacters(in: .whitespaces)
        #expect(trimmed.count > key.count)
        #expect(trimmed.contains(" "))
    }

    @Test func externalFieldsHaveNoPreferenceKeyOrMirror() {
        let external = Set(SettingsBackupCoverage.externallySourced.keys)
        #expect(external.isDisjoint(with: SettingsBackupCoverage.mirrored.keys))
        #expect(external.isDisjoint(with: AppSettingsKey.allCases.map(\.rawValue)))
    }

    @Test func hotkeyBackupCountsEveryBindingItCarries() {
        var hotkeys = SettingsBackup.HotkeyBackup()
        #expect(hotkeys.count == 0)
        hotkeys.togglePalette = .globe
        hotkeys.commands = ["a": .globe, "b": .doubleGlobe]
        hotkeys.apps = ["com.example.app": .globe]
        #expect(hotkeys.count == 4)
    }
}
