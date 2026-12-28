import Foundation
import Testing

@testable import Tinycast

@Suite(.timeLimit(.minutes(1)))
struct ClipboardTextWorkerTests {
    private let scratch: ScratchDirectory
    private let image: URL

    init() throws {
        scratch = try ScratchDirectory("clipboard-text-worker")
        image = scratch.url.appending(path: "shot.png")
    }

    @Test(arguments: [(false, "image"), (true, "pdf")])
    func theHelperIsToldTheKindAndThePath(_ isPDF: Bool, _ kind: String) async throws {
        let helper = try helper(#"printf '%s|%s' "$1" "$2""#)
        let text = try await ClipboardTextWorker.extract(at: image, isPDF: isPDF, executable: helper)
        #expect(text == "\(kind)|\(image.path)")
    }

    @Test func aHelperThatFailsReportsAFailedRecognition() async throws {
        let helper = try helper("printf partial; exit 1")
        await #expect(throws: ClipboardTextWorker.Failure.recognition) {
            try await ClipboardTextWorker.extract(at: image, isPDF: false, executable: helper)
        }
    }

    @Test func aMissingHelperReportsAFailedRecognition() async {
        let missing = scratch.url.appending(path: "missing")
        await #expect(throws: ClipboardTextWorker.Failure.recognition) {
            try await ClipboardTextWorker.extract(at: image, isPDF: false, executable: missing)
        }
    }

    @Test func outputThatIsNotTextReportsAFailedRecognition() async throws {
        let helper = try helper(#"printf '\377\376'"#)
        await #expect(throws: ClipboardTextWorker.Failure.recognition) {
            try await ClipboardTextWorker.extract(at: image, isPDF: false, executable: helper)
        }
    }

    @Test func aHelperThatNeverStopsWritingIsCutOff() async throws {
        let helper = try helper("exec yes")
        await #expect(throws: ClipboardTextWorker.Failure.outputLimit) {
            try await ClipboardTextWorker.extract(at: image, isPDF: false, executable: helper)
        }
    }

    @Test func aStuckHelperIsStoppedAtTheTimeout() async throws {
        let helper = try helper("exec tail -f /dev/null")
        await #expect(throws: ClipboardTextWorker.Failure.recognition) {
            try await ClipboardTextWorker.extract(
                at: image, isPDF: false, executable: helper, timeout: .milliseconds(200))
        }
    }

    @Test func cancellingStopsAStuckHelper() async throws {
        let helper = try helper("exec tail -f /dev/null")
        let image = image
        let extraction = Task {
            try await ClipboardTextWorker.extract(at: image, isPDF: false, executable: helper)
        }
        extraction.cancel()
        await #expect(throws: CancellationError.self) { try await extraction.value }
    }

    @Test(arguments: [
        ClipboardItem(text: "prose", sourceBundleID: nil),
        ClipboardItem(filePath: "/scratch/movie.mov", sourceBundleID: nil)
    ])
    func anItemWithNothingToReadStartsNoHelper(_ item: ClipboardItem) async throws {
        #expect(try await ClipboardTextWorker.extract(item).isEmpty)
    }

    private func helper(_ body: String) throws -> URL {
        let url = scratch.url.appending(path: "helper.sh")
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
