import SwiftUI

struct ClipboardScreen: PaletteScreen {
    let store: ClipboardStore
    let core: AppCore
    let vm: PaletteState

    private var metrics: InterfaceMetrics { core.settings.interfaceSize.metrics }
    let openActions: () -> Void
    let scrollToFollow: () -> Void

    var rows: [ClipboardItem] { store.search(vm.query, filter: vm.clipboardFilter) }

    var landingSelection: Int { store.landingIndex(in: vm.query, filter: vm.clipboardFilter) }

    var allowsRangeSelection: Bool { true }

    /// The highlighted rows top to bottom when ⇧ took in more than one; nil otherwise.
    private var multipleSelection: [ClipboardItem]? {
        let rows = rows
        guard let range = vm.selectedRange(count: rows.count), range.count > 1 else { return nil }
        return Array(rows[range])
    }

    var primaryActionTitle: String {
        let defaultAction = core.settings.clipboardDefaultAction
        if let items = multipleSelection {
            let action = defaultAction.action(for: .return, on: items) ?? defaultAction
            return "\(action.title(pastingInto: vm.pasteTarget)) (\(items.count))"
        }
        let action = item(at: vm.selection).flatMap { defaultAction.action(for: .return, on: $0) }
        return (action ?? defaultAction).title(pastingInto: vm.pasteTarget)
    }

    /// ⌥⌘↑ / ⌥⌘↓ on a pinned row, matching Favorites; false when the row can't move that way.
    func movePin(_ delta: Int, at selection: Int) -> Bool {
        let up = delta < 0
        guard multipleSelection == nil, let item = item(at: selection), store.canMovePinned(item, up: up) else { return false }
        core.clipboardCoordinator.movePinnedClip(item, up: up)
        return true
    }

