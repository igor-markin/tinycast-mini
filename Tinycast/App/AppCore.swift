import AppKit

/// Single owner of every long-lived manager. Wired up once from the app delegate.
@MainActor
@Observable
final class AppCore {
    static let shared = AppCore()

    let launcherRanking: LauncherRankingStore
    let appIndex: AppIndex
    let clipboardStore = ClipboardStore(opensDatabase: ProcessRole.current == .main)
    @ObservationIgnored private var clipboardTextIndexer: ClipboardTextIndexer?
    let clipboardManager: ClipboardManager
    let hotKeys = HotKeyManager()
    @ObservationIgnored private(set) lazy var hyperKey = HyperKeyManager(
        settings: settings, hotKeys: hotKeys)
    let inputSourceSwitcher = InputSourceSwitcher()
    let settings: AppSettings
    /// Mirrors settings into settings.json; nil while the Backup pane's switch is off.
    @ObservationIgnored private var settingsFile: SettingsFileRepository?
    @ObservationIgnored private(set) lazy var settingsBindings = makeSettingsBindings()
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?
    @ObservationIgnored private let iconStyle = IconStyleMonitor()
    let favorites = FavoritesStore()
    let visibility = VisibilityStore()
    let aliases = AliasStore()
    let regionNumberFormat = RegionNumberFormatMonitor()
    let emojiIndex = EmojiIndex()
    let frequentEmoji = FrequentEmojiStore()
    let pinnedEmoji = PinnedEmojiStore()
    let runningApps = RunningAppsMonitor()
    let palette = PaletteState()
    let fileIndexer = FileIndexer()
    @ObservationIgnored private(set) lazy var fileSearch = FileSearchSession(index: fileIndexer.index)
    let activationPolicy = ActivationPolicy()
    let uninstall = UninstallSession()

    /// Settings' own process only: its line to the main app, which panes read and ask through.
    @ObservationIgnored private(set) var mainApp: MainAppLink?

