import CoreServices
import Foundation
import Testing

@testable import Tinycast

@Suite(.timeLimit(.minutes(1)))
struct FileSystemWatcherTests {
    private let scratch: ScratchDirectory
    private let root: URL

    init() throws {
        scratch = try ScratchDirectory("file-watcher")
        let path = try #require(
            scratch.url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        root = URL(filePath: path, directoryHint: .isDirectory)
    }

    @Test func aFileCreatedInANestedFolderReportsThatFolder() async throws {
        let folder = root.appending(path: "nested", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let (events, watcher) = try watch(root)
        try Data().write(to: folder.appending(path: "new.txt"))
        #expect(await Self.reports(events) { Self.path($0) == folder.path(percentEncoded: false) })
        withExtendedLifetime(watcher) {}
    }

    @Test func removingTheWatchedFolderIsFlaggedAsARootChange() async throws {
        let folder = root.appending(path: "watched", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let (events, watcher) = try watch(folder)
        try FileManager.default.removeItem(at: folder)
        #expect(await Self.reports(events) { $0.has(kFSEventStreamEventFlagRootChanged) })
        withExtendedLifetime(watcher) {}
    }

    private func watch(_ folder: URL) throws -> (AsyncStream<FileSystemWatcher.Event>, FileSystemWatcher) {
        let (events, continuation) = AsyncStream.makeStream(of: FileSystemWatcher.Event.self)
        let watcher = try #require(
            FileSystemWatcher(
                paths: [folder.path], since: FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                queue: DispatchQueue(label: "file-watcher-tests"),
                handler: { batch in for event in batch { continuation.yield(event) } }))
        return (events, watcher)
    }

    private static func reports(
        _ events: AsyncStream<FileSystemWatcher.Event>, _ matches: (FileSystemWatcher.Event) -> Bool
    ) async -> Bool {
        for await event in events where matches(event) { return true }
        return false
    }

    private static func path(_ event: FileSystemWatcher.Event) -> String {
        event.path.hasSuffix("/") ? event.path : event.path + "/"
    }
}
