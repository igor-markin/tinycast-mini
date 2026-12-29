import AppKit

/// Owns launcher activation: the one funnel from a palette row to whatever the entry's kind runs.
@MainActor
final class LauncherCoordinator {
    private let ranking: LauncherRankingStore
    private let windowController: PaletteWindowController
    private let paletteCoordinator: PaletteCoordinator
    private let settingsCoordinator: SettingsCoordinator
    private let fileSearchCoordinator: FileSearchCoordinator
    private unowned let core: AppCore

    init(
        ranking: LauncherRankingStore,
        windowController: PaletteWindowController,
        paletteCoordinator: PaletteCoordinator,
        settingsCoordinator: SettingsCoordinator,
        fileSearchCoordinator: FileSearchCoordinator,
        core: AppCore
    ) {
        self.ranking = ranking
        self.windowController = windowController
        self.paletteCoordinator = paletteCoordinator
        self.settingsCoordinator = settingsCoordinator
        self.fileSearchCoordinator = fileSearchCoordinator
        self.core = core
    }

    // MARK: - Activation

    func launch(_ app: AppEntry, searchQuery: String? = nil) {
        // A category word is no search for the row: learning it would rank the row under "s".
        let term = searchQuery.flatMap {
            AppEntry.Kind.matching(by: LauncherOrder.CategoryQuery($0)).contains(app.kind) ? nil : $0
        }
        // Commands dispatch before the palette hides: mode-switching commands keep it open.
        if app.kind == .command {
            guard let id = CommandCatalog.command(for: app) else { return }
            // The visit can move this row before the user comes back to the launcher.
            core.palette.launchingEntryID = app.id
            defer { core.palette.launchingEntryID = nil }
            ranking.visit(itemKey: app.preferenceKey, query: term)
            runCommand(id)
            return
        }
        paletteCoordinator.hidePalette(restoreFocus: false)
        switch app.kind {
        case .application:
            Task {
                do {
                    try await AppLauncher.launch(app.url)
                    ranking.visit(itemKey: app.preferenceKey, query: term)
                } catch {
                    await reportFailedLaunch(of: app, error)
                }
            }
        case .systemSettings:
            guard let bundleID = app.bundleID else { return }
            guard AppLauncher.openSettingsPane(bundleID: bundleID) else {
                Task { await reportFailedLaunch(of: app, CocoaError(.fileNoSuchFile)) }
                return
            }
            ranking.visit(itemKey: app.preferenceKey, query: term)
        case .command:
            break  // handled above
        }
    }

    /// Refusing macOS's own question about an app is an answer, not a failure.
    private func reportFailedLaunch(of app: AppEntry, _ error: any Error) async {
        guard (error as? CocoaError)?.code != .userCancelled else { return }
        await core.showNotice(
            title: String(localized: "Couldn’t Open \(app.name)"), message: error.localizedDescription,
            symbol: "app.dashed", tone: .danger)
    }

    /// The one funnel a built-in command runs through, from a palette row or its global shortcut.
    func runCommand(_ id: CommandID) {
        switch id {
        case .clipboardHistory:
            paletteCoordinator.togglePalette(mode: .clipboard)
        case .pasteSequentially:
            core.clipboardCoordinator.pasteNextInSequence()
        case .searchFiles:
            fileSearchCoordinator.show()
        case .settings:
            dismissPalette()
            settingsCoordinator.showSettings()
        case .about:
            dismissPalette()
            settingsCoordinator.showAbout()
        case .quit:
            NSApp.terminate(nil)
        }
    }

    /// A shortcut runs these with nothing open, where a plain hide would still reset palette state.
    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
    }

    // MARK: - Row actions

    func resetRanking(for app: AppEntry) {
        ranking.reset(itemKey: app.preferenceKey)
    }

    func showInFinder(_ app: AppEntry) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(app.url)
    }

    /// Focus is never handed back: the relaunch takes it, or the app that refused has it.
    func restart(_ app: AppEntry) {
        guard app.kind == .application, let bundleID = app.bundleID else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        Task {
            do {
                try await AppLauncher.restart(bundleID: bundleID, url: app.url)
            } catch {
                await reportFailedLaunch(of: app, error)
            }
        }
    }

    /// Quits the app behind an entry; a no-op (palette stays put) when it isn't running.
    func quit(_ app: AppEntry, force: Bool = false) {
        guard app.kind == .application, let bundleID = app.bundleID else { return }
        // Nothing here takes focus, so hand it back unless that app is on its way out.
        let quittingPreviousApp =
            windowController.previousApp?.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path
            == app.id
        guard AppLauncher.quit(bundleID: bundleID, url: app.url, force: force) else { return }
        paletteCoordinator.hidePalette(restoreFocus: !quittingPreviousApp)
    }
}
