import AppKit

/// The main app's side of Settings: it starts Settings' own process and serves it while it runs.
@MainActor
final class SettingsProcessController {
    private struct HyperKeyInspection {
        var takeover: HyperKeyDiagnostics.Takeover?
        var diagnostics: HyperKeyDiagnostics?
    }

    private unowned let core: AppCore
    private var link: ProcessLink<SettingsWire.ToSettings, SettingsWire.ToMainApp>?
    private var mirror: SharedStateMirror?
    private var lastStatus: MainAppStatus?
    /// Read only when the pane asks, as the in-process pane did: the scans are not free.
    private var hyperKeyInspection = HyperKeyInspection()
    private var calls: [UUID: Task<Void, Never>] = [:]
    /// Bumped as each process ends, so its status observer cannot outlive it.
    private var generation = 0
    private var pendingShow: (id: UUID, request: SettingsRequest)?
    private var hasShown = false
    private var isClosing = false
    private var stagedBackup: (preview: BackupPreview, staging: BackupStaging)?

    init(core: AppCore) {
        self.core = core
    }

    func show(_ request: SettingsRequest) {
        guard let link else { return launch(request) }
        let id = UUID()
        pendingShow = (id, request)
        guard !isClosing else { return }
        mirror?.flush()
        link.send(.show(id, request))
    }

    func focus() -> Bool {
        guard link != nil else { return false }
        if pendingShow == nil { show(SettingsRequest()) }
        return true
    }

    private func launch(_ request: SettingsRequest) {
        let link: ProcessLink<SettingsWire.ToSettings, SettingsWire.ToMainApp>
        do {
            link = try .spawn(.settings)
        } catch is LaunchedExecutable.Replaced {
            offerRelaunch()
            return
        } catch {
            core.showMessage(String(localized: "Couldn't open Settings"), tone: .danger)
            return
        }
        let mirror = core.makeSharedStateMirror { [weak link] in link?.send(.changed($0)) }
        link.onReceive = { [weak self] in self?.receive($0) }
        link.onClose = { [weak self] error in self?.didClose(error: error) }
        self.link = link
        self.mirror = mirror
        link.start()
        mirror.start()
        show(request)
        observeStatus()
    }

    private func offerRelaunch() {
        Task {
            guard
                await core.confirm(
                    title: String(localized: "Relaunch Tinycast Mini?"),
                    message: String(
                        localized: """
                            Tinycast Mini was updated while it was running. \
                            Open Settings again after it relaunches.
                            """),
                    symbol: "arrow.down.circle", confirmTitle: String(localized: "Relaunch"), tone: .neutral,
                    confirmRole: .standard, dismissTitle: String(localized: "Later"))
            else { return }
            core.relaunch()
        }
    }

    private func receive(_ message: SettingsWire.ToMainApp) {
        switch message {
        case .changed(let change): mirror?.apply(change)
        case .recordingShortcut(let recording): core.hotKeys.isRecordingInSettings = recording
        case .perform(let action): perform(action)
        case .call(let id, let call): start(call, id: id)
        case .cancelCall(let id):
            calls.removeValue(forKey: id)?.cancel()
            if stagedBackup?.preview.id == id { discardStagedBackup() }
        case .openURL(let url): core.handleOpenURL(url)
        case .activate(let id):
            hasShown = true
            if pendingShow?.id == id { pendingShow = nil }
            activateSettings()
        case .closing:
            mirror?.flush()
            isClosing = true
            link?.send(.readyToClose)
        }
    }

    /// This app received the click or key that asked for Settings, so only it may pass focus on.
    private func activateSettings() {
        guard let pid = link?.childProcessIdentifier,
            let settings = NSRunningApplication(processIdentifier: pid)
        else { return }
        settings.activate(from: .current)
    }

    private func didClose(error: Error?) {
        let reopen = hasShown || isClosing ? pendingShow?.request : nil
        let showFailure = !isClosing && (error != nil || !hasShown)
        pendingShow = nil
        hasShown = false
        isClosing = false
        link = nil
        mirror = nil
        lastStatus = nil
        hyperKeyInspection = HyperKeyInspection()
        calls.values.forEach { $0.cancel() }
        calls = [:]
        discardStagedBackup()
        generation += 1
        // A Settings process that died mid-recording would otherwise leave every shortcut off.
        core.hotKeys.isRecordingInSettings = false
        if let reopen {
            launch(reopen)
        } else if showFailure {
            core.showMessage(
                SettingsWire.Failure.disconnected.localizedDescription, tone: .danger)
        }
    }

