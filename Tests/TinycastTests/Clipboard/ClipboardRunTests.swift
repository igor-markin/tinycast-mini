import AppKit
import Testing

@testable import Tinycast

@MainActor
final class ClipboardRunTests {
    private let first = ClipboardItem(text: "first", sourceBundleID: nil)
    private let second = ClipboardItem(text: "second", sourceBundleID: nil)
    private let image = ClipboardItem(imagePath: "/scratch/shot.png", sourceBundleID: nil)
    private let file = ClipboardItem(filePath: "/scratch/report.pdf", sourceBundleID: nil)
    private let otherFile = ClipboardItem(filePath: "/scratch/notes.txt", sourceBundleID: nil)

    private let scratch: ScratchDirectory
    private let store: ClipboardStore
    private let board = NSPasteboard.withUniqueName()

    init() throws {
        scratch = try ScratchDirectory("clipboard-run")
        store = ClipboardStore(directory: scratch.url)
    }

    isolated deinit {
        store.close()
        board.releaseGlobally()
    }

    // MARK: Grouping

    @Test func neighbouringTextsShareOnePasteInListedOrder() {
        #expect(ClipboardRun.runs(of: [first, second]) == [.text("first\nsecond")])
    }

    @Test func neighbouringFilesShareOnePaste() {
        #expect(ClipboardRun.runs(of: [file, otherFile]) == [.files([file, otherFile])])
    }

    @Test func imagesNeverShareAPaste() {
        #expect(ClipboardRun.runs(of: [image, image]) == [.image(image), .image(image)])
    }

    @Test func aMixedSelectionKeepsItsOrder() {
        #expect(
            ClipboardRun.runs(of: [first, image, second, file])
                == [.text("first"), .image(image), .text("second"), .files([file])])
    }

    @Test func plainTextTurnsFilesIntoPathsAndKeepsImages() {
        #expect(
            ClipboardRun.runs(of: [first, file, image], asPlainText: true)
                == [.text("first\n/scratch/report.pdf"), .image(image)])
    }

    // MARK: Writing

    @Test func severalFilesGoOnTheBoardTogetherAndMarked() throws {
        let urls = ["a.txt", "b.txt"].map { scratch.url.appending(path: $0) }
        for url in urls { try Data("x".utf8).write(to: url) }
        let items = urls.map { ClipboardItem(filePath: $0.path, sourceBundleID: nil) }

        #expect(Paster.write(ClipboardRun.runs(of: items), store: store, to: board))

        #expect(PasteboardFiles.urls(on: board).map(\.path) == urls.map(\.path))
        #expect(board.types?.contains(ClipboardManager.internalType) == true)
    }

    @Test func aBatchWithNothingLeftLeavesTheBoardAlone() {
        board.declareTypes([.string], owner: nil)
        board.setString("untouched", forType: .string)
        let gone = ClipboardItem(filePath: "/nowhere/\(UUID().uuidString).txt", sourceBundleID: nil)

        #expect(!Paster.write(ClipboardRun.runs(of: [gone]), store: store, to: board))
        #expect(board.string(forType: .string) == "untouched")
    }

    // MARK: Pasting

    @Test func runsArePastedInOrderIntoTheTargetApp() async throws {
        let target = NSRunningApplication.current
        var pasted: [String?] = []
        try await Paster.paste(
            [.text("first"), .text("second")], store: store, into: target, delivery: .inPlace,
            on: board,
            post: { [board] pid in
                #expect(pid == target.processIdentifier)
                pasted.append(board.string(forType: .string))
                return true
            })
        #expect(pasted == ["first", "second"])
    }

    @Test(arguments: [true, false])
    func aNewCopyOrABlockedPasteEndsTheRest(_ copiesMeanwhile: Bool) async throws {
        var posts = 0
        let delivered = try await Paster.paste(
            [.text("first"), .text("second")], store: store, into: .current, delivery: .inPlace,
            on: board,
            post: { [board] _ in
                posts += 1
                if copiesMeanwhile { Paster.copyPlainText("new copy", to: board) }
                return copiesMeanwhile
            })
        #expect(posts == 1)
        #expect(delivered == copiesMeanwhile, "only a refused paste is a failure to report")
        #expect(board.string(forType: .string) == (copiesMeanwhile ? "new copy" : "first"))
    }

    // MARK: Chords

    @Test func aSelectionHoldingAnyTextOffersPlainText() {
        let action = ClipboardDefaultAction.paste
        #expect(action.action(for: .controlCommand, on: [image, first]) == .pastePlainText)
        #expect(action.action(for: .controlCommand, on: [image, image]) == nil)
    }

    // MARK: Promotion

    @Test func aPastedSelectionLeadsTheHistoryInItsListedOrder() {
        for text in ["oldest", "older", "middle", "newest"] { store.addText(text, sourceBundleID: nil) }
        let selected = store.items.filter { ["oldest", "middle"].contains($0.text) }
        store.promote(selected)
        #expect(store.items.map(\.text) == ["middle", "oldest", "newest", "older"])
    }

    // MARK: Landing

    @Test func aBlankQueryLandsOnTheNewestCopyPastThePins() throws {
        store.addText("pin", sourceBundleID: nil)
        store.togglePinned(try #require(store.items.first))
        store.addText("older", sourceBundleID: nil)
        store.addText("newest", sourceBundleID: nil)

        let index = store.landingIndex(in: "", filter: .all)
        #expect(store.search("", filter: .all)[index].text == "newest")
    }

    @Test func aHistoryOfPinsLandsOnTheFirst() throws {
        store.addText("pin", sourceBundleID: nil)
        store.togglePinned(try #require(store.items.first))
        #expect(store.landingIndex(in: "", filter: .all) == 0)
    }

    @Test func aTypedQueryLandsOnItsFirstMatch() throws {
        store.addText("draft pin", sourceBundleID: nil)
        store.togglePinned(try #require(store.items.first))
        store.addText("draft newest", sourceBundleID: nil)
        #expect(store.landingIndex(in: "draft", filter: .all) == 0)
    }
}