    private func item(at selection: Int) -> ClipboardItem? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        if let items = multipleSelection {
            return ClipboardActionsMenu.content(
                items: items, core: core, target: vm.pasteTarget, onDelete: { delete(at: selection) })
        }
        guard let item = item(at: selection) else { return nil }
        return ClipboardActionsMenu.content(item: item, core: core, target: vm.pasteTarget)
    }

    func activate(at selection: Int) {
        if let items = multipleSelection {
            core.clipboardCoordinator.activate(items)
            return
        }
        guard let item = item(at: selection) else { return }
        core.clipboardCoordinator.activate(item)
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .commandDelete, .delete:
            delete(at: selection)
            return true
        case .deleteAll:
            deleteAll()
            return true
        case .favoriteSlot(let index): return activatePinned(at: index)
        // The rest act on one entry, so a multiple selection has no answer to them.
        case _ where multipleSelection != nil: return false
        case .pin: return pin(at: selection)
        case .copyText:
            guard let item = item(at: selection), item.offersTextExtraction else { return false }
            core.clipboardCoordinator.copyImageText(item)
            return true
        case .showInFinder:
            guard let item = item(at: selection), item.kind != .text else { return false }
            core.clipboardCoordinator.revealClip(item)
            return true
        case .quickLook:
            guard let item = item(at: selection), item.offersQuickLook else { return false }
            core.clipboardCoordinator.toggleQuickLook(item)
            return true
        case .edit:
            guard let item = item(at: selection), item.kind == .text else { return false }
            Task { await core.clipboardCoordinator.editClip(item) }
            return true
        default: return false
        }
    }

    private func activatePinned(at index: Int) -> Bool {
        guard let item = store.pinnedItem(at: index, in: vm.query, filter: vm.clipboardFilter) else {
            return false
        }
        core.clipboardCoordinator.activate(item)
        return true
    }

    /// ⌘↵ — the action ↵ is not set to.
    func secondary(at selection: Int) -> Bool {
        if let items = multipleSelection {
            return core.clipboardCoordinator.activate(items, chord: .command)
        }
        guard let item = item(at: selection) else { return false }
        return core.clipboardCoordinator.activate(item, chord: .command)
    }

    /// ⌃⌘↵ — Paste as Plain Text, or Paste while that is the default.
    func tertiary(at selection: Int) -> Bool {
        if let items = multipleSelection {
            return core.clipboardCoordinator.activate(items, chord: .controlCommand)
        }
        guard let item = item(at: selection) else { return false }
        return core.clipboardCoordinator.activate(item, chord: .controlCommand)
    }

    /// ⌥↵ — the palette stays up, so a run of entries goes over without re-summoning it.
    func pasteKeepingWindowOpen(at selection: Int) -> Bool {
        if let items = multipleSelection {
            core.clipboardCoordinator.pasteKeepingWindowOpen(items)
            return true
        }
        guard let item = item(at: selection) else { return false }
        core.clipboardCoordinator.pasteKeepingWindowOpen(item)
        return true
    }

    private func pin(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        core.clipboardCoordinator.togglePinnedClip(item)
        return true
    }

    /// ⌘⌫ / ⌃X — the screen owns the chord whether or not a row sits under the selection.
    private func delete(at selection: Int) {
        let rows = rows
        guard let range = vm.selectedRange(count: rows.count) else { return }
        core.clipboardCoordinator.delete(Array(rows[range]))
        vm.selection = range.lowerBound
    }

    private func select(_ item: ClipboardItem) {
        let rows = rows
        let index = rows.firstIndex(of: item) ?? 0
        guard NSEvent.modifierFlags.contains(.shift) else {
            vm.selection = index
            return
        }
        vm.extendSelection(from: min(max(vm.selection, 0), max(rows.count - 1, 0)), to: index)
    }

    /// A right click inside the highlight keeps it, so the menu acts on every row it covers.
    private func showActions(for item: ClipboardItem) {
        let rows = rows
        if let index = rows.firstIndex(of: item),
            vm.selectedRange(count: rows.count)?.contains(index) != true
        {
            vm.selection = index
        }
        openActions()
    }

    /// ⌃⇧X — mirrors the Actions row, confirmation included; pinned entries go with the rest.
    private func deleteAll() {
        Task { await core.clipboardCoordinator.deleteAllClips() }
    }

    /// Follow a row the store moved; with a query typed the highlight stays put.
    private func follow(from old: ClipFollowKey, to new: ClipFollowKey) {
        // A nil `old.id` is the first load landing, not a row that moved.
        guard old.id != nil else {
            vm.selection = landingSelection
            return
        }
        let rows = rows
        if vm.query.trimmingCharacters(in: .whitespaces).isEmpty, old.id != new.id, let id = new.id,
            let index = rows.firstIndex(where: { $0.id == id })
        {
            vm.selection = index
        }
        scrollToFollow()
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            content(selection: selection, scroll: scroll)
                .onChange(of: ClipFollowKey(id: store.items.first?.id, token: vm.followToken)) { old, new in
                    follow(from: old, to: new)
                }
        )
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        let rows = rows
        // Empty history: centre one message across the panel, not in the list column.
        if rows.isEmpty {
            // Names the filter, so one hiding every entry doesn't read as an empty history.
            EmptyResults(text: vm.clipboardFilter.emptyMessage)
        } else {
            let selected = item(at: selection)
            let highlighted = multipleSelection ?? selected.map { [$0] } ?? []
            HStack(spacing: 0) {
                ClipboardList(
                    results: rows,
                    selectedID: selected?.id,
                    highlightedIDs: Set(highlighted.map(\.id)),
                    scroll: scroll,
                    onSelect: select,
                    onActivate: { activate(at: vm.selection) },
                    onActions: showActions(for:),
                    onDragPayload: { core.clipboardCoordinator.dragPayload(for: $0) },
                    onDropped: { core.paletteCoordinator.dragLanded() }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: 1)
                ClipboardPreview(item: selected)
            }
        }
    }
}

/// Change key for the follow-the-moved-row handler, read from the store, not the results.
private struct ClipFollowKey: Equatable {
    let id: ClipboardItem.ID?
    let token: UUID
}

