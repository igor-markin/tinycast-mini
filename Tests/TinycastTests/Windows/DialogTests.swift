import AppKit
import Carbon.HIToolbox
import Testing

@testable import Tinycast

@MainActor
final class DialogTests {
    private let preferences: ScratchDefaults
    private let settings: AppSettings
    private let shown = AsyncStream<Void>.makeStream()
    private var panel: DialogPanel?
    private var presentation: [Bool] = []
    private lazy var controller = DialogController(
        settings: settings,
        onPresentationChanged: { [weak self] in self?.presentation.append($0) },
        orderFront: { [weak self] in
            self?.panel = $0
            self?.shown.continuation.yield()
        })

    init() throws {
        preferences = try ScratchDefaults("dialogs")
        settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
    }

    // MARK: Answers

    @Test(arguments: [(kVK_Return, true), (kVK_ANSI_KeypadEnter, true), (kVK_Escape, false)])
    func returnConfirmsAndEscapeCancels(_ key: Int, _ confirmed: Bool) async throws {
        async let answer = confirm()
        let panel = try await nextPanel()
        #expect(presentation == [true])
        panel.sendEvent(try Self.keyDown(key))
        #expect(await answer == confirmed)
        #expect(presentation == [true, false])
    }

    /// The ↵ that opened a Delete All dialog repeats while it is held.
    @Test func aHeldReturnConfirmsNothing() async throws {
        let answer = Task { await confirm() }
        let panel = try await nextPanel()
        panel.sendEvent(try Self.keyDown(kVK_Return, isRepeat: true))
        panel.sendEvent(try Self.keyDown(kVK_Escape))
        #expect(await answer.value == false)
    }

    @Test func clickingAwayCancels() async throws {
        async let answer = confirm()
        let panel = try await nextPanel()
        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: panel))
        #expect(await answer == false)
    }

    @Test func aSecondQuestionIsRefusedWhileOneIsOpen() async throws {
        async let first = confirm()
        let panel = try await nextPanel()
        #expect(await confirm() == false)
        #expect(presentation == [true])
        panel.sendEvent(try Self.keyDown(kVK_Return))
        #expect(await first)
    }

    @Test(arguments: [("Try Again", true), (nil, false)] as [(String?, Bool)])
    func returnOnAFailureTakesTheRecoveryOnlyWhenThereIsOne(_ recovery: String?, _ taken: Bool) async throws {
        async let answer = controller.reportFailure(
            title: "Failed", message: "It failed.", symbol: "xmark", recovery: recovery)
        try await nextPanel().sendEvent(try Self.keyDown(kVK_Return))
        #expect(await answer == taken)
    }

    // MARK: Editing an entry

    @Test func commandReturnSavesTheEditAndPlainReturnDoesNot() async throws {
        async let edited = controller.editClipboardText("draft")
        let panel = try await nextPanel()
        #expect(panel.acceptsLineBreaks)
        panel.sendEvent(try Self.keyDown(kVK_Return))
        #expect(presentation == [true])
        panel.sendEvent(try Self.keyDown(kVK_Return, modifiers: .command))
        #expect(await edited != nil)
    }

    @Test func escapeDiscardsTheEdit() async throws {
        async let edited = controller.editClipboardText("draft")
        try await nextPanel().sendEvent(try Self.keyDown(kVK_Escape))
        #expect(await edited == nil)
    }

    private func confirm() async -> Bool {
        await controller.confirm(
            title: "Delete?", message: nil, symbol: nil, tone: .danger, confirmTitle: "Delete",
            confirmRole: .destructive)
    }

    private func nextPanel() async throws -> DialogPanel {
        for await _ in shown.stream { break }
        return try #require(panel)
    }

    private static func keyDown(_ code: Int, modifiers: NSEvent.ModifierFlags = [], isRepeat: Bool = false)
        throws -> NSEvent
    {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: isRepeat,
                keyCode: UInt16(code)))
    }
}
