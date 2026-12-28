import Foundation
import Testing

@testable import Tinycast

@MainActor
struct AppSettingsTests {
    private let scratch: ScratchDefaults
    private let settings: AppSettings

    init() throws {
        scratch = try ScratchDefaults("app-settings")
        settings = AppSettings(defaults: scratch.defaults, domain: scratch.name)
    }

    @Test func aFreshInstallHasTheShippedDefaults() {
        #expect(settings.clipboardEnabled)
        #expect(!settings.clipboardTextSearchEnabled)
        #expect(settings.clipboardRetention == .threeMonths)
        #expect(settings.clipboardDefaultAction == .paste)
        #expect(settings.clipboardDisabledApps == ["com.apple.keychainaccess", "com.apple.Passwords"])
        #expect(!settings.fileSearchEnabled)
        #expect(settings.fileSearchScopes == FileSearchScope.defaultScopes)
        #expect(settings.hyperKey == .none)
        #expect(settings.compactMode)
        #expect(settings.showInMenuBar)
        #expect(settings.popToRootTimeout == .immediately)
    }

    @Test func everyChangeSurvivesARelaunch() {
        change(settings)
        expectChanged(AppSettings(defaults: scratch.defaults, domain: scratch.name))
    }

    @Test func aReloadAdoptsWhatTheOtherProcessStored() {
        let other = AppSettings(defaults: scratch.defaults, domain: scratch.name)
        change(other)
        #expect(settings.clipboardEnabled)
        settings.reload()
        expectChanged(settings)
    }

    @Test func aClearedListStaysCleared() {
        settings.clipboardDisabledApps = []
        settings.fileSearchScopes = []
        settings.searchScopes = []
        let relaunched = AppSettings(defaults: scratch.defaults, domain: scratch.name)
        #expect(relaunched.clipboardDisabledApps.isEmpty)
        #expect(relaunched.fileSearchScopes.isEmpty)
        #expect(relaunched.searchScopes.isEmpty)
    }

    @Test(arguments: [
        AppSettingsKey.clipboardDefaultAction, .hyperKey, .hyperKeyQuickPress, .escapeKeyBehavior,
        .appearance, .interfaceSize, .iconStyle, .rootSearchSensitivity
    ])
    func anUnknownStoredChoiceFallsBackToTheDefault(_ key: AppSettingsKey) {
        scratch.defaults.set("no-such-choice", forKey: key.rawValue)
        let read = AppSettings(defaults: scratch.defaults, domain: scratch.name)
        #expect(read.clipboardDefaultAction == settings.clipboardDefaultAction)
        #expect(read.hyperKey == settings.hyperKey)
        #expect(read.hyperKeyQuickPress == settings.hyperKeyQuickPress)
        #expect(read.escapeKeyBehavior == settings.escapeKeyBehavior)
        #expect(read.appearance == settings.appearance)
        #expect(read.interfaceSize == settings.interfaceSize)
        #expect(read.iconStyle == settings.iconStyle)
        #expect(read.rootSearchSensitivity == settings.rootSearchSensitivity)
    }

    @Test func aPalettePositionBelongsToItsDisplay() {
        settings.setPalettePosition(CGPoint(x: 10, y: 20), on: "built-in", expandedCenter: true)
        #expect(settings.palettePosition(on: "built-in") == CGPoint(x: 10, y: 20))
        #expect(settings.palettePosition(on: "external") == nil)
        #expect(settings.paletteExpandedCenterDisplays == ["built-in"])

        settings.setPalettePosition(nil, on: "built-in", expandedCenter: true)
        #expect(settings.palettePosition(on: "built-in") == nil)
        #expect(settings.paletteExpandedCenterDisplays.isEmpty)
    }

    private func change(_ settings: AppSettings) {
        settings.clipboardEnabled = false
        settings.clipboardTextSearchEnabled = true
        settings.clipboardDefaultAction = .pastePlainText
        settings.clipboardDisabledApps = ["com.example.secret"]
        settings.hyperKeyIncludesShift = false
        settings.popToRootTimeout = .afterThirty
        settings.compactMode = false
        settings.showInMenuBar = false
        settings.autoSwitchInputSourceID = "com.apple.keylayout.ABC"
        settings.fileSearchEnabled = true
        settings.fileSearchScopes = ["~/Documents"]
        settings.fileSearchIgnorePatterns = ["*.log"]
        settings.fileSearchIncludesHiddenFiles = true
    }

    private func expectChanged(
        _ settings: AppSettings, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(!settings.clipboardEnabled, sourceLocation: sourceLocation)
        #expect(settings.clipboardTextSearchEnabled, sourceLocation: sourceLocation)
        #expect(settings.clipboardDefaultAction == .pastePlainText, sourceLocation: sourceLocation)
        #expect(settings.clipboardDisabledApps == ["com.example.secret"], sourceLocation: sourceLocation)
        #expect(!settings.hyperKeyIncludesShift, sourceLocation: sourceLocation)
        #expect(settings.popToRootTimeout == .afterThirty, sourceLocation: sourceLocation)
        #expect(!settings.compactMode, sourceLocation: sourceLocation)
        #expect(!settings.showInMenuBar, sourceLocation: sourceLocation)
        #expect(
            settings.autoSwitchInputSourceID == "com.apple.keylayout.ABC", sourceLocation: sourceLocation)
        #expect(settings.fileSearchEnabled, sourceLocation: sourceLocation)
        #expect(settings.fileSearchScopes == ["~/Documents"], sourceLocation: sourceLocation)
        #expect(settings.fileSearchIgnorePatterns == ["*.log"], sourceLocation: sourceLocation)
        #expect(settings.fileSearchIncludesHiddenFiles, sourceLocation: sourceLocation)
    }
}