    @ObservationIgnored private(set) lazy var paletteCoordinator = PaletteCoordinator(
        palette: palette, settings: settings, appIndex: appIndex, fileSearch: fileSearch,
        windowController: windowController)
    /// Its own window and lifecycle: neither coordinator shows or closes the other's surface.
    @ObservationIgnored private(set) lazy var settingsCoordinator = SettingsCoordinator(core: self)
    @ObservationIgnored private(set) lazy var onboardingCoordinator = OnboardingCoordinator(
        core: self)
    @ObservationIgnored private(set) lazy var uninstallCoordinator = UninstallCoordinator(
        session: uninstall, palette: palette, paletteCoordinator: paletteCoordinator,
        appIndex: appIndex, runningApps: runningApps, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        operation: UninstallOperation(
            confirm: { [unowned self] title, message in
                await self.confirm(
                    title: title, message: message, symbol: "trash",
                    confirmTitle: String(localized: "Move to Trash"))
            },
            quit: AppLauncher.quitAwaitingExit,
            moveToTrash: UninstallRunner.moveToTrash,
            showNotice: { [unowned self] title, message in
                await self.showNotice(title: title, message: message, symbol: "trash", tone: .danger)
            },
            showMessage: { [unowned self] in self.showMessage($0) }),
        core: self)
    @ObservationIgnored private(set) lazy var launcherCoordinator = LauncherCoordinator(
        ranking: launcherRanking, windowController: windowController,
        paletteCoordinator: paletteCoordinator,
        settingsCoordinator: settingsCoordinator,
        fileSearchCoordinator: fileSearchCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var clipboardCoordinator = ClipboardCoordinator(
        clipboardStore: clipboardStore, clipboardManager: clipboardManager, settings: settings,
        appIndex: appIndex, palette: palette, windowController: windowController,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var emojiCoordinator = EmojiCoordinator(
        frequentEmoji: frequentEmoji, settings: settings, windowController: windowController,
        paletteCoordinator: paletteCoordinator)
    @ObservationIgnored private(set) lazy var calculatorCoordinator = CalculatorCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var fileSearchCoordinator = FileSearchCoordinator(
        settings: settings, appIndex: appIndex, session: fileSearch, indexer: fileIndexer,
        palette: palette, paletteCoordinator: paletteCoordinator,
        windowController: windowController, core: self)
    @ObservationIgnored private(set) lazy var deepLinkCoordinator = DeepLinkCoordinator(
        scheme: AppURLScheme.current, settings: settings, hotKeys: hotKeys,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)

    @ObservationIgnored private lazy var windowController = PaletteWindowController(core: self)
    /// Every pill shares this panel, so a later one replaces the earlier rather than stacking.
    @ObservationIgnored private lazy var pillPresenter = HUDPresenter(
        anchor: .edgeInset(Theme.Size.hudEdgeOffset), dwell: Theme.Duration.messageHUD,
        screen: { [settings] in settings.openOnCursorScreen ? .underCursor : .primary })
    @ObservationIgnored private lazy var messageHUD = MessageHUDController(
        settings: settings, presenter: pillPresenter)
    private(set) var isShowingDialog = false
    /// A link that launched the app can arrive before `start` wires anything; it waits, then runs.
    @ObservationIgnored private var pendingURLs: [URL]? = []
    var isDimmingPaletteForDialog: Bool { isShowingDialog && windowController.isVisible }
    @ObservationIgnored private lazy var dialogs = DialogController(
        settings: settings,
        onPresentationChanged: { [weak self] isPresenting in
            guard let self else { return }
            isShowingDialog = isPresenting
        })
    private let healthTicker = HealthTicker()
    /// Resolved once by AppKit, so it is what this process shows until it relaunches.
    private let launchLocalization = Bundle.main.preferredLocalizations.first
    private var relaunchRequested = false

    private init() {
        let launcherRanking = LauncherRankingStore()
        let settings = AppSettings()
        self.launcherRanking = launcherRanking
        self.settings = settings
        appIndex = AppIndex(ranking: launcherRanking, aliases: aliases)
        clipboardManager = ClipboardManager(store: clipboardStore, settings: settings)
    }

    func start(launchedByUser: Bool) {
        Signposts.interval("AppCore.start") {
            NSApp.setActivationPolicy(.accessory)
            load()
            hotKeys.load()
            pinnedEmoji.onPersistenceFailure = { [weak self] in
                self?.showMessage(String(localized: "Couldn't save Emoji & Symbols pins"), tone: .danger)
            }

            clipboardCoordinator.applyEnabled()
            fileSearchCoordinator.applyEnabled()
            fileSearchCoordinator.applyPolicy()
            Task { await emojiIndex.load(languages: SystemLanguages.preferred) }

            hyperKey.healthTicker = healthTicker
            hotKeys.modifierTapMonitor.healthTicker = healthTicker

            hotKeys.onTogglePalette = { [weak self] in self?.paletteCoordinator.togglePalette() }
            hotKeys.onRunCommand = { [weak self] id in self?.launcherCoordinator.runCommand(id) }
            appIndex.onScan = { [weak self] in
                guard let self else { return }
                hotKeys.removeAppBindings(where: appIndex.isUninstalled)
                // After the first scan, so the file's apps and panes have entries to match.
                if settings.settingsFileEnabled, settingsFile == nil {
                    startSettingsFile(importing: true)
                } else {
                    let issues = settingsBindings.launcher.applyInstalled()
                    if settingsFile != nil { reportSettingsFileIssues(issues) }
                }
            }
            hotKeys.allowsAction = { [weak self] in self?.allowsHotKeyAction($0) ?? false }
            hotKeys.activate()
            trackHotKeyAllowance()
            // After `hotKeys.start`: Secure Input equivalents are built from the loaded bindings.
            hyperKey.onProblem = { [weak self] in self?.showMessage($0, tone: .danger) }
            hyperKey.start()

            observeFeatureSwitches()

            if !OnboardingState.hasOnboarded {
                onboardingCoordinator.showOnboarding()
            } else if launchedByUser {
                paletteCoordinator.showPalette(mode: .launcher)
            }
        }
        openPendingURLs()
    }

    /// Settings' own process: the main app's state, loaded and kept in step, no engine started.
    func startSettings() {
        guard let link = ProcessLink<SettingsWire.ToMainApp, SettingsWire.ToSettings>.standardIO()
        else { return terminate() }
        load()
        let mainApp = MainAppLink(link: link, mirror: makeSharedStateMirror, core: self)
        self.mainApp = mainApp
        hotKeys.onBindingEdit = { [weak mainApp] action, binding in
            mainApp?.send(.setShortcut(action, binding))
        }
        hotKeys.reloadBindings()
        mainApp.start()
    }

    /// Both roles: preferences applied and stores loaded; nothing here registers, taps or polls.
    private func load() {
        // Shorten AppKit's ~2–3s tooltip delay; registration domain, so a user default wins.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 250])
        applyAppearance()
        applyMotion()
        applyIconStyle()
        observeEffectiveAppearance()
        appIndex.start(settings: settings)
        Task { await appIndex.refresh() }
        hotKeys.displayName = { [weak self] action in self?.hotKeyDisplayName(for: action) }
        KeyShortcut.displayedHyperChord = { [settings] in
            guard settings.hyperKey != .none else { return nil }
            return KeyShortcut.hyperChord(includesShift: settings.hyperKeyIncludesShift)
        }
        observeSharedSettings()
    }

    private func openPendingURLs() {
        let waiting = pendingURLs ?? []
        pendingURLs = nil
        waiting.forEach(handleOpenURL)
    }

    func handleReopen() {
        if settingsCoordinator.focusExisting() { return }
        if onboardingCoordinator.focusExisting() { return }
        paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
    }

    func handleOpenURL(_ url: URL) {
        if pendingURLs != nil {
            pendingURLs?.append(url)
            return
        }
        guard deepLinkCoordinator.handles(url) else { return }
        deepLinkCoordinator.open(url)
    }

    func allowsHotKeyAction(_ action: HotKeyAction) -> Bool {
        guard visibility.allowsHotKey(action) else { return false }
        // A disabled feature drops its commands from the launcher; their shortcuts go too.
        switch action {
        case .command(let id): return appIndex.isCommandEnabled(id)
        case .togglePalette, .app, .settingsPane: return true
        }
    }

    /// The store-backed half of the conflict message; `HotKeyManager` names the catalogs itself.
    private func hotKeyDisplayName(for action: HotKeyAction) -> String? {
        switch action {
        case .app(let bundleID):
            return appIndex.apps.first { $0.kind == .application && $0.bundleID == bundleID }?.name
        case .settingsPane(let bundleID):
            return appIndex.apps.first { $0.kind == .systemSettings && $0.bundleID == bundleID }?
                .name
        case .togglePalette, .command:
            return nil
        }
    }

    /// Idempotent: both switches are tracked, and either one flipping re-runs the whole decision.
    func applyClipboardTextSearch() {
        guard settings.clipboardEnabled, settings.clipboardTextSearchEnabled else {
            clipboardStore.onItemsChanged = nil
            clipboardStore.onSearchResultsChanged = nil
            clipboardStore.setTextSearchEnabled(false)
            clipboardTextIndexer?.stop()
            return
        }
        guard clipboardStore.setTextSearchEnabled(true) else {
            showMessage(
                String(localized: "Couldn't enable text recognition for clipboard history."),
                tone: .danger)
            return
        }
        clipboardStore.setTextSearchActive(palette.isVisible)
        // Kept across a disable: the indexer reschedules itself once a cancelled run winds down.
        let indexer =
            clipboardTextIndexer
            ?? ClipboardTextIndexer(store: clipboardStore, canRun: { ClipboardTextIndexer.isSystemIdle })
        clipboardTextIndexer = indexer
        clipboardStore.onItemsChanged = { [weak indexer] in indexer?.schedule() }
        clipboardStore.onSearchResultsChanged = { [weak self] query, previous, current in
            self?.clipboardCoordinator.followSearchResults(query: query, previous: previous, current: current)
        }
        indexer.start()
    }

    func relaunch() {
        guard !relaunchRequested else { return }
        relaunchRequested = true
        terminate()
    }

    /// AppKit's termination loop must start outside a Swift task or dispatch callback.
    func terminate() {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    func prepareForTermination() {
        settingsFile?.flush()
        clipboardTextIndexer?.stop()
        // Caps Lock first: its remap is the one teardown that outlives the process.
        hyperKey.prepareForTermination()
        inputSourceSwitcher.endSession()
        if relaunchRequested { RelaunchRunner.relaunchAfterExit(Bundle.main.bundleURL) }
    }

    // MARK: - Feature switches

    /// Both roles: what a shown surface or a recorder's conflict check reads.
    private func observeSharedSettings() {
        track({ _ = $0.appearance }, reproject: { $0.applyAppearance() })
        track({ _ = $0.animationsEnabled }, reproject: { $0.applyMotion() })
        track({ _ = $0.iconStyle }, reproject: { $0.applyIconStyle() })
    }

    private func observeFeatureSwitches() {
        track(
            { _ = $0.clipboardEnabled }, reproject: { $0.clipboardCoordinator.applyEnabled() })
        track(
            { _ = $0.clipboardTextSearchEnabled }, reproject: { $0.applyClipboardTextSearch() })
        track({ _ = $0.fileSearchEnabled }, reproject: { $0.fileSearchCoordinator.applyEnabled() })
        track(
            { _ = $0.fileSearchShowInLauncher },
            reproject: { $0.fileSearchCoordinator.applyLauncherFiles() })
        track(
            {
                _ = $0.fileSearchScopes
                _ = $0.fileSearchIncludesHiddenFiles
                _ = $0.fileSearchIgnorePatterns
                _ = $0.fileSearchRemovedDefaultPatterns
            }, reproject: { $0.fileSearchCoordinator.applyPolicy() })
        // Not a feature switch, but the same re-projection: a combo has the chord's ⇧ bit baked in.
        track({ _ = $0.hyperKeyIncludesShift }, reproject: { $0.applyHyperChord() })
        track({ _ = $0.language }, reproject: { $0.offerLanguageRelaunch() })
        track({ _ = $0.interfaceSize }, reproject: { $0.windowController.applyInterfaceSize() })
        // Settings panes did these on change; settings.json can change them with no pane open.
        track(
            { _ = $0.clipboardRetention },
            reproject: { $0.clipboardCoordinator.applyRetention($0.settings.clipboardRetention) })
    }

    /// `.system` resolves to `nil`, so AppKit follows macOS with nothing polling.
    private func applyAppearance() {
        NSApp.appearance = settings.appearance.nsAppearance
    }

    /// A built panel keeps the behaviour it was made with, so the live ones are re-pointed.
    private func applyMotion() {
        Motion.isEnabled = settings.animationsEnabled
        for case let panel as any AnimatedPanel in NSApp.windows {
            panel.followMotion()
        }
    }

    private func applyIconStyle() {
        IconCache.style.tilesFollowSystem = settings.iconStyle == .system
    }

    private var isLanguagePending: Bool { settings.language.rawValue != launchLocalization }

    private func offerLanguageRelaunch() {
        guard isLanguagePending else { return }
        Task {
            guard
                await confirm(
                    title: String(localized: "Relaunch Tinycast Mini?"),
                    message: String(localized: "The new language applies after Tinycast Mini relaunches."),
                    symbol: "globe", confirmTitle: String(localized: "Relaunch"), tone: .neutral,
                    confirmRole: .standard, dismissTitle: String(localized: "Later")),
                isLanguagePending
            else { return }
            relaunch()
        }
    }

    /// IconCache is told here, not from `applyAppearance()`, which never fires under `.system`.
    private func observeEffectiveAppearance() {
        // Synchronous on main, so no row can cache a tile under the outgoing appearance's key.
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial]) { app, _ in
            MainActor.assumeIsolated { IconCache.setDarkSurface(app.effectiveAppearance.isDark) }
        }
    }

    private func track(
        _ reads: @escaping @Sendable @MainActor (AppSettings) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        track(settings, reads, reproject: reproject)
    }

    /// Fires synchronously on main before the write lands, so the task re-arms and re-reads.
    private func track<Store: AnyObject & Sendable>(
        _ store: Store,
        _ reads: @escaping @Sendable @MainActor (Store) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        withObservationTracking {
            reads(store)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.track(store, reads, reproject: reproject)
                reproject(self)
            }
        }
    }

