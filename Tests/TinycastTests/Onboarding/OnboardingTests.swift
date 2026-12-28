import Carbon.HIToolbox
import Foundation
import Testing

@testable import Tinycast

@MainActor
final class OnboardingTests {
    private static let commandSpace = KeyShortcut(carbonKeyCode: kVK_Space, carbonModifiers: cmdKey)
    private static let optionSpace = KeyShortcut(carbonKeyCode: kVK_Space, carbonModifiers: optionKey)

    private let scratch: ScratchDefaults
    private let hotKeys: HotKeyManager
    private let center: FakeHotKeyCenter
    private var spotlight: KeyShortcut?
    private var spotlightRefuses = false
    private var failures = 0
    private lazy var session = OnboardingShortcutSession(
        hotKeys: hotKeys,
        spotlight: .init(
            current: { [unowned self] in spotlight },
            setEnabled: { [unowned self] enabled in
                guard !spotlightRefuses else { return false }
                spotlight = enabled ? Self.commandSpace : nil
                return true
            }),
        reportFailure: { [unowned self] _ in failures += 1 })

    init() throws {
        scratch = try ScratchDefaults("onboarding")
        (hotKeys, center) = HotKeyDispatchTests.manager(on: scratch.defaults)
    }

    // MARK: First run

    @Test func theWizardIsDueUntilItsMarkerIsWritten() throws {
        let directory = try ScratchDirectory("onboarding")
        #expect(!OnboardingState.hasOnboarded(in: directory.url))
        OnboardingState.markOnboarded(in: directory.url)
        #expect(OnboardingState.hasOnboarded(in: directory.url))
    }

    @Test func thePagesKnowWhichWayTheyMove() {
        let model = OnboardingModel(shortcut: session)
        #expect(model.step == .welcome)
        model.step = .ready
        #expect(model.movesForward)
        model.step = .accessibility
        #expect(!model.movesForward)
    }

    // MARK: Shortcut

    @Test func aFreeSuggestionIsAssignedOnlyWhenTaken() {
        session.refresh()
        #expect(session.notice == .suggestion)
        #expect(!session.isReady)
        session.useSuggestion()
        #expect(session.assignedBinding == .combo(Self.commandSpace))
        #expect(session.isReady)
        #expect(session.notice == nil)
    }

    @Test func aShortcutSpotlightHoldsIsNotAssigned() {
        spotlight = Self.commandSpace
        session.useSuggestion()
        #expect(session.notice == .heldBySpotlight)
        #expect(session.assignedBinding == nil)
    }

    @Test func aShortcutAnotherAppHoldsIsTaken() {
        center.reserved = [Self.commandSpace]
        session.useSuggestion()
        #expect(session.notice == .taken)
        #expect(session.assignedBinding == nil)
    }

    @Test func replacingSpotlightTurnsItOffAndUndoingRestoresIt() {
        spotlight = Self.commandSpace
        session.refresh()
        session.replaceSpotlight()
        #expect(spotlight == nil)
        #expect(session.assignedBinding == .combo(Self.commandSpace))
        #expect(session.notice == .spotlightOff)

        session.undoSpotlightReplacement()
        #expect(spotlight == Self.commandSpace)
        #expect(session.assignedBinding == nil)
        #expect(session.notice == .heldBySpotlight)
    }

    @Test func undoingKeepsAShortcutChosenSince() {
        spotlight = Self.commandSpace
        session.refresh()
        session.replaceSpotlight()
        hotKeys.setBinding(.combo(Self.optionSpace), for: .togglePalette)
        session.undoSpotlightReplacement()
        #expect(session.assignedBinding == .combo(Self.optionSpace))
        #expect(session.isReady)
    }

    @Test func aRefusalFromMacOSIsReportedAndChangesNothing() {
        spotlight = Self.commandSpace
        spotlightRefuses = true
        session.refresh()
        session.replaceSpotlight()
        #expect(failures == 1)
        #expect(session.assignedBinding == nil)
        #expect(session.notice == .heldBySpotlight)
    }

    @Test func spotlightComesBackWhenAnotherAppHoldsTheShortcutToo() {
        spotlight = Self.commandSpace
        center.reserved = [Self.commandSpace]
        session.replaceSpotlight()
        #expect(spotlight == Self.commandSpace)
        #expect(session.notice == .taken)
        #expect(session.assignedBinding == nil)
    }

    @Test func confirmingEndsTheListenerForGood() {
        session.startListening()
        #expect(hotKeys.recordingAction == .togglePalette)
        session.confirm()
        #expect(session.isConfirmed)
        #expect(hotKeys.recordingAction == nil)
        session.startListening()
        #expect(hotKeys.recordingAction == nil)
    }
}
