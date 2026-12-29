import AppKit
import Carbon.HIToolbox
import OSLog

enum Paster {
    private static let logger = Logger(subsystem: "com.tinycast", category: "Paste")

    /// Stamped on Tinycast Mini's own synthetic keystrokes so its own taps can tell them apart.
    static let tinycastEventTag: Int64 = 0x54494E59

    /// Covers the gap between `activate()` returning and the target app accepting a keystroke.
    private static let activationDelay: TimeInterval = 0.08

    /// How often, and how many times, a slow app is given another moment to come forward.
    private static let activationRetryInterval: TimeInterval = 0.05
    private static let activationRetries = 10

    /// Shorter: no activation to wait on, only the pasteboard write reaching the target's process.
    private static let directPostDelay: TimeInterval = 0.05

    enum Delivery {
        case activate
        /// Leaves focus alone, and posts only if the app is still in front.
        case whileFrontmost
        case inPlace
    }

    typealias Completion = @MainActor (_ posted: Bool, _ changeCount: Int) -> Void

    /// How the target app is brought forward and recognized, injected so a suite moves no window.
    @MainActor
    struct TargetFocus {
        var activate: @MainActor (NSRunningApplication) -> Void = { $0.activate() }
        var isInFront: @MainActor (NSRunningApplication) -> Bool = {
            NSWorkspace.shared.frontmostApplication == $0
        }
    }

    @MainActor @discardableResult
    static func paste(
        _ item: ClipboardItem, store: ClipboardStore, into target: NSRunningApplication?,
        completion: Completion? = nil
    ) -> Bool {
        guard copy(item, store: store) else { return false }
        pasteContents(into: target, completion: completion)
        return true
    }

    /// Paste only the item's text, so a file arrives as its path and the receiver's style applies.
    @MainActor @discardableResult
    static func pastePlainText(
        _ item: ClipboardItem, store: ClipboardStore, into target: NSRunningApplication?,
        completion: Completion? = nil
    ) -> Bool {
        guard let text = item.plainText else { return false }
        writeString(text)
        pasteContents(into: target, completion: completion)
        store.promote(item)
        return true
    }

    /// Put the item on the pasteboard without pasting; the marker stops re-capture.
    @MainActor @discardableResult
    static func copy(
        _ item: ClipboardItem, store: ClipboardStore, to pb: NSPasteboard = .general
    ) -> Bool {
        guard write(item, store: store, to: pb) else { return false }
        store.promote(item)
        return true
    }

    /// Put a string on the pasteboard unmarked, so it enters history like any other copy.
    @MainActor @discardableResult
    static func copyPlainText(_ text: String, to pb: NSPasteboard = .general) -> Bool {
        pb.clearContents()
        pb.declareTypes([.string], owner: nil)
        return pb.setString(text, forType: .string)
    }

    @MainActor
    static func pasteFile(
        _ url: URL, into target: NSRunningApplication?, completion: Completion? = nil
    ) {
        PasteboardFiles.write(url, to: .general)
        pasteContents(into: target, completion: completion)
    }

