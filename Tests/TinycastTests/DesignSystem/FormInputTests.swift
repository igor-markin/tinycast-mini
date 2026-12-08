import AppKit
import SwiftUI
import Testing

@testable import Tinycast

@MainActor
struct FormInputTests {
    // MARK: Text area

    @Test func textAreaIsANativeTextKit2View() throws {
        let area = try TextArea()
        #expect(area.input.clipsToBounds)
        #expect(area.input.isVerticallyResizable)
        #expect(area.input.textContainerInset.height == InterfaceMetrics.standard.spacing.md)
        #expect(area.input.textLayoutManager != nil)
        #expect(area.input.enclosingScrollView == nil)
        #expect(area.input.accessibilityLabel() == "Template")
    }

    @Test func loadingADraftCreatesNoUndoStep() throws {
        let area = try TextArea()
        #expect(area.input.undoManager?.canUndo == false)
    }

    @Test func longContentGrowsTheSameNativeView() throws {
        let area = try TextArea()
        area.draft.text = TextArea.longText
        area.render()
        #expect(area.find() === area.input)
        #expect(area.hosting.fittingSize.height > TextArea.minimumHeight)
    }

    @Test func programmaticInsertionIsUndoableWithCommandZ() throws {
        let area = try TextArea()
        area.type("Undo check")
        area.draft.text = TextArea.longText
        area.render()
        #expect(area.input.undoManager?.canUndo == true)
        #expect(area.input.performKeyEquivalent(with: try area.command("z")))
    }

    @Test func commandShiftZRedoesIntoTheBinding() throws {
        let area = try TextArea()
        area.type("Undo check")
        let typed = area.input.string
        area.draft.text = TextArea.longText
        area.render()
        _ = area.input.performKeyEquivalent(with: try area.command("z"))
        area.render()
        #expect(area.input.performKeyEquivalent(with: try area.command("Z", shift: true)))
        area.render()
        #expect(area.draft.text == area.input.string)
        #expect(area.draft.text != typed)
    }

    @Test func programmaticSelectionRestoresTheUnicodeCaret() throws {
        let area = try TextArea()
        let value = "Avant 👋{date} après"
        let caret = value.index(value.startIndex, offsetBy: 13)
        area.draft.text = value
        area.draft.selection = TextSelection(range: caret..<caret)
        area.render()
        #expect(area.input.selectedRange() == NSRange(caret..<caret, in: value))
    }

    @Test func shorterContentShrinksTheTextAreaToItsMinimum() throws {
        let area = try TextArea()
        area.draft.text = TextArea.longText
        area.render()
        area.draft.text = "Avant 👋{date} après"
        area.render()
        #expect(area.hosting.fittingSize.height <= TextArea.minimumHeight)
    }

    @Test func nativeRedoStaysSynchronizedWithTheBinding() throws {
        let area = try TextArea()
        area.type("Undo check")
        area.draft.text = "Avant 👋{date} après"
        area.render()
        area.input.undoManager?.undo()
        area.render()
        area.input.undoManager?.redo()
        area.render()
        #expect(area.draft.text == area.input.string)
    }

    /// A scroll view lays out once, so a text view that shrank would stay at the bottom.
    @Test func shortTextInAScrollViewKeepsTheMinimumHeight() throws {
        let draft = Draft()
        draft.text = "One line"
        let mounted = Mounted(
            ScrollView { TextAreaFixture(draft: draft) }.frame(height: TextArea.minimumHeight),
            height: TextArea.minimumHeight)
        let input = try #require(mounted.find(FormTextArea.InputView.self))
        mounted.window.makeFirstResponder(input)
        input.sizeToFit()
        #expect(input.frame.height >= TextArea.minimumHeight)
    }

    @Test func codeTextAreaUsesTheMonospacedBodyFont() throws {
        let area = try TextArea(isCode: true)
        let size = InterfaceMetrics.standard.typography.textNSFont(.body).pointSize
        #expect(area.input.font == NSFont.monospacedSystemFont(ofSize: size, weight: .regular))
    }

    @Test func codeTextAreaNeverRewritesShellSyntax() throws {
        let area = try TextArea(isCode: true)
        #expect(!area.input.isAutomaticQuoteSubstitutionEnabled)
        #expect(!area.input.isAutomaticDashSubstitutionEnabled)
        #expect(!area.input.isAutomaticTextReplacementEnabled)
        #expect(!area.input.isAutomaticSpellingCorrectionEnabled)
    }
}

// MARK: - Fixtures

@MainActor
private final class Mounted {
    let hosting: NSView
    let window: NSWindow

    init(_ view: some View, height: CGFloat) {
        hosting = NSHostingView(rootView: view)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: height),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        render()
    }

    isolated deinit {
        window.close()
    }

    /// Lays the host out, which is where SwiftUI applies a changed binding to its AppKit view.
    func render() {
        hosting.layoutSubtreeIfNeeded()
    }

    func find<T: NSView>(_ type: T.Type, in view: NSView? = nil) -> T? {
        let view = view ?? hosting
        if let match = view as? T { return match }
        return view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }
}

@MainActor
private final class TextArea {
    static let minimumHeight: CGFloat = 120
    static let longText = String(repeating: "A long line to wrap in the editor.\n", count: 40)

    let draft = Draft()
    let input: FormTextArea.InputView
    private let mounted: Mounted

    var window: NSWindow { mounted.window }
    var hosting: NSView { mounted.hosting }

    init(isCode: Bool = false) throws {
        mounted = Mounted(TextAreaFixture(draft: draft, isCode: isCode), height: Self.minimumHeight)
        input = try #require(mounted.find(FormTextArea.InputView.self))
    }

    func render() { mounted.render() }
    func find() -> FormTextArea.InputView? { mounted.find(FormTextArea.InputView.self) }

    func type(_ text: String) {
        window.makeFirstResponder(input)
        input.insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }

    func command(_ key: String, shift: Bool = false) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : .command,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: 6))
    }
}

@Observable
private final class Draft {
    var text = ""
    var selection: TextSelection?
}

private struct TextAreaFixture: View {
    @Bindable var draft: Draft
    var isCode = false

    var body: some View {
        FormTextArea(
            text: $draft.text, selection: $draft.selection, focused: .constant(false),
            minimumHeight: TextArea.minimumHeight, label: "Template", isCode: isCode, moveFocus: { _ in }
        ).frame(width: 300)
    }
}
