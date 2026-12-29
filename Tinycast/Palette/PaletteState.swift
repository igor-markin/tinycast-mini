import Foundation

/// A screen to return to, held with enough state that going back looks like never having left.
struct PaletteFrame: Equatable {
    let mode: PaletteMode
    let query: String
    let selection: Int
    /// The launched row, found again by id: recording its visit can move it.
    var launcherRowID: String?
}

@MainActor
@Observable
final class PaletteState {
    var mode: PaletteMode = .launcher { didSet { restoredRow = nil } }
    /// The screens below `mode`, innermost last: a summon starts a new one, navigating pushes on.
    private(set) var backStack: [PaletteFrame] = []
    var query: String = "" { didSet { restoredRow = nil } }
    /// The entry being launched, so a screen it pushes remembers the row to come back to.
    @ObservationIgnored var launchingEntryID: String?
    @ObservationIgnored private var restoredRow: (index: Int, launcherRowID: String?)?
    var restoredSelection: Int? { restoredRow?.index }
    var selection: Int = 0 { didSet { selectionAnchor = nil } }
    /// The fixed end of a ⇧ range; every plain write to `selection` drops it.
    private(set) var selectionAnchor: Int?
    /// True while an IME holds marked text, which leaves `query` empty. The panel publishes it.
    var isComposing = false
    var clipboardFilter: ClipboardFilter = .all {
        didSet { if oldValue != clipboardFilter { restoredRow = nil } }
    }
    var fileSearchFilter: FileSearchFilter = .all
    /// Ordering out leaves the SwiftUI tree mounted, so a media preview needs this to stop playing.
    private(set) var isVisible = false
    /// Changes every time the palette is shown so the search field can re-focus.
    var focusToken = UUID()
    /// Bumped when a screen opens fresh, so its list lands again even when nothing else changed.
    var resetToken = UUID()
    /// Bumped when an action reorders the list, so the highlight scrolls back into view.
    var followToken = UUID()
    /// AppKit binds ⌘. to `cancelOperation:`, so the field editor eats it before `onKeyPress`.
    private(set) var pinChordToken = UUID()
    /// Bumped when AppKit resolves ⌘1…⌘0 to a slot index from the physical number row.
    private(set) var favoriteSlotToken = UUID()
    private(set) var favoriteSlotIndex: Int?
    var forceExpanded = false
    /// The paste target, mirrored on every show; `prepare` resets the screen, not this.
    var pasteTarget: PasteTarget?
    /// True once ⌘ has been *held*, which numbers the favorite rows. The panel is the only writer.
    private(set) var commandHeld = false
    /// A chord is a tap, so the numbering waits out the tap before it claims the trailing labels.
    @ObservationIgnored private var commandHoldTask: Task<Void, Never>?
    /// Set by a chord: the numbering stays hidden until ⌘ is let go.
    @ObservationIgnored private var commandChorded = false
    /// True while a control inside a screen has a list open, which owns the arrows and ↵ whole.
    private(set) var isControlListOpen = false
    /// Bumped when a press lands outside an open control list, which is how the list learns of it.
    private(set) var controlListDismissToken = UUID()
    /// True only once the pointer has moved of its own accord; untracked, so it never re-renders.
    @ObservationIgnored private(set) var hoverHighlightArmed = false
    /// Bumped when the highlight drops, so a lit row clears even though the pointer never left it.
    private(set) var hoverDisarmToken = UUID()
    /// Where the pointer stood when the list last moved on its own; movement is measured from here.
    @ObservationIgnored private var hoverAnchor: CGPoint = .zero
    /// A containment test, because hit-testing a rebuilding hierarchy misses the field.
    @ObservationIgnored var searchFieldFrame: CGRect = .zero
    /// True while a palette menu is open. See docs/features/palette.md#menu-open-input-freeze.
    @ObservationIgnored var menuOpen = false { didSet { onMenuOpenChanged?(menuOpen) } }
    var menuQuery = ""
    /// Fired when `menuOpen` flips, so the panel can hide the caret without a focus swap.
    @ObservationIgnored var onMenuOpenChanged: ((Bool) -> Void)?
    /// A fresh presentation resets a long popover to the row it opens with.
    private(set) var menuPresentationToken = UUID()

    func noteVisible(_ visible: Bool) {
        isVisible = visible
    }

    var canGoBack: Bool { !backStack.isEmpty }

    func prepare(mode: PaletteMode) {
        backStack.removeAll()
        replace(mode: mode)
    }

    /// Swap the screen in place, leaving whatever it was opened over still behind it.
    func replace(mode: PaletteMode) {
        openScreen(mode)
        resetToken = UUID()
    }

    func push(mode: PaletteMode) {
        backStack.append(
            PaletteFrame(
                mode: self.mode, query: query, selection: selection,
                launcherRowID: self.mode == .launcher ? launchingEntryID : nil))
        replace(mode: mode)
    }

