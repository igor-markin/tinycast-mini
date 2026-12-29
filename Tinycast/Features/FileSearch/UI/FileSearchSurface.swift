import Darwin
import SwiftUI

struct FileSearchSurface: View {
    let url: URL
    @State private var inspected: Inspected?

    /// What one look at the file found, taken once per selection.
    private struct Inspected: Sendable {
        let url: URL
        /// Nil for a file whose contents are still in the cloud.
        let kind: FileSearchPreviewKind?
        var text: String?
    }

    /// Enough of a source file to read, and a bound on what a binary costs to rule out.
    private nonisolated static let headLimit = 256 * 1024
    /// How long the last preview may stand in, so a quick look never blinks between two files.
    private static let staleGrace = Duration.milliseconds(150)

    var body: some View {
        surface.task(id: url) { await inspect() }
    }

    @ViewBuilder private var surface: some View {
        if let inspected {
            switch inspected.kind {
            case .quickLook: QuickLookSurface(url: inspected.url)
            case .pdf: PDFSurface(url: inspected.url)
            case .media: FileSearchMediaPlayer(url: inspected.url)
            case .text: PlainTextSurface(text: inspected.text ?? "")
            case nil: NotDownloaded()
            }
        } else {
            Color.clear
        }
    }

    private func inspect() async {
        let url = url
        let expiry = Task {
            try await Task.sleep(for: Self.staleGrace)
            inspected = nil
        }
        let found = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { Self.inspect(url) }.value
        } onCancel: {
            expiry.cancel()
        }
        expiry.cancel()
        // Cancelling the selection does not stop the read, so a late one must not land on the next.
        guard !Task.isCancelled else { return }
        inspected = found
    }

    private nonisolated static func inspect(_ url: URL) -> Inspected {
        // Reading any of it would make the provider download all of it, just for a highlighted row.
        guard !isDataless(url) else { return Inspected(url: url, kind: nil) }
        if let kind = FileSearchPreviewKind(pathExtension: url.pathExtension) {
            return Inspected(url: url, kind: kind)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return Inspected(url: url, kind: .quickLook)
        }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: headLimit)) ?? Data()
        let kind = FileSearchPreviewKind(
            pathExtension: url.pathExtension, head: head, isWholeFile: head.count < headLimit)
        let text = kind == .text ? String(decoding: head, as: UTF8.self) : nil
        return Inspected(url: url, kind: kind, text: text)
    }

    private nonisolated static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_DATALESS) != 0
    }
}

private struct NotDownloaded: View {

    @Environment(\.metrics) private var metrics

    var body: some View {
        VStack(spacing: metrics.spacing.md) {
            Image(systemName: "icloud.and.arrow.down")
                .font(.system(.largeTitle))
                .symbolRenderingMode(.hierarchical)
            Text("Not downloaded")
        }
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