    @MainActor
    private static func writeString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, ClipboardManager.internalType], owner: nil)
        pb.setString(text, forType: .string)
        pb.setData(Data(), forType: ClipboardManager.internalType)
    }

    /// Posts ⌘V to the recorded app only, and only while the pasteboard still holds this write.
    @MainActor
    static func pasteContents(
        into app: NSRunningApplication?, delivery: Delivery = .activate,
        on board: NSPasteboard = .general, focus: TargetFocus? = nil,
        post: @escaping @MainActor (pid_t) -> Bool = postCommandV,
        completion: Completion? = nil
    ) {
        let count = board.changeCount
        guard let app, !app.isTerminated else {
            logger.error("Paste skipped: no running app to paste into")
            completion?(false, count)
            return
        }
        let focus = focus ?? TargetFocus()
        let paste = PendingPaste(
            app: app, pid: app.processIdentifier, delivery: delivery, board: board, count: count,
            focus: focus, post: post, completion: completion)
        if delivery == .activate {
            focus.activate(app)
            paste.deliver(after: activationDelay, retries: activationRetries)
        } else {
            paste.deliver(after: directPostDelay, retries: 0)
        }
    }

    @MainActor
    private struct PendingPaste {
        let app: NSRunningApplication
        let pid: pid_t
        let delivery: Delivery
        let board: NSPasteboard
        let count: Int
        let focus: TargetFocus
        let post: @MainActor (pid_t) -> Bool
        let completion: Completion?

        func deliver(after delay: TimeInterval, retries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard board.changeCount == count, !app.isTerminated,
                    NSRunningApplication(processIdentifier: pid) == app
                else {
                    logger.error("Paste skipped: the clipboard or the target app changed")
                    completion?(false, count)
                    return
                }
                if delivery != .inPlace, !focus.isInFront(app) {
                    guard retries == 0 else {
                        return deliver(after: activationRetryInterval, retries: retries - 1)
                    }
                    logger.error("Paste skipped: the target app is not in front")
                    completion?(false, count)
                    return
                }
                // Outside the optional call, which skips its arguments when there is no completion.
                let posted = post(pid)
                completion?(posted, count)
            }
        }
    }

    /// Whether anything was written; a vanished item leaves the pasteboard untouched.
    @MainActor @discardableResult
    static func write(
        _ item: ClipboardItem, store: ClipboardStore, to pb: NSPasteboard = .general
    ) -> Bool {
        switch item.kind {
        case .text:
            guard let text = item.text else { return false }
            pb.clearContents()
            pb.declareTypes([.string, ClipboardManager.internalType], owner: nil)
            pb.setString(text, forType: .string)
        case .image:
            guard let url = store.imageURL(for: item),
                let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            else {
                return false
            }
            pb.clearContents()
            pb.declareTypes([.png, .fileURL, ClipboardManager.internalType], owner: nil)
            pb.setData(data, forType: .png)
            // A text-only receiver ignores image data but pastes a file URL as its path.
            pb.setData(url.dataRepresentation, forType: .fileURL)
        case .file:
            guard let url = store.fileURL(for: item),
                FileManager.default.fileExists(atPath: url.path)
            else { return false }
            pb.clearContents()
            pb.declareTypes([.fileURL, .string, ClipboardManager.internalType], owner: nil)
            pb.setData(url.dataRepresentation, forType: .fileURL)
            // Both types: a file-taking app receives the file, a text field receives the path.
            pb.setString(url.path, forType: .string)
        }
        pb.setData(Data(), forType: ClipboardManager.internalType)
        return true
    }

    /// Every run on the board at once; entries whose file is gone are left out.
    @MainActor @discardableResult
    static func write(
        _ runs: [ClipboardRun], store: ClipboardStore, to pb: NSPasteboard = .general
    ) -> Bool {
        let entries = runs.flatMap { pasteboardItems(for: $0, store: store) }
        guard !entries.isEmpty else { return false }
        for entry in entries { entry.setData(Data(), forType: ClipboardManager.internalType) }
        pb.clearContents()
        return pb.writeObjects(entries)
    }

    @MainActor
    private static func pasteboardItems(
        for run: ClipboardRun, store: ClipboardStore
    ) -> [NSPasteboardItem] {
        switch run {
        case .text(let text):
            let entry = NSPasteboardItem()
            entry.setString(text, forType: .string)
            return [entry]
        case .image(let item):
            guard let url = store.imageURL(for: item),
                let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            else { return [] }
            let entry = NSPasteboardItem()
            entry.setData(data, forType: .png)
            entry.setData(url.dataRepresentation, forType: .fileURL)
            return [entry]
        case .files(let items):
            return items.compactMap { item in
                guard let url = store.fileURL(for: item),
                    FileManager.default.fileExists(atPath: url.path)
                else { return nil }
                let entry = NSPasteboardItem()
                entry.setData(url.dataRepresentation, forType: .fileURL)
                entry.setString(url.path, forType: .string)
                return entry
            }
        }
    }

    /// One ⌘V per run; false only when one was refused with its entry still on the board.
    @MainActor @discardableResult
    static func paste(
        _ runs: [ClipboardRun], store: ClipboardStore, into app: NSRunningApplication?,
        delivery: Delivery, on board: NSPasteboard = .general,
        post: @escaping @MainActor (pid_t) -> Bool = postCommandV
    ) async throws -> Bool {
        var lastWrite: Int?
        for run in runs {
            if let lastWrite, board.changeCount != lastWrite { return true }
            guard write([run], store: store, to: board) else { continue }
            // Activating again would pull back an app the reader has since left.
            let step: Delivery = delivery == .activate && lastWrite != nil ? .whileFrontmost : delivery
            lastWrite = board.changeCount
            let delivered = await withCheckedContinuation { continuation in
                pasteContents(
                    into: app, delivery: step, on: board, post: post,
                    completion: { posted, _ in continuation.resume(returning: posted) })
            }
            guard delivered else { return board.changeCount != lastWrite }
            try await Task.sleep(for: .seconds(PasteSequence.settleInterval))
        }
        return true
    }

    /// Only Accessibility gates the post, as upstream does. The post-event and Input Monitoring
    /// checks are logged, never enforced: on macOS 27 `CGPreflightPostEventAccess` can report
    /// false while the keystroke is still delivered, and gating on it dropped every paste.
    @MainActor
    static func postCommandV(toPid pid: pid_t) -> Bool {
        let accessibility = Permissions.ensureAccessibility()
        let postEvents = CGPreflightPostEventAccess()
        let listenEvents = CGPreflightListenEventAccess()
        logger.notice(
            """
            Posting ⌘V to pid \(pid, privacy: .public): \
            accessibility=\(accessibility, privacy: .public) postEvents=\(postEvents, privacy: .public) \
            inputMonitoring=\(listenEvents, privacy: .public)
            """)
        guard accessibility else {
            logger.error("Paste skipped: Accessibility is not granted to Tinycast Mini")
            return false
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_V)

        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return false }

        down.flags = .maskCommand
        up.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: tinycastEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: tinycastEventTag)
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
