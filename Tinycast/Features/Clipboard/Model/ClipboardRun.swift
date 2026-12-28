import Foundation

/// One ⌘V's worth of a multiple selection: neighbours that fit a single paste travel together.
enum ClipboardRun: Equatable, Sendable {
    case text(String)
    case image(ClipboardItem)
    case files([ClipboardItem])

    static func runs(of items: [ClipboardItem], asPlainText: Bool = false) -> [Self] {
        items.reduce(into: []) { runs, item in
            guard let next = run(of: item, asPlainText: asPlainText) else { return }
            guard let merged = runs.last?.merged(with: next) else {
                runs.append(next)
                return
            }
            runs[runs.endIndex - 1] = merged
        }
    }

    private static func run(of item: ClipboardItem, asPlainText: Bool) -> Self? {
        switch item.kind {
        case .image: .image(item)
        case .file where !asPlainText: .files([item])
        case .text, .file: item.plainText.map(Self.text)
        }
    }

    /// Images stay apart, because many apps take only the first one a pasteboard holds.
    private func merged(with next: Self) -> Self? {
        switch (self, next) {
        case (.text(let first), .text(let second)): .text(first + "\n" + second)
        case (.files(let first), .files(let second)): .files(first + second)
        default: nil
        }
    }
}
