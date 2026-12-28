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

    /// Write the item and paste it into `previousApp`, activating it so ⌘V lands there.
    @MainActor @discardableResult
    static func paste(
        _ item: ClipboardItem, store: ClipboardStore, previousApp: NSRunningApplication?
    ) -> Bool {
        guard write(item, store: store) else { return false }
        store.promote(item)
        previousApp?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
            postCommandV()
        }
        return true
    }

    /// Paste only the item's text, so a file arrives as its path and the receiver's style applies.
    @MainActor @discardableResult
    static func pastePlainText(
        _ item: ClipboardItem, store: ClipboardStore, previousApp: NSRunningApplication?
    ) -> Bool {
        guard let text = item.plainText else { return false }
        pasteString(text, previousApp: previousApp)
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

    /// String counterpart of `paste`, marker-stamped so the text doesn't re-enter history.
    @MainActor
    static func pasteString(_ text: String, previousApp: NSRunningApplication?) {
        writeString(text)
        previousApp?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
            postCommandV()
        }
    }

    @MainActor
    static func pasteFile(_ url: URL, previousApp: NSRunningApplication?) {
        PasteboardFiles.write(url, to: .general)
        previousApp?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
            postCommandV()
        }
    }

    @MainActor
    static func copyString(_ text: String) {
        writeString(text)
    }

    /// String counterpart of `pasteInPlace`; the palette stays frontmost.
    @MainActor
    static func pasteStringInPlace(_ text: String, into app: NSRunningApplication?) {
        writeString(text)
        guard let pid = app?.processIdentifier else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + directPostDelay) {
            postCommandV(toPid: pid)
        }
    }

    @MainActor
    private static func writeString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, ClipboardManager.internalType], owner: nil)
        pb.setString(text, forType: .string)
        pb.setData(Data(), forType: ClipboardManager.internalType)
    }

    /// Paste into `app` without activating or promoting, so the palette and its rows hold still.
    @MainActor @discardableResult
    static func pasteInPlace(
        _ item: ClipboardItem, store: ClipboardStore, into app: NSRunningApplication?
    ) -> Bool {
        guard write(item, store: store) else { return false }
        if let pid = app?.processIdentifier {
            DispatchQueue.main.asyncAfter(deadline: .now() + directPostDelay) {
                postCommandV(toPid: pid)
            }
        }
        return true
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

    /// One ⌘V per run. A copy made meanwhile, or another app coming forward, ends the rest.
    @MainActor
    static func paste(
        _ runs: [ClipboardRun], store: ClipboardStore, into app: NSRunningApplication?,
        activating: Bool
    ) async throws {
        if activating { app?.activate() }
        let pid = app?.processIdentifier
        var lastWrite: Int?
        for run in runs {
            let isFirst = lastWrite == nil
            if let lastWrite, NSPasteboard.general.changeCount != lastWrite { return }
            guard write([run], store: store) else { continue }
            let changeCount = NSPasteboard.general.changeCount
            lastWrite = changeCount
            try await Task.sleep(for: .seconds(activating && isFirst ? activationDelay : directPostDelay))
            guard NSPasteboard.general.changeCount == changeCount else { return }
            if activating {
                guard isFirst || FrontmostApp.current?.processIdentifier == pid else { return }
                postCommandV()
            } else if let pid {
                postCommandV(toPid: pid)
            }
            try await Task.sleep(for: .seconds(PasteSequence.settleInterval))
        }
    }

    @MainActor
    static func postCommandV(toPid pid: pid_t? = nil) {
        postCommand(key: CGKeyCode(kVK_ANSI_V), toPid: pid)
    }

    /// Synthesize ⌘C, for reading a selection an app will not surface over Accessibility.
    @MainActor
    static func postCommandC(toPid pid: pid_t? = nil) {
        postCommand(key: CGKeyCode(kVK_ANSI_C), toPid: pid)
    }

    /// Only Accessibility gates the post, as upstream does. The post-event and Input Monitoring
    /// checks are logged, never enforced: on macOS 27 `CGPreflightPostEventAccess` can report
    /// false while the keystroke is still delivered, and gating on it dropped every paste.
    @MainActor
    private static func postCommand(key: CGKeyCode, toPid pid: pid_t?) {
        let accessibility = Permissions.ensureAccessibility()
        let postEvents = CGPreflightPostEventAccess()
        let listenEvents = CGPreflightListenEventAccess()
        let target = pid.map { "pid " + String($0) } ?? "HID tap"
        logger.notice(
            """
            Posting ⌘ key \(key, privacy: .public) to \(target, privacy: .public): \
            accessibility=\(accessibility, privacy: .public) postEvents=\(postEvents, privacy: .public) \
            inputMonitoring=\(listenEvents, privacy: .public)
            """)
        guard accessibility else {
            logger.error("Paste skipped: Accessibility is not granted to Tinycast Mini")
            return
        }
        let source = CGEventSource(stateID: .combinedSessionState)

        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return }

        down.flags = .maskCommand
        up.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: tinycastEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: tinycastEventTag)

        if let pid {
            down.postToPid(pid)
            up.postToPid(pid)
        } else {
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }
}