@MainActor
enum ClipboardActionsMenu {
    static func content(item: ClipboardItem, core: AppCore, target: PasteTarget?) -> PopoverMenuContent {
        let defaultAction = core.settings.clipboardDefaultAction
        // Chord order puts the default first, beside the ↵ it answers.
        var items: [PopoverMenuItem] = ClipboardChord.allCases.compactMap { chord in
            defaultAction.action(for: chord, on: item).map { action in
                PopoverMenuItem(
                    title: action.title(pastingInto: target), icon: icon(for: action, target: target),
                    shortcut: chord.label
                ) {
                    core.clipboardCoordinator.perform(action, on: item)
                }
            }
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Paste and Keep Window Open"),
                icon: .paste(target, fallback: "macwindow"),
                shortcut: "⌥↵"
            ) {
                core.clipboardCoordinator.pasteKeepingWindowOpen(item)
            })
        if item.kind == .text {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Edit Entry"), systemImage: "pencil", startsSection: true,
                    shortcut: "⌘E"
                ) {
                    Task { await core.clipboardCoordinator.editClip(item) }
                })
        }
        items.append(
            PopoverMenuItem(
                title: item.isPinned ? String(localized: "Unpin Entry") : String(localized: "Pin Entry"),
                systemImage: item.isPinned ? "pin.slash" : "pin", startsSection: item.kind != .text,
                shortcut: "⌘."
            ) {
                core.clipboardCoordinator.togglePinnedClip(item)
            })
        if core.clipboardStore.canMovePinned(item, up: true) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Move Up"), systemImage: "arrow.up", shortcut: "⌥⌘↑"
                ) {
                    core.clipboardCoordinator.movePinnedClip(item, up: true)
                })
        }
        if core.clipboardStore.canMovePinned(item, up: false) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Move Down"), systemImage: "arrow.down", shortcut: "⌥⌘↓"
                ) {
                    core.clipboardCoordinator.movePinnedClip(item, up: false)
                })
        }
        if item.offersTextExtraction {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Text"), systemImage: "doc.text.viewfinder",
                    shortcut: "⇧⌘T"
                ) {
                    core.clipboardCoordinator.copyImageText(item)
                })
        }
        if item.kind != .text {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "⌘F"
                ) {
                    core.clipboardCoordinator.revealClip(item)
                })
        }
        if item.offersQuickLook {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Quick Look"), systemImage: "eye", shortcut: "⌘Y"
                ) {
                    core.clipboardCoordinator.toggleQuickLook(item)
                })
        }
        if item.kind == .file {
            items.append(
                PopoverMenuItem(title: String(localized: "Open"), systemImage: "arrow.up.forward.app") {
                    core.clipboardCoordinator.openClip(item)
                })
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Path"), systemImage: "doc.on.clipboard") {
                    core.clipboardCoordinator.copyClipPath(item)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Delete Entry"), systemImage: "trash", startsSection: true,
                shortcut: "⌃X", isDestructive: true
            ) {
                core.clipboardCoordinator.delete([item])
            })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Delete All Entries"), systemImage: "trash", shortcut: "⌃⇧X",
                isDestructive: true
            ) {
                Task { await core.clipboardCoordinator.deleteAllClips() }
            })
        return PopoverMenuContent(header: headerText(item), items: items)
    }

    /// What a multiple selection offers; the rows that act on one entry stay out.
    static func content(
        items: [ClipboardItem], core: AppCore, target: PasteTarget?, onDelete: @escaping () -> Void
    ) -> PopoverMenuContent {
        let defaultAction = core.settings.clipboardDefaultAction
        var rows: [PopoverMenuItem] = ClipboardChord.allCases.compactMap { chord in
            defaultAction.action(for: chord, on: items).map { action in
                PopoverMenuItem(
                    title: action.title(pastingInto: target), icon: icon(for: action, target: target),
                    shortcut: chord.label
                ) {
                    core.clipboardCoordinator.perform(action, on: items)
                }
            }
        }
        rows.append(
            PopoverMenuItem(
                title: String(localized: "Paste and Keep Window Open"),
                icon: .paste(target, fallback: "macwindow"),
                shortcut: "⌥↵"
            ) {
                core.clipboardCoordinator.pasteKeepingWindowOpen(items)
            })
        rows.append(
            PopoverMenuItem(
                title: String(localized: "Delete Selected Entries"), systemImage: "trash",
                startsSection: true, shortcut: "⌃X", isDestructive: true, action: onDelete))
        return PopoverMenuContent(
            header: String(localized: "Selected: \(items.count)"), items: rows)
    }

    private static func icon(
        for action: ClipboardDefaultAction, target: PasteTarget?
    ) -> PopoverMenuIcon {
        switch action {
        case .paste: .paste(target, fallback: "doc.on.clipboard")
        case .copy: .symbol("doc.on.doc")
        case .pastePlainText: .paste(target, fallback: "doc.plaintext")
        }
    }

    private static func headerText(_ item: ClipboardItem) -> String {
        switch item.kind {
        case .text:
            // Collapse whitespace so a multi-line copy stays a clean one-line title.
            let oneLine = (item.text ?? "").split(whereSeparator: \.isWhitespace).joined(
                separator: " ")
            return String(oneLine.prefix(40))
        case .image: return String(localized: "Image")
        case .file: return (item.filePath as NSString?)?.lastPathComponent ?? String(localized: "File")
        }
    }
}

extension ClipboardDefaultAction {
    func title(pastingInto target: PasteTarget?) -> String {
        guard let target else { return title }
        switch self {
        case .paste: return String(localized: "Paste to \(target.name)")
        case .copy: return title
        case .pastePlainText: return String(localized: "Paste as Plain Text to \(target.name)")
        }
    }
}
