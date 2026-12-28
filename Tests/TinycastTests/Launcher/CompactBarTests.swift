import Foundation
import Testing

@testable import Tinycast

@MainActor
struct CompactBarTests {
    static let defaults = CommandID.defaultCompactBarCommands
    static let chosen: [CommandID] = [.searchFiles, .clipboardHistory]
    static let key = AppSettingsKey.compactBarCommands.rawValue

    // MARK: The commands

    @Test func theAlwaysOnCommandsLeadTheDefault() {
        #expect(Self.defaults == [.clipboardHistory, .searchFiles])
    }

    @Test func twoDestinationsAreSupported() {
        #expect(CommandID.compactBarOptions.count == 2)
    }

    @Test func anEmptyListMeansNoShortcuts() {
        #expect(CommandID.compactBarCommands(from: []) == [])
    }

    @Test func everyAdditionalDestinationKeepsItsOrder() {
        #expect(CommandID.compactBarCommands(from: Self.chosen.map(\.rawValue)) == Self.chosen)
    }

    @Test(arguments: [
        ["unknown"], [CommandID.quit.rawValue],
        [CommandID.searchFiles.rawValue, CommandID.searchFiles.rawValue],
        CommandID.allCases.prefix(5).map(\.rawValue)
    ])
    func anInvalidCommandListIsRejectedWhole(_ identifiers: [String]) {
        #expect(CommandID.compactBarCommands(from: identifiers) == nil)
    }

    // MARK: The keyboard walk

    @Test(arguments: 0...CommandID.compactBarLimit)
    func theArrowsWalkFromSearchThroughEverySlotAndBack(_ count: Int) {
        let commands = Array(Self.defaults.prefix(count))
        var selection = CompactBarSelection()
        selection.move(by: -1, commands: commands)
        #expect(selection.command == nil, "Left stops at Search")
        for command in commands {
            selection.move(by: 1, commands: commands)
            #expect(selection.command == command, "Right follows the configured order")
        }
        selection.move(by: 1, commands: commands)
        #expect(selection.command == commands.last, "Right stops at the last visible slot")
        for _ in commands { selection.move(by: -1, commands: commands) }
        #expect(selection.command == nil, "Left returns to Search")
    }

    @Test func reorderingKeepsTheSelectedCommand() {
        var selection = CompactBarSelection(command: .searchFiles)
        selection.reconcile(commands: [.searchFiles, .clipboardHistory])
        #expect(selection.command == .searchFiles)
    }

    @Test func removingTheSelectedCommandReturnsToSearch() {
        var selection = CompactBarSelection(command: .searchFiles)
        selection.reconcile(commands: [.clipboardHistory])
        #expect(selection.command == nil)
    }

    @Test func anObsoleteSelectionStartsFromSearch() {
        var selection = CompactBarSelection(command: .quit)
        selection.move(by: 1, commands: Self.defaults)
        #expect(selection.command == Self.defaults.first)
    }

    // MARK: Preferences

    static func stored(in defaults: UserDefaults) -> [CommandID]? {
        defaults.stringArray(forKey: key).flatMap(CommandID.compactBarCommands(from:))
    }

    @Test func missingPreferencesUseTheDefaults() throws {
        let scratch = try ScratchDefaults("compact-bar")
        #expect((Self.stored(in: scratch.defaults) ?? Self.defaults) == Self.defaults)
    }

    @Test func identifiersRoundTripThroughPreferences() throws {
        let scratch = try ScratchDefaults("compact-bar")
        scratch.defaults.set(Self.chosen.map(\.rawValue), forKey: Self.key)
        #expect(Self.stored(in: scratch.defaults) == Self.chosen)
    }

    @Test func anExplicitlyEmptyPreferenceStaysEmpty() throws {
        let scratch = try ScratchDefaults("compact-bar")
        scratch.defaults.set([String](), forKey: Self.key)
        #expect(Self.stored(in: scratch.defaults) == [])
    }
}
