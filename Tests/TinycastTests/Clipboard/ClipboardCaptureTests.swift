import AppKit
import Testing

@testable import Tinycast

@MainActor
final class ClipboardCaptureTests {
    private static let sourceApp = "com.example.editor"

    private let scratch: ScratchDirectory
    private let preferences: ScratchDefaults
    private let settings: AppSettings
    private let store: ClipboardStore
    private let board = NSPasteboard.withUniqueName()
    private let manager: ClipboardManager

    init() throws {
        scratch = try ScratchDirectory("clipboard-capture")
        preferences = try ScratchDefaults("clipboard-capture")
        settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
        store = ClipboardStore(directory: scratch.url)
        manager = ClipboardManager(
            store: store, settings: settings, pasteboard: board, sourceBundleID: { Self.sourceApp })
        manager.start()
    }

    isolated deinit {
        manager.stop()
        store.close()
        board.releaseGlobally()
    }

    // MARK: What is recorded

    @Test func aCopyIsRecordedOnceWithTheAppItCameFrom() {
        copy("hello")
        capture()
        #expect(texts == ["hello"])
        #expect(store.items.first?.sourceBundleID == Self.sourceApp)
    }

    @Test func aCopiedImageIsRecordedAsAnImage() async throws {
        let image = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try #require(image.representation(using: .png, properties: [:]))
        let kinds = Observations { [store] in store.items.map(\.kind) }
        board.declareTypes([.png], owner: nil)
        board.setData(png, forType: .png)
        manager.prepareForTinycastPasteboardMutation()
        for await kinds in kinds where !kinds.isEmpty {
            #expect(kinds == [.image])
            break
        }
    }

    // MARK: What never is

    @Test(arguments: [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.apple.is-sensitive"
    ])
    func aCopyMarkedSecretIsNeverRecorded(_ marker: String) {
        copy("hunter2", marked: .init(marker))
        capture()
        #expect(texts.isEmpty)
    }

    @Test func aSecretCopyDoesNotBlockTheNextOrdinaryOne() {
        copy("hunter2", marked: .init("org.nspasteboard.ConcealedType"))
        capture()
        copy("ordinary")
        capture()
        #expect(texts == ["ordinary"])
    }

    @Test func aDisabledAppIsNeverRecordedUntilItIsAllowedAgain() {
        settings.clipboardDisabledApps = [Self.sourceApp]
        copy("from a disabled app")
        capture()
        #expect(texts.isEmpty)

        settings.clipboardDisabledApps = []
        capture()
        #expect(texts.isEmpty)
        copy("after it was allowed")
        capture()
        #expect(texts == ["after it was allowed"])
    }

    @Test(arguments: ["com.apple.keychainaccess", "com.apple.Passwords"])
    func applesPasswordAppsAreDisabledOutOfTheBox(_ bundleID: String) {
        let manager = ClipboardManager(
            store: store, settings: settings, pasteboard: board, sourceBundleID: { bundleID })
        self.manager.stop()
        manager.start()
        defer { manager.stop() }
        copy("a password")
        manager.prepareForTinycastPasteboardMutation()
        #expect(texts.isEmpty)
    }

    /// ⌘C in a password manager and a quick ⌘Tab: the poll runs with the next app in front.
    @Test func aCopyIsReadAsItsOwnAppLeavesTheFront() {
        settings.clipboardDisabledApps = ["com.example.vault"]
        copy("hunter2")
        manager.captureLeftBehind(by: "com.example.vault")
        capture()
        #expect(texts.isEmpty)

        copy("ordinary")
        manager.captureLeftBehind(by: "com.example.notes")
        capture()
        #expect(texts == ["ordinary"])
        #expect(store.items.first?.sourceBundleID == "com.example.notes")
    }

    @Test func tinycastsOwnWriteIsNotRecorded() {
        copy("pasted from history", marked: ClipboardManager.internalType)
        capture()
        #expect(texts.isEmpty)
    }

    @Test(arguments: [" \n\t ", String(repeating: "a", count: ClipboardStore.maxTextLength + 1)])
    func blankAndOversizedTextIsSkipped(_ text: String) {
        copy(text)
        capture()
        #expect(texts.isEmpty)
    }

    @Test func nothingIsRecordedWhileCaptureIsStoppedOrFromBeforeItStarted() {
        manager.stop()
        copy("while stopped")
        capture()
        #expect(texts.isEmpty)

        manager.start()
        capture()
        #expect(texts.isEmpty)
        copy("after restarting")
        capture()
        #expect(texts == ["after restarting"])
    }

    private var texts: [String] { store.items.compactMap(\.text) }

    private func copy(_ text: String, marked marker: NSPasteboard.PasteboardType? = nil) {
        board.declareTypes([.string] + (marker.map { [$0] } ?? []), owner: nil)
        board.setString(text, forType: .string)
        if let marker { board.setData(Data(), forType: marker) }
    }

    /// Two polls, since a copy already seen must not be recorded again.
    private func capture() {
        manager.prepareForTinycastPasteboardMutation()
        manager.prepareForTinycastPasteboardMutation()
    }
}
