import CoreGraphics
import Testing

@testable import Tinycast

@MainActor
struct PaletteNavigationTests {
    static func searchingLauncher() -> PaletteState {
        let state = PaletteState()
        state.prepare(mode: .launcher)
        state.query = "clipboard"
        state.selection = 3
        return state
    }

    // MARK: Screen motions

    @Test func aPreparedScreenIsARootWithNothingBehindIt() {
        #expect(!Self.searchingLauncher().canGoBack)
    }

    @Test func aPushedScreenOpensAsFreshAsAPreparedOne() {
        let state = Self.searchingLauncher()
        state.push(mode: .clipboard)
        #expect(state.mode == .clipboard)
        #expect(state.query.isEmpty)
        #expect(state.selection == 0)
        #expect(state.canGoBack, "the screen it was pushed over is still there to return to")
    }

    @Test func theBackStepRestoresTheScreenItsQueryAndItsSelection() {
        let state = Self.searchingLauncher()
        state.push(mode: .clipboard)
        state.emojiCategoryFilter = .pinned
        state.emojiGridColumnsOverride = .six

        #expect(state.pop())
        #expect(state.mode == .launcher)
        #expect(state.query == "clipboard")
        #expect(state.selection == 3)
        #expect(!state.canGoBack, "the restored screen is the root again")
        #expect(state.restoredSelection == nil, "only a preserving pop restores a row")

        #expect(!state.pop(), "a root has nowhere left to go")
        #expect(state.mode == .launcher, "a refused back step leaves the screen untouched")
        #expect(state.query == "clipboard")
    }

    @Test func aFreshEmojiScreenRestoresAllCategoriesAndTheConfiguredGrid() {
        let state = Self.searchingLauncher()
        state.emojiCategoryFilter = .category(.flags)
        state.emojiGridColumnsOverride = .ten
        state.prepare(mode: .emoji)
        #expect(state.emojiCategoryFilter == .all)
        #expect(state.emojiGridColumnsOverride == nil)
    }

    /// A list snapped to the top would throw away the very selection being restored.
    @Test func aBackStepScrollsTheRestoredRowIntoViewInsteadOfToTheTop() {
        let state = Self.searchingLauncher()
        state.push(mode: .emoji)
        let reset = state.resetToken
        let follow = state.followToken
        #expect(state.pop())
        #expect(state.resetToken == reset)
        #expect(state.followToken != follow)
    }

    @Test func aDeeperScreenReturnsToTheQueryThatFoundIt() {
        let state = Self.searchingLauncher()
        state.push(mode: .fileSearch)
        state.query = "quarterly report"
        state.push(mode: .emoji)
        #expect(state.pop())
        #expect(state.mode == .fileSearch)
        #expect(state.query == "quarterly report")
        #expect(state.pop())
        #expect(state.mode == .launcher)
        #expect(state.query == "clipboard")
    }

    /// `replace` is for a screen swapping its own contents, which is not a step of its own.
    @Test func replacingAScreenIsNotAStepOfItsOwn() {
        let state = Self.searchingLauncher()
        state.push(mode: .fileSearch)
        state.replace(mode: .fileSearch)
        #expect(state.canGoBack, "whatever the screen was opened over is kept")
        #expect(state.pop())
        #expect(state.mode == .launcher, "one back step still lands on the launcher")
    }

    @Test func aSummonIsANewRootNotAStepOntoTheOldStack() {
        let state = Self.searchingLauncher()
        state.push(mode: .clipboard)
        state.prepare(mode: .emoji)
        #expect(!state.canGoBack)
    }

    @Test func closingTheTabRingDropsTheStackWithoutDisturbingTheScreen() {
        let state = Self.searchingLauncher()
        state.push(mode: .clipboard)
        state.resetNavigation()
        #expect(!state.canGoBack)
        #expect(state.mode == .clipboard)
    }

    @Test func aRingHopCarriesTheQueryAndRowAndStepsBackAcross() {
        let state = Self.searchingLauncher()
        state.pushCarryingQuery(mode: .clipboard)
        #expect(state.mode == .clipboard)
        #expect(state.query == "clipboard")
        #expect(state.selection == 3)
        #expect(state.pop())
        #expect(state.mode == .launcher)
        #expect(state.query == "clipboard")
    }