    /// Re-arms on whatever `allowsHotKeyAction` read: feature switches and visibility.
    private func trackHotKeyAllowance() {
        withObservationTracking {
            hotKeys.applyAllowance()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackHotKeyAllowance() }
        }
    }

    /// Without a Hyper key the chord means nothing, so a literal ⌃⌥⌘ combo is left as recorded.
    private func applyHyperChord() {
        guard settings.hyperKey != .none else { return }
        hotKeys.retargetHyperBindings(includesShift: settings.hyperKeyIncludesShift)
    }

    // MARK: - Settings file

    /// Mirrors settings into settings.json from now on; `importing` applies the file's own first.
    func startSettingsFile(importing: Bool) {
        guard settingsFile == nil else { return }
        let file = SettingsFileRepository(
            fileURL: AppPaths.settingsFile(), bindings: settingsBindings.bindings,
            commit: settingsBindings.commit)
        file.onIssues = { [weak self] issues in self?.reportSettingsFileIssues(issues) }
        settingsFile = file
        settings.settingsFileEnabled = true
        file.start(importing: importing)
    }

    /// Stops the mirror; the file stays on disk as last written.
    func stopSettingsFile() {
        settingsFile?.flush()
        settingsFile = nil
        settings.settingsFileEnabled = false
    }

    private func makeSettingsBindings() -> SettingsBindingSet {
        let shortcuts = HotKeySettingsFile(hotKeys: hotKeys)
        let launcher = LauncherSettingsFile(
            installedEntries: { [appIndex] in appIndex.apps }, aliases: aliases, visibility: visibility,
            shortcuts: shortcuts)
        let bindings = SettingsFileSchema.bindings(
            settings: settings, shortcuts: shortcuts, launcher: launcher)
        return SettingsBindingSet(bindings: bindings, commit: shortcuts.commit, launcher: launcher)
    }

    private func reportSettingsFileIssues(_ issues: [SettingsFileIssue]) {
        guard let summary = SettingsFileIssue.summary(issues) else { return }
        showMessage(summary, tone: .danger)
    }

    // MARK: - Dialogs, routed here so `dialogs` stays the single owner

    func showNotice(title: String, message: String, symbol: String, tone: DialogTone) async {
        await dialogs.notice(title: title, message: message, symbol: symbol, tone: tone)
    }

    /// `tone` styles the glyph, `confirmRole` the button; separate on purpose.
    func confirm(
        title: String, message: String?, symbol: String?, confirmTitle: String,
        tone: DialogTone = .danger, confirmRole: DialogAction.Role = .destructive,
        dismissTitle: String = String(localized: "Cancel")
    ) async -> Bool {
        await dialogs.confirm(
            title: title, message: message, symbol: symbol, tone: tone, confirmTitle: confirmTitle,
            confirmRole: confirmRole, dismissTitle: dismissTitle)
    }

    /// A question with more than two answers; the returned index is into `options`.
    func choose(
        title: String, message: String?, symbol: String?, options: [DialogAction],
        defaultIndex: Int, tone: DialogTone = .neutral
    ) async -> Int {
        await dialogs.choose(
            title: title, message: message, symbol: symbol, tone: tone, options: options,
            defaultIndex: defaultIndex)
    }

    /// A failure with one usable second option; `true` when the user takes it.
    func reportFailure(
        title: String, message: String, symbol: String, recovery: String?
    ) async
        -> Bool
    {
        await dialogs.reportFailure(
            title: title, message: message, symbol: symbol, recovery: recovery)
    }

    /// The transient success/info pill, so `messageHUD` stays single-owned alongside `dialogs`.
    func showMessage(_ message: String, tone: DialogTone = .success) {
        messageHUD.show(message: message, tone: tone)
    }

    /// The same pill with a spinner, for work the reader started and cannot otherwise see running.
    func showProgress(_ message: String, onCancel: (() -> Void)? = nil) {
        messageHUD.showProgress(message: message, onCancel: onCancel)
    }

    func hideProgress() {
        messageHUD.dismiss()
    }

    func editClipboardText(_ text: String) async -> String? {
        await dialogs.editClipboardText(text)
    }
}
