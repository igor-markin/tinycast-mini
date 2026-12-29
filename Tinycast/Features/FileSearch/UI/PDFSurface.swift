import PDFKit
import SwiftUI

/// A PDF drawn in process, where the wheel reaches it the way it reaches QuickLook's text view.
struct PDFSurface: View {
    let url: URL
    @State private var document: PDFDocument?

    /// Read off the main actor and handed over once; nothing there keeps the document.
    private struct Loaded: @unchecked Sendable { let document: PDFDocument? }

    var body: some View {
        PDFPages(document: document).task(id: url) { await load() }
    }

    private func load() async {
        // Cleared first: the previous file's pages must not sit under this one's name.
        document = nil
        let url = url
        let loaded = await Task.detached(priority: .userInitiated) {
            Loaded(document: PDFDocument(url: url))
        }.value
        guard !Task.isCancelled else { return }
        document = loaded.document
    }
}

private struct PDFPages: NSViewRepresentable {
    let document: PDFDocument?

    func makeNSView(context: Context) -> PDFView {
        let view = PreviewPDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        view.document = document
    }

    static func dismantleNSView(_ view: PDFView, coordinator: ()) {
        view.document = nil
    }
}

/// Clicking a page must not move the keyboard off the search field.
private final class PreviewPDFView: PDFView, KeyboardFocusRefusing {}
