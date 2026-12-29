import AppKit

@MainActor
final class ClipboardCoordinator {
    private let clipboardStore: ClipboardStore
    private let clipboardManager: ClipboardManager
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let palette: PaletteState
    private let windowController: PaletteWindowController
    private let paletteCoordinator: PaletteCoordinator
    /// Dialogs, for the one action here that can't be undone.
    private unowned let core: AppCore
    /// One Copy Text at a time: a newer trigger cancels the helper an older one is waiting on.
    private var textTask: Task<Void, Never>?
    private var pasteSequence: PasteSequence?
    /// The multiple selection going over; a second one waits for it rather than interleaving.
    private var batchTask: Task<Void, Never>?
    private let editRunner: ClipboardEditRunner

    init(
        clipboardStore: ClipboardStore,
        clipboardManager: ClipboardManager,
        settings: AppSettings,
        appIndex: AppIndex,
        palette: PaletteState,
        windowController: PaletteWindowController,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.clipboardStore = clipboardStore
        self.clipboardManager = clipboardManager
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.windowController = windowController
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        editRunner = ClipboardEditRunner(
            store: clipboardStore, palette: palette,
            editText: { [unowned core] in await core.editClipboardText($0) },
            showMessage: { [unowned core] in core.showMessage($0, tone: $1) })
        clipboardStore.onWriteFailure = { [unowned core] in
            core.showMessage(String(localized: "Couldn’t save to clipboard history"), tone: .danger)
        }
    }

    /// Off means the poller stops, the database closes and nothing new is ever recorded.
    func applyEnabled() {
        appIndex.setCommandsVisible([.clipboardHistory, .pasteSequentially], settings.clipboardEnabled)
        guard settings.clipboardEnabled else {
            core.applyClipboardTextSearch()
            clipboardManager.stop()
            if palette.mode == .clipboard { palette.prepare(mode: .launcher) }
            clipboardStore.close()
            return
        }
        clipboardStore.open()
        clipboardStore.maxAge = settings.clipboardRetention.maxAge
        clipboardManager.start()
        core.applyClipboardTextSearch()
        // Deferred off the launch path: the palette fills in behind the SQLite read and prune.
        Task {
            clipboardStore.load()
            reportOpening()
        }
    }

    private func reportOpening() {
        guard settings.clipboardEnabled else { return }
        if !clipboardStore.isOpen {
            core.showMessage(
                String(
                    localized: "Clipboard history couldn’t be opened. New copies last until you quit."),
                tone: .danger)
        } else if clipboardStore.wasRebuilt {
            core.showMessage(
                String(localized: "Clipboard history was damaged and has started over"), tone: .danger)
        }
    }

    func followSearchResults(query: String, previous: [ClipboardItem], current: [ClipboardItem]) {
        guard palette.isVisible, palette.mode == .clipboard,
            palette.query.trimmingCharacters(in: .whitespaces) == query,
            previous.indices.contains(palette.selection)
        else { return }
        let selectedID = previous[palette.selection].id
        if let index = current.firstIndex(where: { $0.id == selectedID }) {
            palette.selection = index
        }
    }

    func applyRetention(_ retention: ClipboardRetention) {
        clipboardStore.maxAge = retention.maxAge
        clipboardStore.enforceLimits()
    }

    /// ↵ runs the configured default and the other chords follow it; false when `chord` has none.
    @discardableResult
    func activate(_ item: ClipboardItem, chord: ClipboardChord = .return) -> Bool {
        guard let action = settings.clipboardDefaultAction.action(for: chord, on: item) else {
            return false
        }
        perform(action, on: item)
        return true
    }

    func perform(_ action: ClipboardDefaultAction, on item: ClipboardItem) {
        switch action {
        case .paste: paste(item)
        case .copy: copyToClipboard(item)
        case .pastePlainText: pasteAsPlainText(item)
        }
    }

    func paste(_ item: ClipboardItem) {
        let target = paletteCoordinator.dismissForPaste()
        // A paste promotes the item, so follow it and keep the moved row highlighted.
        if Paster.paste(item, store: clipboardStore, into: target, completion: reportDelivery) {
            palette.selectClip(item, in: clipboardStore)
        } else {
            reportUnavailable(item)
        }
    }

    /// A file's path stays valid text after the file goes, so this never reports it missing.
    func pasteAsPlainText(_ item: ClipboardItem) {
        let target = paletteCoordinator.dismissForPaste()
        if Paster.pastePlainText(
            item, store: clipboardStore, into: target, completion: reportDelivery)
        {
            palette.selectClip(item, in: clipboardStore)
        }
    }

    func pasteKeepingWindowOpen(_ item: ClipboardItem) {
        guard Paster.write(item, store: clipboardStore) else { return reportUnavailable(item) }
        Paster.pasteContents(
            into: paletteCoordinator.targetApp, delivery: .inPlace, completion: reportDelivery)
    }

