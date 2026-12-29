import Carbon.HIToolbox
import CoreFoundation
import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

@MainActor
struct HotKeyDispatchTests {
    nonisolated static let includesShift = [false, true]

    // MARK: Secure Input equivalents

    @Test(arguments: includesShift)
    func theEquivalentAnswersOnlyToRightControl(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        let equivalent = try #require(hyper.center.entries[HyperCommand.equivalentID])

        equivalent.tap(ControlSide.left.flags)
        #expect(hyper.presses == 0)

        equivalent.tap(ControlSide.unknown.flags)
        #expect(hyper.presses == 0)

        equivalent.tap(ControlSide.right.flags)
        #expect(hyper.presses == 1)

        equivalent.tap(ControlSide.both.flags)
        #expect(hyper.presses == 2)
    }

    @Test(arguments: includesShift)
    func aSharedControlCombinationHasOneRegistration(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        hyper.manager.setBinding(.combo(hyper.control), for: .togglePalette)
        #expect(hyper.center.entries.values.count { $0.shortcut == hyper.control } == 1)
    }

    @Test(arguments: includesShift)
    func sharedControlCanRouteHyperToTheCommand(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        hyper.manager.setBinding(.combo(hyper.control), for: .togglePalette)
        let shared = try #require(hyper.center.entries[HyperCommand.equivalentID])

        shared.tap(ControlSide.left.flags)
        #expect(hyper.paletteToggles == 1)
        #expect(hyper.presses == 0)

        shared.tap(ControlSide.right.flags)
        #expect(hyper.paletteToggles == 1)
        #expect(hyper.presses == 1)
    }

    @Test(arguments: includesShift)
    func recordingClearsAHeldHyperPressRoute(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        hyper.manager.setBinding(.combo(hyper.control), for: .togglePalette)
        try #require(hyper.center.entries[HyperCommand.equivalentID]).press(ControlSide.right.flags)
        #expect(hyper.presses == 1)
        hyper.manager.recordingAction = .togglePalette
        hyper.manager.recordingAction = nil
        let resumed = try #require(hyper.center.entries[HyperCommand.equivalentID])
        resumed.tap(ControlSide.left.flags)
        #expect(hyper.presses == 1)
        #expect(hyper.paletteToggles == 1)

        resumed.press(ControlSide.right.flags)
        #expect(hyper.presses == 2)
        #expect(hyper.paletteToggles == 1)
    }