    @Test func tabbingOutOfAScreenLeavesItsQueryToComeBackTo() {
        let state = Self.searchingLauncher()
        state.push(mode: .fileSearch)
        state.query = "quarterly report"
        state.push(mode: .clipboard)
        #expect(state.pop())
        #expect(state.mode == .fileSearch)
        #expect(state.query == "quarterly report")
        #expect(state.pop())
        #expect(state.mode == .launcher, "a second step reaches the launcher the ring started on")
    }

    // MARK: Preserved row

    @Test func leavingAScreenWithItsRowPreservedRestoresTheBrowserAndReleasesTheKeyboard() {
        let state = Self.searchingLauncher()
        state.push(mode: .fileSearch)
        state.query = "quarterly report"
        state.selection = 2
        state.push(mode: .emoji)
        #expect(state.query.isEmpty, "the pushed screen does not inherit the browser query")
        state.noteEditingField(true)

        #expect(state.pop(preservingSelection: true))
        #expect(state.mode == .fileSearch)
        #expect(state.query == "quarterly report")
        #expect(state.selection == 2)
        #expect(state.restoredSelection == 2)
        #expect(!state.isEditingField)

        state.query = "new search"
        #expect(state.restoredSelection == nil, "typing a new query releases the restored row")
        #expect(state.pop())
        #expect(state.mode == .launcher, "the browser still returns to the launcher search")
        #expect(state.query == "clipboard")
    }

    @Test func aFreshSummonReleasesTheRestoredSelection() {
        let state = Self.searchingLauncher()
        state.push(mode: .fileSearch)
        state.selection = 2
        state.push(mode: .emoji)
        #expect(state.pop(preservingSelection: true))
        #expect(state.restoredSelection == 2)
        state.prepare(mode: .fileSearch)
        #expect(state.restoredSelection == nil)
    }

    @Test func aRingHopDoesNotCarryTheRestoredRowAlong() {
        let state = Self.searchingLauncher()
        state.push(mode: .fileSearch)
        state.query = "quarterly report"
        state.selection = 1
        state.push(mode: .emoji)

        #expect(state.pop(preservingSelection: true))
        #expect(state.mode == .fileSearch)
        #expect(state.restoredSelection == 1)

        state.pushCarryingQuery(mode: .launcher)
        #expect(state.restoredSelection == nil, "a ring hop does not carry the restored row along")
    }

    // MARK: Preserved selection

    static func preservedClipboard() -> PaletteState {
        let state = PaletteState()
        state.prepare(mode: .clipboard)
        state.query = "draft"
        state.clipboardFilter = .text
        state.query = ""
        state.clipboardFilter = .all
        state.selection = 2
        state.preserveSelection()
        return state
    }

    @Test func aProgrammaticChangeKeepsItsChosenRowThroughTheObservers() {
        let state = Self.preservedClipboard()
        state.clipboardFilter = .all
        #expect(state.selection == 2)
        #expect(state.restoredSelection == 2)
    }

    @Test func aNewTypeFilterReleasesThePreservedSelection() {
        let state = Self.preservedClipboard()
        state.clipboardFilter = .link
        #expect(state.restoredSelection == nil)
    }

    @Test func aNewQueryReleasesThePreservedSelection() {
        let state = Self.preservedClipboard()
        state.clipboardFilter = .link
        state.selection = 1
        state.preserveSelection()
        #expect(state.restoredSelection == 1)
        state.query = "another"
        #expect(state.restoredSelection == nil)
    }

    // MARK: Pasted queries

    @Test func aMultiLinePasteCollapsesToOneLineWithNoEdgeBreaks() {
        let state = Self.searchingLauncher()
        state.query = "\nfirst pasted row,\r\nsecond pasted row\u{2028}third\n"
        #expect(state.collapseQueryLineBreaks())
        #expect(state.query == "first pasted row, second pasted row third")
    }

    @Test func aSingleLineQueryIsLeftAlone() {
        let state = Self.searchingLauncher()
        state.query = "first pasted row, second pasted row third"
        #expect(!state.collapseQueryLineBreaks())
        #expect(state.query == "first pasted row, second pasted row third")
    }

    // MARK: Hover arming

    static let rest = CGPoint(x: 400, y: 300)