    // MARK: - Actions

    private func perform(_ action: SettingsAction) {
        switch action {
        case .resetLauncherRanking:
            core.launcherRanking.resetAll()
            send(makeStatus())
        case .inspectHyperKey(let diagnostics):
            inspectHyperKey(diagnostics: diagnostics)
        case .restartHyperKey:
            core.hyperKey.restart()
            inspectHyperKey(diagnostics: true)
        case .setShortcut(let action, let binding):
            core.hotKeys.setBinding(binding, for: action)
        case .clearClipboardHistory:
            core.clipboardCoordinator.clearHistory()
        case .rebuildFileIndex:
            core.fileSearchCoordinator.rebuildIndex()
        case .refreshFileAccess:
            core.fileIndexer.refreshAccess()
        case .setSettingsFile(.stop):
            core.stopSettingsFile()
        case .setSettingsFile(.start(let importing)):
            core.startSettingsFile(importing: importing)
        case .discardBackup(let id):
            if stagedBackup?.preview.id == id { discardStagedBackup() }
        case .showOnboarding:
            core.onboardingCoordinator.showOnboarding()
        }
    }

    private func start(_ call: SettingsWire.Call, id: UUID) {
        guard let link, !isClosing, calls[id] == nil else { return }
        calls[id] = Task { [weak self, weak link] in
            guard let self, let link else { return }
            let reply: SettingsWire.Reply
            do {
                try Task.checkCancellation()
                switch call {
                case .backup(let call): reply = try await performBackup(call, id: id)
                }
            } catch is CancellationError {
                reply = .cancelled
            } catch {
                reply = .failure(error.localizedDescription)
            }
            calls[id] = nil
            guard self.link === link, !isClosing else { return }
            mirror?.flush()
            link.send(.reply(id, reply))
        }
    }

    private func performBackup(_ call: BackupSettingsCall, id: UUID) async throws -> SettingsWire.Reply {
        switch call {
        case .prepare(let file):
            let generation = generation
            let (staging, preview) = try await BackupActions.openBackup(at: file, id: id)
            guard generation == self.generation, !Task.isCancelled, !isClosing else {
                staging.discard()
                throw CancellationError()
            }
            discardStagedBackup()
            stagedBackup = (preview, staging)
            return .backupPreview(preview)
        case .apply(let id, let categories):
            guard let stagedBackup, stagedBackup.preview.id == id else { throw CancellationError() }
            self.stagedBackup = nil
            defer { stagedBackup.staging.discard() }
            let selected = categories.intersection(stagedBackup.preview.manifest.categories)
            let summary = await Task {
                await BackupApplier.apply(selected, from: stagedBackup.staging.bundle, to: core)
            }.value
            return .backupMessage(BackupActions.summaryText(summary))
        case .export(let destination, let categories):
            let result = try await BackupActions.exportBackup(
                core: core, categories: categories, to: destination)
            return .backupMessage(BackupActions.exportText(result))
        }
    }

    private func discardStagedBackup() {
        stagedBackup?.staging.discard()
        stagedBackup = nil
    }

    private func inspectHyperKey(diagnostics: Bool) {
        let manager = core.hyperKey
        let report = diagnostics ? manager.diagnostics() : nil
        hyperKeyInspection = HyperKeyInspection(
            takeover: report?.takeover ?? manager.takeover(), diagnostics: report)
        send(makeStatus())
    }

    // MARK: - Status

    /// Coalesced, so a burst of changes costs one message a tick.
    private func observeStatus() {
        let generation = generation
        let status = withObservationTracking {
            makeStatus()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.generation == generation else { return }
                observeStatus()
            }
        }
        send(status)
    }

    private func send(_ status: MainAppStatus) {
        guard let link, !isClosing, status != lastStatus else { return }
        lastStatus = status
        link.send(.status(status))
    }

    private func makeStatus() -> MainAppStatus {
        MainAppStatus(
            hiddenCommands: core.appIndex.hiddenCommands,
            unlistedCommands: core.appIndex.unlistedCommands,
            launcherRankingIsEmpty: core.launcherRanking.isEmpty,
            hyperKey: MainAppStatus.HyperKey(
                status: core.hyperKey.status, route: core.hotKeys.capture.hyperRoute,
                takeover: hyperKeyInspection.takeover, diagnostics: hyperKeyInspection.diagnostics),
            modifierTapsNeedAccessibility: core.hotKeys.modifierTapMonitor.needsAccessibility,
            fileIndex: core.fileIndexer.status)
    }
}