    /// A newer copy means the reader has moved on, so only a paste still on the board is reported.
    private func reportDelivery(_ posted: Bool, changeCount: Int) {
        guard !posted, NSPasteboard.general.changeCount == changeCount else { return }
        reportRefusedPaste()
    }

    private func reportRefusedPaste() {
        core.showMessage(
            String(localized: "Couldn’t paste. The item is on the clipboard."), tone: .danger)
    }

    /// `activate(_:chord:)` over a multiple selection, given top to bottom as listed.
    @discardableResult
    func activate(_ items: [ClipboardItem], chord: ClipboardChord = .return) -> Bool {
        guard let action = settings.clipboardDefaultAction.action(for: chord, on: items) else {
            return false
        }
        perform(action, on: items)
        return true
    }

    func perform(_ action: ClipboardDefaultAction, on items: [ClipboardItem]) {
        switch action {
        case .paste: paste(items)
        case .copy: copyToClipboard(items)
        case .pastePlainText: paste(items, asPlainText: true)
        }
    }

    private func paste(_ items: [ClipboardItem], asPlainText: Bool = false) {
        guard batchTask == nil else { return }
        let present = available(items, asPlainText: asPlainText)
        let target = paletteCoordinator.dismissForPaste()
        guard !present.isEmpty else { return }
        startBatch(
            ClipboardRun.runs(of: present, asPlainText: asPlainText), into: target, delivery: .activate)
        promote(present)
    }

    func pasteKeepingWindowOpen(_ items: [ClipboardItem]) {
        guard batchTask == nil else { return }
        let runs = ClipboardRun.runs(of: available(items))
        startBatch(runs, into: paletteCoordinator.targetApp, delivery: .inPlace)
    }

    private func copyToClipboard(_ items: [ClipboardItem]) {
        let present = available(items)
        paletteCoordinator.hidePalette(restoreFocus: false)
        guard Paster.write(ClipboardRun.runs(of: present), store: clipboardStore) else { return }
        promote(present)
    }

    private func startBatch(
        _ runs: [ClipboardRun], into target: NSRunningApplication?, delivery: Paster.Delivery
    ) {
        batchTask = Task {
            defer { batchTask = nil }
            let delivered = try? await Paster.paste(
                runs, store: clipboardStore, into: target, delivery: delivery)
            if delivered == false { reportRefusedPaste() }
        }
    }

    private func promote(_ items: [ClipboardItem]) {
        clipboardStore.promote(items)
        if let first = items.first { palette.selectClip(first, in: clipboardStore) }
    }

    /// The entries still there to hand over; the first one that is gone is reported.
    private func available(_ items: [ClipboardItem], asPlainText: Bool = false) -> [ClipboardItem] {
        let missing = items.filter { item in
            if asPlainText, item.plainText != nil { return false }
            guard let path = item.imagePath ?? item.filePath else { return false }
            return !FileManager.default.fileExists(atPath: path)
        }
        if let first = missing.first { reportUnavailable(first) }
        let missingIDs = Set(missing.map(\.id))
        return items.filter { !missingIDs.contains($0.id) }
    }

    /// Each press pastes the next older entry into the app in front, never promoting it.
    func pasteNextInSequence() {
        let now = Date()
        // Dropped rather than queued, so a held shortcut cannot paste a burst of entries.
        if let pasteSequence, pasteSequence.isSettling(at: now) { return }
        guard let target = paletteCoordinator.targetApp else { return }
        // A copy made just before the press must reach history, or the walk starts one entry late.
        clipboardManager.prepareForTinycastPasteboardMutation()
        var sequence = continuingPasteSequence(at: now)
        while let item = sequence.next(in: clipboardStore.items) {
            if paletteCoordinator.isVisible { paletteCoordinator.hidePalette() }
            // An image or file gone from disk writes nothing, so the press moves on to the next.
            guard Paster.write(item, store: clipboardStore) else { continue }
            sequence.recordPaste(changeCount: NSPasteboard.general.changeCount, at: now)
            pasteSequence = sequence
            Paster.pasteContents(
                into: target, delivery: .inPlace,
                completion: { [weak self] delivered, count in
                    guard let self, !delivered, NSPasteboard.general.changeCount == count else { return }
                    pasteSequence?.retryLastPaste(changeCount: count)
                    reportRefusedPaste()
                })
            return
        }
        core.showMessage(String(localized: "Nothing left to paste"), tone: .neutral)
    }

    /// A copy since the last press, or a long pause, starts the walk over from the newest entry.
    private func continuingPasteSequence(at now: Date) -> PasteSequence {
        let changeCount = NSPasteboard.general.changeCount
        if let pasteSequence, pasteSequence.continues(changeCount: changeCount, at: now) {
            return pasteSequence
        }
        return PasteSequence(history: clipboardStore.items, changeCount: changeCount, now: now)
    }

    /// A palette that just closes explains nothing.
    private func reportUnavailable(_ item: ClipboardItem) {
        switch item.kind {
        case .text: return
        case .image:
            core.showMessage(String(localized: "That image is no longer available."), tone: .danger)
        case .file:
            core.showMessage(String(localized: "That file has moved or been deleted."), tone: .danger)
        }
    }

