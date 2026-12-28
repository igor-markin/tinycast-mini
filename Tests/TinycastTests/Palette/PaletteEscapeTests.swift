import Carbon.HIToolbox
import CoreGraphics
import Testing

@testable import Tinycast

/// One press may never skip a step the user can still see and throw work away.
struct PaletteEscapeTests {
    struct Press: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var menuOpen = false
        var menuQuery = ""
        var query = ""
        var mode: PaletteMode = .launcher
        var canGoBack = false
        var behavior: EscapeKeyBehavior = .navigateBackOrClose
        var compactRootExpanded = false
        let expected: PaletteEscapeAction

        var action: PaletteEscapeAction {
            PaletteEscapeAction.resolve(
                menuOpen: menuOpen, menuQuery: menuQuery,
                query: query, mode: mode, canGoBack: canGoBack, behavior: behavior,
                compactRootExpanded: compactRootExpanded)
        }
    }

    struct Chord: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var keyCode = kVK_Escape
        let flags: CGEventFlags
        let isChord: Bool
    }

    static let compactRoot = EscapeKeyBehavior.allCases.flatMap { behavior in
        [
            Press(
                testDescription: "\(behavior): typed text collapses back to the bar in one press",
                query: "notes", behavior: behavior, compactRootExpanded: true,
                expected: .collapsePalette),
            Press(
                testDescription: "\(behavior): an empty expanded root collapses",
                behavior: behavior, compactRootExpanded: true, expected: .collapsePalette),
            Press(
                testDescription: "\(behavior): a collapsed root closes",
                behavior: behavior, expected: .hidePalette),
            Press(
                testDescription: "\(behavior): a menu outranks the collapse",
                menuOpen: true, behavior: behavior, compactRootExpanded: true, expected: .closeMenu)
        ]
    }

    @Test(arguments: compactRoot)
    func anExpandedCompactRootCollapsesBeforeItCloses(_ press: Press) {
        #expect(press.action == press.expected)
    }

    @Test(arguments: [
        Press(
            testDescription: "an open menu clears its own query before it closes",
            menuOpen: true, menuQuery: "paste", expected: .clearMenuQuery),
        Press(
            testDescription: "an open menu closes before anything else",
            menuOpen: true, query: "notes", expected: .closeMenu),
        Press(
            testDescription: "a typed launcher query clears before the palette hides",
            query: "notes", expected: .clearQuery),
        Press(testDescription: "an empty launcher query hides the palette", expected: .hidePalette),
        Press(
            testDescription: "a typed file search query clears before the screen is left",
            query: "report", mode: .fileSearch, expected: .clearQuery)
    ])
    func eachPressUndoesTheInnermostStep(_ press: Press) {
        #expect(press.action == press.expected)
    }

    /// Provenance, not the mode, decides whether there is anywhere to go back to.
    @Test(arguments: [
        Press(
            testDescription: "a clipboard screen opened from the root search returns to it",
            mode: .clipboard, canGoBack: true, expected: .goBack),
        Press(
            testDescription: "the same screen summoned by its own hotkey is a root, so it hides",
            mode: .clipboard, expected: .hidePalette),
        Press(
            testDescription: "file search reached from the root goes back to it",
            mode: .fileSearch, canGoBack: true, expected: .goBack),
        Press(
            testDescription: "file search summoned by its own hotkey hides rather than falling back",
            mode: .fileSearch, expected: .hidePalette),
        Press(
            testDescription: "a typed query still clears before the back step it would skip",
            query: "notes", mode: .clipboard, canGoBack: true, expected: .clearQuery)
    ])
    func provenanceDecidesWhetherEscapeGoesBack(_ press: Press) {
        #expect(press.action == press.expected)
    }

    @Test(arguments: [
        Press(
            testDescription: "it hides even where a back step exists",
            mode: .clipboard, canGoBack: true, behavior: .closeAndPopToRoot, expected: .hidePalette),
        Press(
            testDescription: "clearing the query is still the first press",
            query: "notes", behavior: .closeAndPopToRoot, expected: .clearQuery),
        Press(
            testDescription: "a menu outranks the behavior setting beneath it",
            menuOpen: true, canGoBack: true, behavior: .closeAndPopToRoot, expected: .closeMenu)
    ])
    func closeAndPopToRootEndsTheSessionInOnePress(_ press: Press) {
        #expect(press.action == press.expected)
    }

    @Test(arguments: [
        Press(
            testDescription: "a menu outranks the clipboard screen it is drawn over",
            menuOpen: true, mode: .clipboard, expected: .closeMenu),
        Press(
            testDescription: "a menu outranks the file search screen it is drawn over",
            menuOpen: true, mode: .fileSearch, expected: .closeMenu)
    ])
    func aMenuOutranksTheScreenItIsDrawnOver(_ press: Press) {
        #expect(press.action == press.expected)
    }

    /// ⌘esc never reaches the responder chain, so the tap decides what counts as the chord.
    @Test(arguments: [
        Chord(testDescription: "a bare ⌘esc", flags: .maskCommand, isChord: true),
        Chord(testDescription: "an unmodified Escape", flags: [], isChord: false),
        Chord(testDescription: "⌥⌘esc, Force Quit", flags: [.maskCommand, .maskAlternate], isChord: false),
        Chord(testDescription: "⇧⌘esc, someone else's", flags: [.maskCommand, .maskShift], isChord: false),
        Chord(testDescription: "⌘A", keyCode: kVK_ANSI_A, flags: .maskCommand, isChord: false),
        // Caps Lock and fn ride along on real hardware without changing which chord was struck.
        Chord(
            testDescription: "⌘esc with Caps Lock and fn",
            flags: [.maskCommand, .maskAlphaShift, .maskSecondaryFn], isChord: true)
    ])
    func onlyABareCommandEscapeIsTheRootSearchChord(_ chord: Chord) {
        #expect(CommandEscapeTap.isChord(keyCode: Int64(chord.keyCode), flags: chord.flags) == chord.isChord)
    }
}