    static func shown() -> PaletteState {
        let state = PaletteState()
        state.disarmHoverHighlight(pointerAt: rest)
        return state
    }

    static func armed() -> PaletteState {
        let state = shown()
        state.notePointerMoved(to: CGPoint(x: rest.x + 40, y: rest.y))
        return state
    }

    @Test func aPaletteJustShownIsDisarmed() {
        let state = Self.shown()
        #expect(!state.hoverHighlightArmed)
        state.notePointerMoved(to: Self.rest)
        #expect(!state.hoverHighlightArmed, "a mouse-moved event that has not moved arms nothing")
    }

    @Test func switchingModeDisarmsTheHighlightAgain() {
        let state = Self.armed()
        state.prepare(mode: .clipboard)
        #expect(!state.hoverHighlightArmed)
    }

    @Test func aPointerMovedAcrossThePanelArmsTheHighlight() {
        #expect(Self.armed().hoverHighlightArmed)
    }

    @Test func movementIsMeasuredAsADistanceNotPerAxis() {
        let state = Self.shown()
        state.notePointerMoved(to: CGPoint(x: Self.rest.x + 3, y: Self.rest.y + 3))
        #expect(state.hoverHighlightArmed)
    }

    @Test func movementAccumulatesWhileTheAnchorHolds() {
        let state = Self.shown()
        for step in 1...4 {
            state.notePointerMoved(to: CGPoint(x: Self.rest.x + CGFloat(step), y: Self.rest.y))
        }
        #expect(state.hoverHighlightArmed)
    }

    @Test func aScrollDropsTheHighlight() {
        let state = Self.armed()
        state.disarmHoverHighlight(pointerAt: Self.rest)
        #expect(!state.hoverHighlightArmed)
    }

    /// Each scroll event re-anchors, so pointer drift cannot accumulate into a deliberate move.
    @Test func aWheelNudgingThePointerStaysDisarmedForTheWholeGesture() {
        let state = Self.armed()
        for step in 1...20 {
            let nudged = CGPoint(x: Self.rest.x + CGFloat(step), y: Self.rest.y)
            state.disarmHoverHighlight(pointerAt: nudged)
            state.notePointerMoved(to: nudged)
        }
        #expect(!state.hoverHighlightArmed)
    }

    @Test func onlyARealMoveRearmsAfterAScroll() {
        let state = Self.armed()
        state.disarmHoverHighlight(pointerAt: Self.rest)
        // The mouse-moved AppKit delivers as the gesture ends carries the pointer it already had.
        state.notePointerMoved(to: Self.rest)
        #expect(!state.hoverHighlightArmed, "the gesture's own trailing mouse-moved")
        state.notePointerMoved(to: CGPoint(x: Self.rest.x + 2, y: Self.rest.y + 1))
        #expect(!state.hoverHighlightArmed, "a hand resting on the mouse jogging it a point")
        state.notePointerMoved(to: CGPoint(x: Self.rest.x + 12, y: Self.rest.y))
        #expect(state.hoverHighlightArmed)
    }

    @Test func disarmingBumpsTheTokenThatClearsLitRows() {
        let state = Self.armed()
        let token = state.hoverDisarmToken
        state.disarmHoverHighlight(pointerAt: Self.rest)
        #expect(state.hoverDisarmToken != token)
    }

    /// A scroll over a disarmed palette, so neither it nor arming may re-render rows.
    static func disarmedAgain() -> PaletteState {
        let state = armed()
        state.disarmHoverHighlight(pointerAt: rest)
        return state
    }

    @Test func anAlreadyDisarmedPaletteBumpsNothing() {
        let state = Self.disarmedAgain()
        let quiet = state.hoverDisarmToken
        state.disarmHoverHighlight(pointerAt: Self.rest)
        state.notePointerMoved(to: Self.rest)
        #expect(state.hoverDisarmToken == quiet)
    }

    @Test func armingIsSilentSoPointerMovementNeverRebuilds() {
        let state = Self.disarmedAgain()
        let quiet = state.hoverDisarmToken
        state.disarmHoverHighlight(pointerAt: Self.rest)
        state.notePointerMoved(to: Self.rest)
        state.notePointerMoved(to: CGPoint(x: Self.rest.x + 40, y: Self.rest.y))
        #expect(state.hoverDisarmToken == quiet)
    }
}