    func pop() -> Bool {
        guard let frame = backStack.popLast() else { return false }
        openScreen(frame.mode)
        query = frame.query
        selection = frame.selection
        if frame.mode == .launcher { restoredRow = (frame.selection, frame.launcherRowID) }
        // Not `resetToken`: landing the list again would throw away the selection restored here.
        followToken = UUID()
        return true
    }

    /// Tab's step deeper into the ring: the screen crossed from is the step back, query and all.
    func pushCarryingQuery(mode: PaletteMode) {
        backStack.append(PaletteFrame(mode: self.mode, query: query, selection: selection))
        self.mode = mode
    }

    /// The search field is one line, so pasted line breaks become spaces; true when it rewrote.
    func collapseQueryLineBreaks() -> Bool {
        guard query.contains(where: \.isNewline) else { return false }
        query = query.split(whereSeparator: \.isNewline).joined(separator: " ")
        return true
    }

    /// Tab closing the ring on the launcher, which is its root: nothing is left behind it.
    func resetNavigation() {
        backStack.removeAll()
    }

    private func openScreen(_ mode: PaletteMode) {
        self.mode = mode
        query = ""
        selection = 0
        isComposing = false
        isControlListOpen = false
        clipboardFilter = .all
        fileSearchFilter = .all
        forceExpanded = false
        dropHoverHighlight()
        menuOpen = false
        menuQuery = ""
        focusToken = UUID()
    }

    /// Long enough that ⌘↵ or ⌘K never flashes the numbering, short enough to feel like a reveal.
    private static let commandHoldDelay = Duration.milliseconds(400)

    func notePinChord() {
        pinChordToken = UUID()
    }

    func noteMenuPresentation() {
        menuPresentationToken = UUID()
    }

    func extendSelection(from current: Int, to index: Int) {
        let anchor = selectionAnchor ?? current
        selection = index
        selectionAnchor = anchor
    }

    /// ⇧ with ↑/↓: one row further, stopping at either end of a list `count` long.
    func extendSelection(by delta: Int, count: Int) {
        guard count > 0 else { return }
        let current = min(max(selection, 0), count - 1)
        extendSelection(from: current, to: min(max(current + delta, 0), count - 1))
    }

    /// Every highlighted row of a list `count` long; nil when it is empty.
    func selectedRange(count: Int) -> ClosedRange<Int>? {
        guard count > 0 else { return nil }
        let head = min(max(selection, 0), count - 1)
        let anchor = min(max(selectionAnchor ?? head, 0), count - 1)
        return min(head, anchor)...max(head, anchor)
    }

    func preserveSelection() {
        restoredRow = (selection, nil)
    }

    /// Nil when the launched row is gone, so the launcher lands where it usually does.
    func restoredLauncherSelection<Row: Identifiable>(in rows: [Row]) -> Int? where Row.ID == String {
        guard let id = restoredRow?.launcherRowID else { return restoredSelection }
        return rows.firstIndex { $0.id == id }
    }

    func noteFavoriteSlot(_ index: Int) {
        favoriteSlotIndex = index
        favoriteSlotToken = UUID()
    }

    func noteCommandHeld(_ held: Bool) {
        commandHoldTask?.cancel()
        commandHoldTask = nil
        guard held else {
            commandHeld = false
            commandChorded = false
            return
        }
        guard !commandHeld, !commandChorded else { return }
        commandHoldTask = Task { [weak self] in
            try? await Task.sleep(for: Self.commandHoldDelay)
            guard !Task.isCancelled else { return }
            self?.commandHeld = true
        }
    }

    /// A chord's own work, such as Settings starting up, can outlast the hold delay.
    func noteCommandChord() {
        commandHoldTask?.cancel()
        commandHoldTask = nil
        commandChorded = true
        commandHeld = false
    }

    /// Set by a control whose own list is up; the palette leaves every navigation key to it.
    func noteControlListOpen(_ open: Bool) {
        guard open != isControlListOpen else { return }
        isControlListOpen = open
    }

    func dismissControlList() {
        guard isControlListOpen else { return }
        controlListDismissToken = UUID()
    }

    func notePointerMoved(to location: CGPoint) {
        guard !hoverHighlightArmed, HoverArming.isDeliberate(location, from: hoverAnchor) else {
            return
        }
        hoverHighlightArmed = true
    }

    /// Movement is measured from where the pointer stands now: drift is not a new choice.
    func disarmHoverHighlight(pointerAt location: CGPoint) {
        hoverAnchor = location
        dropHoverHighlight()
    }

    private func dropHoverHighlight() {
        guard hoverHighlightArmed else { return }
        hoverHighlightArmed = false
        hoverDisarmToken = UUID()
    }
}