    @Test(arguments: includesShift)
    func leavingSecureInputRestoresTheOrdinaryRegistration(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        hyper.manager.setBinding(.combo(hyper.control), for: .togglePalette)
        try #require(hyper.center.entries[HyperCommand.equivalentID]).press(ControlSide.right.flags)
        hyper.manager.setSecureInputEquivalents(includesShift: nil)
        #expect(hyper.center.entries[HyperCommand.equivalentID] == nil)
        #expect(
            hyper.center.entries[HotKeyAction.togglePalette.defaultsKey]?.shortcut == hyper.control)
    }

    @Test(arguments: includesShift)
    func unbindingRemovesTheEquivalentAndKeepsTheOrdinaryRegistration(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        hyper.manager.setBinding(.combo(hyper.control), for: .togglePalette)
        hyper.manager.setBinding(nil, for: HyperCommand.action)
        #expect(hyper.center.entries[HyperCommand.equivalentID] == nil)
        #expect(
            hyper.center.entries[HotKeyAction.togglePalette.defaultsKey]?.shortcut == hyper.control)
    }

    @Test(arguments: includesShift)
    func deletingTheOrdinaryBindingKeepsTheHyperEquivalent(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.enterSecureInput()
        hyper.manager.setBinding(.combo(hyper.control), for: .togglePalette)
        hyper.manager.setBinding(nil, for: .togglePalette)
        #expect(hyper.center.entries[HyperCommand.equivalentID]?.shortcut == hyper.control)
        #expect(hyper.center.entries[HotKeyAction.togglePalette.defaultsKey] == nil)
    }

    @Test(arguments: includesShift)
    func sharedControlCanRouteHyperToThePalette(_ includesShift: Bool) throws {
        let hyper = try HyperCommand(includesShift: includesShift)
        hyper.manager.setBinding(.combo(hyper.control), for: HyperCommand.action)
        hyper.manager.setBinding(.combo(hyper.hyper), for: .togglePalette)
        hyper.enterSecureInput()
        let id = "secureInputEquivalent." + HotKeyAction.togglePalette.defaultsKey
        let shared = try #require(hyper.center.entries[id])

        shared.tap(ControlSide.left.flags)
        #expect(hyper.presses == 1)
        #expect(hyper.paletteToggles == 0)

        shared.tap(ControlSide.right.flags)
        #expect(hyper.presses == 1)
        #expect(hyper.paletteToggles == 1)
    }

    // MARK: Allowance

    nonisolated static let actions: [HotKeyAction] = [
        .command(.clipboardHistory), .command(.pasteSequentially), .command(.searchFiles),
        .command(.settings), .app(bundleID: "com.example.sample"),
        .settingsPane(bundleID: "com.example.pane")
    ]
    nonisolated static let sampleApp = HotKeyAction.app(bundleID: "com.example.sample")

    @Test func applyingAllowanceUnregistersRefusedActionsAndRestoresThemTogether() throws {
        let scratch = try ScratchDefaults("hotkey-allowance")
        let (manager, center) = Self.manager(on: scratch.defaults)
        let actions = Self.actions
        var refused: Set<HotKeyAction> = []
        manager.allowsAction = { !refused.contains($0) }
        manager.activate()
        for (offset, action) in actions.enumerated() {
            let shortcut = KeyShortcut(carbonKeyCode: kVK_F1 + offset, carbonModifiers: cmdKey)
            manager.setBinding(.combo(shortcut), for: action)
        }
        let registeredIDs = Set(actions.map(\.defaultsKey))
        #expect(Set(center.entries.keys) == registeredIDs)
        refused = Set(actions)
        manager.applyAllowance()
        #expect(center.entries.isEmpty)

        let late = HotKeyAction.app(bundleID: "com.example.late")
        refused.insert(late)
        manager.setBinding(
            .combo(KeyShortcut(carbonKeyCode: kVK_ANSI_Q, carbonModifiers: cmdKey)), for: late)
        #expect(center.entries.isEmpty)
        refused = []
        manager.applyAllowance()
        #expect(Set(center.entries.keys) == registeredIDs.union([late.defaultsKey]))
    }

    @Test func aRefusedActionGetsNoSecureInputEquivalentUntilAllowed() throws {
        let scratch = try ScratchDefaults("hotkey-allowance")
        let (manager, center) = Self.manager(on: scratch.defaults)
        let command = HotKeyAction.command(.searchFiles)
        var refused: Set<HotKeyAction> = []
        manager.allowsAction = { !refused.contains($0) }
        manager.activate()
        manager.setBinding(.combo(Self.hyper(kVK_ANSI_H, includesShift: false)), for: command)
        refused = [command]
        manager.applyAllowance()
        manager.setSecureInputEquivalents(includesShift: false)
        let equivalentID = "secureInputEquivalent." + command.defaultsKey
        #expect(center.entries[equivalentID] == nil)
        refused = []
        manager.applyAllowance()
        #expect(center.entries[equivalentID] != nil)
    }

    @Test func aLoadedManagerRegistersNothing() throws {
        let scratch = try ScratchDefaults("hotkey-allowance")
        Self.storeBindings(for: Self.actions, in: scratch.defaults)
        let (manager, center) = Self.manager(on: scratch.defaults)
        manager.load()
        #expect(center.entries.isEmpty)
    }

    @Test func anAppWaitsAtLaunchUntilItIsAllowed() throws {
        let scratch = try ScratchDefaults("hotkey-allowance")
        let app = Self.sampleApp
        Self.storeBindings(for: [app], in: scratch.defaults)
        let (manager, center) = Self.manager(on: scratch.defaults)
        var allowed = false
        manager.allowsAction = { $0 != app || allowed }
        manager.load()
        manager.activate()
        #expect(center.entries[app.defaultsKey] == nil)
        allowed = true
        manager.applyAllowance()
        #expect(center.entries[app.defaultsKey] != nil)
    }

    // MARK: Settings edits in another process

    nonisolated static let combo = KeyShortcut(carbonKeyCode: kVK_ANSI_K, carbonModifiers: cmdKey | optionKey)

    @Test func anEditingRoleNeverRegisters() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let (editor, center) = Self.manager(on: scratch.defaults)
        editor.setBinding(.combo(Self.combo), for: Self.sampleApp)
        #expect(center.entries.isEmpty)
    }

    @Test func theMainAppAdoptsABindingStoredElsewhereOnlyOnReload() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let action = Self.sampleApp
        let (editor, _) = Self.manager(on: scratch.defaults)
        editor.setBinding(.combo(Self.combo), for: action)
        let (mainApp, center) = Self.manager(on: scratch.defaults)
        mainApp.activate()
        #expect(center.entries[action.defaultsKey] == nil)
        mainApp.reloadBindings()
        #expect(center.entries[action.defaultsKey] != nil)
    }

    @Test func anEqualReloadChangesNothing() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let (editor, _) = Self.manager(on: scratch.defaults)
        editor.setBinding(.combo(Self.combo), for: Self.sampleApp)
        let (mainApp, _) = Self.manager(on: scratch.defaults)
        mainApp.activate()
        mainApp.reloadBindings()
        let revision = mainApp.revision
        mainApp.reloadBindings()
        #expect(mainApp.revision == revision)
    }

    @Test func aBindingRemovedElsewhereUnregistersOnReload() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let action = Self.sampleApp
        let (editor, _) = Self.manager(on: scratch.defaults)
        editor.setBinding(.combo(Self.combo), for: action)
        let (mainApp, center) = Self.manager(on: scratch.defaults)
        mainApp.activate()
        mainApp.reloadBindings()
        editor.setBinding(nil, for: action)
        mainApp.reloadBindings()
        #expect(center.entries[action.defaultsKey] == nil)
    }

    @Test func anEditingRoleSendsItsEditWithoutWritingTheSharedBinding() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let action = Self.sampleApp
        let (editor, _) = Self.manager(on: scratch.defaults)
        var requested: (action: HotKeyAction, binding: HotKeyBinding?)?
        editor.onBindingEdit = { requested = ($0, $1) }
        editor.setBinding(.combo(Self.combo), for: action)
        let edit = try #require(requested)
        #expect(edit.action == action)
        #expect(edit.binding == .combo(Self.combo))
        #expect(scratch.defaults.object(forKey: action.defaultsKey) == nil)
    }

    @Test func theModifierWatchdogKeepsAWorkingListenerAndRetriesAfterAnInterruption() throws {
        var context = CFMachPortContext()
        let port = try #require(CFMachPortCreate(nil, { _, _, _, _ in }, &context, nil))
        var installations = 0
        var enabled = false
        var transitions: [Bool] = []
        let monitor = ModifierTapMonitor(
            installer: .init(
                create: { _, _, _ in
                    installations += 1
                    return installations == 1 ? port : nil
                },
                enable: { _, value in
                    transitions.append(value)
                    enabled = value
                },
                isEnabled: { _ in enabled }))
        monitor.update(bound: [.doubleTap(.shift)])
        monitor.healthCheck()
        monitor.healthCheck()
        #expect(installations == 1)
        #expect(transitions == [true])
        #expect(!monitor.needsAccessibility)
        enabled = false
        monitor.healthCheck()
        #expect(transitions == [true, true])
        monitor.update(bound: [])
        #expect(transitions == [true, true, false])
    }

    @Test func aModifierTapCountsOnlyOutsideSecureInput() {
        var secure = false
        var triggers = 0
        let monitor = ModifierTapMonitor(
            installer: .init(create: { _, _, _ in nil }, enable: { _, _ in }),
            isSecureInputActive: { secure })
        monitor.onTrigger = { _ in triggers += 1 }
        monitor.update(bound: [.doubleTap(.shift)])
        func tapShift() {
            // The generic Shift flag beside Left Shift's own bit, as Quartz reports the key.
            let flags = CGEventFlags.maskShift.rawValue | 0x2
            monitor.process(isFlagsChanged: true, flagsRaw: flags, keyCode: kVK_Shift)
            monitor.process(isFlagsChanged: true, flagsRaw: 0, keyCode: kVK_Shift)
        }
        secure = true
        tapShift()
        tapShift()
        #expect(triggers == 0)
        secure = false
        tapShift()
        #expect(triggers == 0)
        tapShift()
        #expect(triggers == 1)
        monitor.update(bound: [])
    }

    @Test func anAbsentAppKeepsItsBindingForAWeek() throws {
        let scratch = try ScratchDefaults("hotkey-missing-app")
        let (manager, _) = Self.manager(on: scratch.defaults)
        let action = HotKeyAction.app(bundleID: "com.example.external")
        manager.setBinding(.combo(Self.combo), for: action)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let day: TimeInterval = 24 * 60 * 60
        manager.removeAppBindings(now: start) { _ in true }
        manager.removeAppBindings(now: start + 6 * day) { _ in true }
        #expect(manager.binding(for: action) != nil)
        // Seen again, so the week starts over.
        manager.removeAppBindings(now: start + 6.5 * day) { _ in false }
        manager.removeAppBindings(now: start + 8 * day) { _ in true }
        #expect(manager.binding(for: action) != nil)
        manager.removeAppBindings(now: start + 16 * day) { _ in true }
        #expect(manager.binding(for: action) == nil)
        #expect(manager.boundBundleIDs.isEmpty)
    }

    @Test func removingOneBindingThroughItsOwnerKeepsTheOtherItemsIndex() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let action = Self.sampleApp
        let anotherID = "com.example.another"
        var context = CFMachPortContext()
        let privatePort = CFMachPortCreate(nil, { _, _, _, _ in }, &context, nil)
        let port = try #require(privatePort)
        let modifierTapMonitor = ModifierTapMonitor(
            installer: .init(
                create: { _, _, _ in port }, enable: { _, _ in }))
        let mainApp = HotKeyManager(
            defaults: scratch.defaults, center: FakeHotKeyCenter(), modifierTapMonitor: modifierTapMonitor)
        mainApp.activate()
        let (editor, _) = Self.manager(on: scratch.defaults)
        editor.onBindingEdit = { mainApp.setBinding($1, for: $0) }
        editor.setBinding(.combo(Self.combo), for: action)
        mainApp.setBinding(.doubleTap(.shift), for: .app(bundleID: anotherID))
        editor.reloadBindings()
        editor.setBinding(nil, for: action)
        #expect(mainApp.binding(for: action) == nil)
        #expect(mainApp.boundBundleIDs == [anotherID])
    }

    @Test func recordingInSettingsPausesTheMainAppUntilItEnds() throws {
        let scratch = try ScratchDefaults("hotkey-cross-process")
        let (mainApp, center) = Self.manager(on: scratch.defaults)
        mainApp.activate()
        mainApp.isRecordingInSettings = true
        #expect(center.isPaused)
        mainApp.isRecordingInSettings = false
        #expect(!center.isPaused)
    }

    // MARK: Onboarding's conflicts

    nonisolated static let space = KeyShortcut(carbonKeyCode: kVK_Space, carbonModifiers: cmdKey)
    nonisolated static let sampleCommand = HotKeyAction.command(.clipboardHistory)

    @Test func aCombinationReservedOutsideTinycastConflictsOnlyWhenExternalOwnersCount() throws {
        let scratch = try ScratchDefaults("hotkey-conflicts")
        let (manager, center) = Self.manager(on: scratch.defaults)
        center.reserved = [Self.space]
        let binding = HotKeyBinding.combo(Self.space)
        #expect(manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true) != nil)
        #expect(manager.conflictOwner(of: binding, excluding: .togglePalette) == nil)
    }

    @Test func aKnownTinycastOwnerTakesPrecedenceOverAReservation() throws {
        let scratch = try ScratchDefaults("hotkey-conflicts")
        let (manager, center) = Self.manager(on: scratch.defaults)
        center.reserved = [Self.space]
        let binding = HotKeyBinding.combo(Self.space)
        manager.setBinding(binding, for: Self.sampleCommand)
        let owner = manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true)
        #expect(owner == manager.displayName(of: Self.sampleCommand))
    }

    @Test func aClearedCombinationIsFreeAgain() throws {
        let scratch = try ScratchDefaults("hotkey-conflicts")
        let (manager, center) = Self.manager(on: scratch.defaults)
        center.reserved = [Self.space]
        let binding = HotKeyBinding.combo(Self.space)
        manager.setBinding(binding, for: Self.sampleCommand)
        manager.setBinding(nil, for: Self.sampleCommand)
        center.reserved = []
        #expect(manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true) == nil)
    }

    @Test func onboardingsListenerReportsItsActionUntilCleared() throws {
        let scratch = try ScratchDefaults("hotkey-conflicts")
        let (manager, _) = Self.manager(on: scratch.defaults)
        manager.startListening(for: .togglePalette)
        #expect(manager.recordingAction == .togglePalette)
        manager.recordingAction = nil
        #expect(manager.recordingAction == nil)
    }

    // MARK: Building blocks

    static func manager(on defaults: UserDefaults) -> (HotKeyManager, FakeHotKeyCenter) {
        let center = FakeHotKeyCenter()
        return (HotKeyManager(defaults: defaults, center: center), center)
    }

    static func hyper(_ keyCode: Int, includesShift: Bool) -> KeyShortcut {
        let chord = KeyShortcut.hyperChord(includesShift: includesShift)
        return KeyShortcut(carbonKeyCode: keyCode, carbonModifiers: KeyShortcut.carbonModifiers(from: chord))
    }

    static func storeBindings(for actions: [HotKeyAction], in defaults: UserDefaults) {
        let (editor, _) = manager(on: defaults)
        for (offset, action) in actions.enumerated() {
            editor.setBinding(
                .combo(KeyShortcut(carbonKeyCode: kVK_F1 + offset, carbonModifiers: cmdKey)), for: action)
        }
    }
}

