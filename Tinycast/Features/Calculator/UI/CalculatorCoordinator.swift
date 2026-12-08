import AppKit

/// Owns copying a calculation out of the inline card.
@MainActor
final class CalculatorCoordinator {
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    /// Only what reaches the pasteboard is localized; the card keeps the canonical answer.
    private var format: CalcNumberFormat { core.calcNumberFormat }

    func copyCalculatorResult(_ result: CalcResult) {
        guard case .value(_, let copyText) = result.payload else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(format.localized(copyText))
    }

    /// `⌘↵` on the card: the answer becomes the query, so the next step chains onto it.
    @discardableResult
    func putAnswerInSearchBar(_ result: CalcResult) -> Bool {
        guard case .value(_, let copyText) = result.payload, result.canChain,
            !core.palette.isComposing
        else { return false }
        core.palette.rewriteQuery(format.localized(copyText))
        return true
    }

    func copyCalculationWithExpression(_ result: CalcResult) {
        guard case .value(_, let copyText) = result.payload else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        let format = format
        Paster.copyPlainText(
            "\(format.localizedExpression(result.expression)) = \(format.localized(copyText))")
    }
}
