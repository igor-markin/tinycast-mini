import Testing

@testable import Tinycast

@MainActor
struct PaletteRangeSelectionTests {
    private let state = PaletteState()

    @Test func extendingKeepsTheRowItStartedFrom() {
        state.selection = 2
        state.extendSelection(from: 2, to: 3)
        state.extendSelection(from: 3, to: 4)
        #expect(state.selection == 4)
        #expect(state.selectedRange(count: 10) == 2...4)
    }

    @Test func extendingBackPastTheAnchorTurnsTheRangeAround() {
        state.selection = 2
        state.extendSelection(from: 2, to: 3)
        state.extendSelection(from: 3, to: 0)
        #expect(state.selectedRange(count: 10) == 0...2)
    }

    @Test(arguments: [4, 6])
    func aPlainMoveReturnsToOneRow(_ row: Int) {
        state.selection = 2
        state.extendSelection(from: 2, to: 4)
        state.selection = row
        #expect(state.selectedRange(count: 10) == row...row)
    }

    @Test func aShorterListClampsTheRange() {
        state.selection = 1
        state.extendSelection(from: 1, to: 8)
        #expect(state.selectedRange(count: 4) == 1...3)
        #expect(state.selectedRange(count: 0) == nil)
    }

    @Test func aFreshScreenStartsWithOneRow() {
        state.extendSelection(from: 0, to: 3)
        state.prepare(mode: .clipboard)
        #expect(state.selectedRange(count: 10) == 0...0)
    }

    @Test(arguments: [(1, 2...4), (-1, 0...2)])
    func steppingStopsAtEitherEndOfTheList(_ delta: Int, _ expected: ClosedRange<Int>) {
        state.selection = 2
        for _ in 0..<10 { state.extendSelection(by: delta, count: 5) }
        #expect(state.selectedRange(count: 5) == expected)
    }

    @Test func steppingInAnEmptyListSelectsNothing() {
        state.extendSelection(by: 1, count: 0)
        #expect(state.selection == 0)
        #expect(state.selectionAnchor == nil)
    }

    @Test func steppingStartsFromTheRowThatIsStillThere() {
        state.selection = 9
        state.extendSelection(by: -1, count: 3)
        #expect(state.selectedRange(count: 3) == 1...2)
    }
}