/// The side bits Quartz sets beside `maskControl`: `NX_DEVICELCTLKEYMASK` and `NX_DEVICERCTLKEYMASK`.
private enum ControlSide: UInt64 {
    case unknown = 0
    case left = 0x1
    case right = 0x2000
    case both = 0x2001

    var flags: UInt64 { CGEventFlags.maskControl.rawValue | rawValue }
}

/// A Hyper-bound command whose runs are counted, standing in for any action a chord can reach.
@MainActor
final class HyperCommand {
    static let action = HotKeyAction.command(.clipboardHistory)
    static let equivalentID = "secureInputEquivalent." + action.defaultsKey

    let includesShift: Bool
    let hyper: KeyShortcut
    let control = KeyShortcut(carbonKeyCode: kVK_ANSI_G, carbonModifiers: controlKey)
    let center: FakeHotKeyCenter
    let manager: HotKeyManager
    private(set) var presses = 0
    private(set) var paletteToggles = 0
    private let scratch: ScratchDefaults

    init(includesShift: Bool) throws {
        self.includesShift = includesShift
        hyper = HotKeyDispatchTests.hyper(kVK_ANSI_G, includesShift: includesShift)
        scratch = try ScratchDefaults("hotkey-dispatch")
        (manager, center) = HotKeyDispatchTests.manager(on: scratch.defaults)
        manager.activate()
        manager.onRunCommand = { [weak self] id in
            if HotKeyAction.command(id) == Self.action { self?.presses += 1 }
        }
        manager.onTogglePalette = { [weak self] in self?.paletteToggles += 1 }
        manager.setBinding(.combo(hyper), for: Self.action)
    }

    func enterSecureInput() {
        manager.setSecureInputEquivalents(includesShift: includesShift)
    }
}

@MainActor
final class FakeHotKeyCenter: HotKeyRegistering {
    struct Entry {
        let shortcut: KeyShortcut
        let onKeyDown: (UInt64) -> Void
        let onKeyUp: (() -> Void)?

        func press(_ flags: UInt64 = 0) { onKeyDown(flags) }

        func tap(_ flags: UInt64 = 0) {
            onKeyDown(flags)
            onKeyUp?()
        }
    }

    var isPaused = false
    var reserved: Set<KeyShortcut> = []
    private(set) var entries: [String: Entry] = [:]

    func register(
        id: String, shortcut: KeyShortcut, onKeyDown: @escaping (UInt64) -> Void, onKeyUp: (() -> Void)?
    ) {
        entries[id] = Entry(shortcut: shortcut, onKeyDown: onKeyDown, onKeyUp: onKeyUp)
    }

    func unregister(id: String) {
        entries[id] = nil
    }

    func isReservedOutsideApp(_ shortcut: KeyShortcut) -> Bool {
        reserved.contains(shortcut)
    }
}