    func delete(_ items: [ClipboardItem]) {
        for item in items { clipboardStore.remove(item) }
        windowController.quickLook.close()
    }

    /// Both the ⌃⇧X chord and the menu row land here, so neither can skip the confirmation.
    func deleteAllClips() async {
        let message = String(
            localized: """
                Are you sure you want to delete all clipboard history entries? Pinned entries \
                are kept.
                """)
        guard
            await core.confirm(
                title: String(localized: "Delete All Entries"), message: message,
                symbol: PaletteMode.clipboard.systemImage, confirmTitle: String(localized: "Delete All"))
        else { return }
        clearHistory()
        windowController.quickLook.close()
    }

    /// Reachable with the feature off, so what was kept before can still be erased afterwards.
    func clearHistory() {
        clipboardStore.open()
        if !clipboardStore.clearAll() {
            core.showMessage(String(localized: "Couldn’t clear clipboard history"), tone: .danger)
        }
        if !settings.clipboardEnabled { clipboardStore.close() }
    }

    func copyToClipboard(_ item: ClipboardItem) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        if Paster.copy(item, store: clipboardStore) {
            palette.selectClip(item, in: clipboardStore)
        } else {
            reportUnavailable(item)
        }
    }

    /// Unmarked, so a converted colour enters history itself — it is one you meant to keep.
    func copyColor(_ color: ColorValue, as format: ColorFormat) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(format.string(for: color))
    }

    func revealClip(_ item: ClipboardItem) {
        guard let url = clipURL(for: item) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(url)
    }

    func toggleQuickLook(_ item: ClipboardItem) {
        guard let url = clipURL(for: item) else { return }
        // A captured image's file is named by UUID.
        let title = item.kind == .image ? String(localized: "Image") : nil
        windowController.quickLook.toggle(url, title: title)
    }

    /// Nil only for a vanished file or image, which the HUD reports rather than hand over a dead path.
    func dragPayload(for item: ClipboardItem) -> ClipDragPayload? {
        let payload = item.dragPayload
        guard case .file = payload else { return payload }
        return clipURL(for: item).map(ClipDragPayload.file)
    }

    func openClip(_ item: ClipboardItem) {
        guard let url = clipURL(for: item) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(url)
    }

    /// Unmarked, so the path enters history like any other copy the reader meant to make.
    func copyClipPath(_ item: ClipboardItem) {
        guard let path = item.filePath else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(path)
        core.showMessage(String(localized: "Copied path"))
    }

    func copyImageText(_ item: ClipboardItem) {
        guard let path = item.imagePath ?? item.filePath else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        core.showProgress(String(localized: "Reading text…"))
        let changeCount = NSPasteboard.general.changeCount
        textTask?.cancel()
        textTask = Task {
            do {
                // A stat on an unmounted or network volume can stall, so it stays off-main.
                let exists = await Task.detached { FileManager.default.fileExists(atPath: path) }.value
                try Task.checkCancellation()
                guard exists else { return reportUnavailable(item) }
                let text = try await ClipboardTextWorker.extract(item)
                guard !text.isEmpty else {
                    return core.showMessage(String(localized: "No text found"), tone: .neutral)
                }
                guard NSPasteboard.general.changeCount == changeCount else {
                    return core.showMessage(
                        String(localized: "Clipboard changed, text not copied"), tone: .neutral)
                }
                Paster.copyPlainText(text)
                core.showMessage(String(localized: "Copied text"))
            } catch is CancellationError {
            } catch {
                core.showMessage(String(localized: "Couldn’t read the text"), tone: .danger)
            }
        }
    }

    /// Nil once the file is gone, so every action reports rather than silently no-opping.
    private func clipURL(for item: ClipboardItem) -> URL? {
        let url = clipboardStore.imageURL(for: item) ?? clipboardStore.fileURL(for: item)
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            reportUnavailable(item)
            return nil
        }
        return url
    }

    func editClip(_ item: ClipboardItem) async {
        await editRunner.edit(item)
    }

    /// Pin or unpin an entry; the selection and scroll follow the row as it moves.
    func togglePinnedClip(_ item: ClipboardItem) {
        clipboardStore.togglePinned(item)
        palette.selectClip(item, in: clipboardStore)
        palette.followToken = UUID()
    }

    /// The highlight follows the row, so repeated moves keep acting on the same entry.
    func movePinnedClip(_ item: ClipboardItem, up: Bool) {
        clipboardStore.movePinned(item, up: up)
        palette.selectClip(item, in: clipboardStore)
        palette.followToken = UUID()
    }
}

extension PaletteState {
    /// Select `item`'s row as currently filtered; a moved row isn't always index 0.
    func selectClip(_ item: ClipboardItem, in store: ClipboardStore) {
        selection = store.rowIndex(of: item, in: query, filter: clipboardFilter) ?? 0
    }
}
