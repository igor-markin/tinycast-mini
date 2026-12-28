import AppKit
import Carbon.HIToolbox
import OSLog

enum Paster {
    private static let logger = Logger(subsystem: "com.tinycast", category: "Paste")

    /// Stamped on Tinycast Mini's own synthetic keystrokes so its own taps can tell them apart.
    static let tinycastEventTag: Int64 = 0x54494E59

    /// Covers the gap between `activate()` returning and the target app accepting a keystroke.
    private static let activationDelay: TimeInterval = 0.08

    /// Shorter: no activation to wait on, only the pasteboard write reaching the target's process.
    private static let directPostDelay: TimeInterval = 0.05

    enum Delivery {
        case activate
        case inPlace
    }

    @MainActor @discardableResult
    static func paste(
        _ item: ClipboardItem, store: ClipboardStore, into target: NSRunningApplication?
    ) -> Bool {
        guard copy(item, store: store) else { return false }
        pasteContents(into: target)
        return true
    }

    /// Paste only the item's text, so a file arrives as its path and the receiver's style applies.
    @MainActor @discardableResult
    static func pastePlainText(
        _ item: ClipboardItem, store: ClipboardStore, into target: NSRunningApplication?
    ) -> Bool {
        guard let text = item.plainText else { return false }
        pasteString(text, into: target)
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
    static func pasteString(_ text: String, into target: NSRunningApplication?) {
        writeString(text)
        pasteContents(into: target)
    }

    @MainActor
    static func pasteFile(_ url: URL, into target: NSRunningApplication?) {
        PasteboardFiles.write(url, to: .general)
        pasteContents(into: target)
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
        on board: NSPasteboard = .general,
        post: @escaping @MainActor (pid_t) -> Bool = postCommandV,
        completion: (@MainActor (Bool, Int) -> Void)? = nil
    ) {
        let count = board.changeCount
        guard let app, !app.isTerminated else {
            logger.error("Paste skipped: no running app to paste into")
            completion?(false, count)
            return
        }
        let pid = app.processIdentifier
        if delivery == .activate { app.activate() }
        let delay = delivery == .activate ? activationDelay : directPostDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard board.changeCount == count, !app.isTerminated,
                NSRunningApplication(processIdentifier: pid) == app
            else {
                logger.error("Paste skipped: the clipboard or the target app changed")
                completion?(false, count)
                return
            }
            if delivery == .activate, NSWorkspace.shared.frontmostApplication != app {
                logger.error("Paste skipped: the target app did not come to the front")
                completion?(false, count)
                return
            }
            completion?(post(pid), count)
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
