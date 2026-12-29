import Foundation

/// Owns every binding: persistence, registration with both engines, conflicts and dispatch.
@MainActor
@Observable
final class HotKeyManager {
    var onTogglePalette: (() -> Void)?
    /// The launcher's own command funnel, so a shortcut and a palette row run the same thing.
    var onRunCommand: ((CommandID) -> Void)?
    /// Names what only the stores know; the fixed catalogs resolve here. Set in `AppCore.start()`.
    var displayName: ((HotKeyAction) -> String?)?
    /// Whether the action's category, feature and item are switched on. Set in `AppCore.start()`.
    var allowsAction: ((HotKeyAction) -> Bool)?
    var onBindingEdit: ((HotKeyAction, HotKeyBinding?) -> Void)?

    private struct Recording: Equatable {
        let action: HotKeyAction
        let mode: ShortcutCaptureSession.Mode
    }

    /// The recorder currently capturing, which also pauses both engines.
    var recordingAction: HotKeyAction? {
        get { recording?.action }
        set { recording = newValue.map { Recording(action: $0, mode: .field) } }
    }

    private var recording: Recording? {
        didSet {
            guard recording != oldValue else { return }
            applyPause()
            if let recording {
                capture.start(action: recording.action, mode: recording.mode, hotKeys: self)
            } else {
                capture.stop()
            }
        }
    }

    /// Settings records in its own process, where nothing is registered to pause.
    var isRecordingInSettings = false {
        didSet {
            guard isRecordingInSettings != oldValue else { return }
            applyPause()
        }
    }

    var isRecording: Bool { recordingAction != nil || isRecordingInSettings }

    let modifierTapMonitor: ModifierTapMonitor
    let capture = ShortcutCaptureSession()

    private let defaults: UserDefaults
    private let center: any HotKeyRegistering
    /// False until `activate()`: a role that only edits bindings never registers one.
    private var isActive = false
    private var modifierTaps: [HotKeyBinding: HotKeyAction] = [:]
    /// Include Shift for the chord whose combos also answer to ⌃+key; nil when none should.
    private var secureInputEquivalentsIncludeShift: Bool?
    private var secureInputEquivalentIDs: [String] = []
    private var secureInputReplacedActions: [HotKeyAction] = []
    private var secureInputPressedActions: [String: HotKeyAction] = [:]
    private var secureInputHint: KeyShortcut?
    private static let secureInputHintID = "secureInputHint"
    private var bindings: [HotKeyAction: HotKeyBinding] = [:]
    /// Part of `AppIndex`'s cache key: a bound entry leaves the launcher's Suggestions.
    private(set) var revision = 0
    @ObservationIgnored private var candidateActionsCache: [HotKeyAction]?
    /// Bound combos left unregistered because `allowsAction` refuses them.
    @ObservationIgnored private var suppressedActions: Set<HotKeyAction> = []
    // Reused: the startup load decodes once per candidate action.
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private let boundKey = "boundAppBundleIDs"
    private let boundPaneKey = "boundPaneBundleIDs"
    private let missingAppsKey = "missingBoundAppsSince"
    /// An unmounted disk or an app being replaced looks deleted too, so a binding outlives a week.
    private static let missingAppGrace: TimeInterval = 7 * 24 * 60 * 60

    init(
        defaults: UserDefaults = .standard, center: any HotKeyRegistering = HotKeyCenter(),
        modifierTapMonitor: ModifierTapMonitor = ModifierTapMonitor()
    ) {
        self.defaults = defaults
        self.center = center
        self.modifierTapMonitor = modifierTapMonitor
    }

    func load() {
        for action in candidateActions { bindings[action] = storedBinding(for: action) }
        revision &+= 1
    }

    func activate() {
        guard !isActive else { return }
        isActive = true
        // `register` no-ops on an unbound item, so the fixed catalogs need no index of their own.
        for action in candidateActions { register(action) }

        modifierTapMonitor.onTrigger = { [weak self] binding in
            guard let self, let action = modifierTaps[binding] else { return }
            perform(action)
        }
        modifierTapMonitor.start()
        syncModifierTaps()
    }

    /// Bundle IDs holding a per-app hotkey, so `start()` knows which records to load.
    var boundBundleIDs: [String] {
        defaults.stringArray(forKey: boundKey) ?? []
    }

    var boundPaneBundleIDs: [String] {
        defaults.stringArray(forKey: boundPaneKey) ?? []
    }

    /// A deleted app takes its Settings row with it, so nothing else could ever clear its binding.
    func removeAppBindings(now: Date = .now, where isUninstalled: (String) -> Bool) {
        let known = defaults.dictionary(forKey: missingAppsKey) as? [String: Date] ?? [:]
        var missing: [String: Date] = [:]
        for bundleID in boundBundleIDs where isUninstalled(bundleID) {
            let since = known[bundleID] ?? now
            guard now.timeIntervalSince(since) >= Self.missingAppGrace else {
                missing[bundleID] = since
                continue
            }
            let action = HotKeyAction.app(bundleID: bundleID)
            if recordingAction == action { recordingAction = nil }
            setBinding(nil, for: action)
        }
        if missing != known { defaults.set(missing, forKey: missingAppsKey) }
    }

    func binding(for action: HotKeyAction) -> HotKeyBinding? { bindings[action] }

    /// Onboarding's listener: it stays open across commits until `recordingAction` is cleared.
    func startListening(for action: HotKeyAction) {
        recording = Recording(action: action, mode: .live)
    }

    /// Adopts bindings another process stored, re-registering only the ones that moved.
    func reloadBindings() {
        candidateActionsCache = nil
        let changed = Set(candidateActions).union(bindings.keys).filter {
            storedBinding(for: $0) != bindings[$0]
        }
        guard !changed.isEmpty else { return }
        clearSecureInputEquivalents()
        var touchesModifierTaps = false
        for action in changed {
            let binding = storedBinding(for: action)
            if recordingAction == action { recordingAction = nil }
            touchesModifierTaps =
                touchesModifierTaps || bindings[action]?.usesModifierTapMonitor == true
                || binding?.usesModifierTapMonitor == true
            bindings[action] = binding
            center.unregister(id: action.defaultsKey)
            register(action)
        }
        revision &+= 1
        if touchesModifierTaps { syncModifierTaps() }
        if secureInputEquivalentsIncludeShift != nil { syncSecureInputEquivalents() }
    }

    private func storedBinding(for action: HotKeyAction) -> HotKeyBinding? {
        guard
            let json = defaults.string(forKey: action.defaultsKey),
            let data = json.data(using: .utf8)
        else { return nil }
        return try? decoder.decode(HotKeyBinding.self, from: data)
    }

    func setBinding(_ binding: HotKeyBinding?, for action: HotKeyAction) {
        if let onBindingEdit {
            onBindingEdit(action, binding)
            return
        }
        let previous = bindings[action]
        clearSecureInputEquivalents()
        if let binding,
            let data = try? encoder.encode(binding),
            let json = String(data: data, encoding: .utf8)
        {
            bindings[action] = binding
            defaults.set(json, forKey: action.defaultsKey)
        } else {
            bindings[action] = nil
            defaults.removeObject(forKey: action.defaultsKey)
        }
        revision &+= 1
        // Unregister unconditionally: the previous binding may have been a combo.
        center.unregister(id: action.defaultsKey)
        register(action)

        switch action {
        case .app(let bundleID):
            index(bundleID, bound: binding != nil, key: boundKey)
        case .settingsPane(let bundleID):
            index(bundleID, bound: binding != nil, key: boundPaneKey)
        case .togglePalette, .command:
            break
        }
        candidateActionsCache = nil
        // A rebuild walks every candidate; only a modifier-only binding changes this map.
        if previous?.usesModifierTapMonitor == true || binding?.usesModifierTapMonitor == true {
            syncModifierTaps()
        }
        if secureInputEquivalentsIncludeShift != nil { syncSecureInputEquivalents() }
    }

    // MARK: - Secure Input

    /// Secure Input hides the Hyper chord from every tap, so its combos also register with ⌃.
    func setSecureInputEquivalents(includesShift: Bool?) {
        guard includesShift != secureInputEquivalentsIncludeShift else { return }
        secureInputEquivalentsIncludeShift = includesShift
        syncSecureInputEquivalents()
    }

    func setSecureInputHint(_ shortcut: KeyShortcut?, onPress: @escaping () -> Void) {
        guard shortcut != secureInputHint else { return }
        secureInputHint = shortcut
        center.unregister(id: Self.secureInputHintID)
        guard let shortcut else { return }
        center.register(
            id: Self.secureInputHintID, shortcut: shortcut, onKeyDown: { _ in onPress() }, onKeyUp: nil)
    }

    /// A refused combo must leave Carbon, which otherwise swallows the key in every other app.
    func applyAllowance() {
        var changed = false
        for action in candidateActions where binding(for: action)?.shortcut != nil {
            let allowed = allowsAction?(action) ?? true
            guard allowed == suppressedActions.contains(action) else { continue }
            changed = true
            if allowed {
                register(action)
            } else {
                center.unregister(id: action.defaultsKey)
                suppressedActions.insert(action)
            }
        }
        if changed, secureInputEquivalentsIncludeShift != nil { syncSecureInputEquivalents() }
    }

    /// Rebuilt wholesale, like the modifier-tap map, so an equivalent cannot outlive its binding.
    private func syncSecureInputEquivalents() {
        clearSecureInputEquivalents()
        guard isActive, let includesShift = secureInputEquivalentsIncludeShift else { return }
        let chord = KeyShortcut.hyperChord(includesShift: includesShift)
        let actions = candidateActions
        let originalActions = actions.reduce(into: [KeyShortcut: HotKeyAction]()) { result, action in
            if let shortcut = binding(for: action)?.shortcut { result[shortcut] = action }
        }
        for action in actions where allowsAction?(action) ?? true {
            guard let equivalent = binding(for: action)?.shortcut?.secureInputEquivalent(of: chord)
            else { continue }
            let original = originalActions[equivalent]
            if let original {
                center.unregister(id: original.defaultsKey)
                secureInputReplacedActions.append(original)
            }
            let id = "secureInputEquivalent." + action.defaultsKey
            var isPressed = false
            center.register(
                id: id, shortcut: equivalent,
                onKeyDown: { [weak self] flags in
                    guard let self else { return }
                    if !isPressed {
                        isPressed = true
                        secureInputPressedActions[id] =
                            ModifierKey.rightControl.isHeld(in: flags) ? action : original
                    }
                    if let selected = secureInputPressedActions[id] { perform(selected) }
                },
                onKeyUp: { [weak self] in
                    isPressed = false
                    self?.secureInputPressedActions.removeValue(forKey: id)
                })
            secureInputEquivalentIDs.append(id)
        }
    }

    private func clearSecureInputEquivalents() {
        secureInputPressedActions.removeAll(keepingCapacity: true)
        secureInputEquivalentIDs.forEach { center.unregister(id: $0) }
        secureInputEquivalentIDs.removeAll(keepingCapacity: true)
        secureInputReplacedActions.forEach(register)
        secureInputReplacedActions.removeAll(keepingCapacity: true)
    }

    /// Include Shift redefines the chord, and a stored combo has the old one baked in.
    func retargetHyperBindings(includesShift: Bool) {
        for action in candidateActions {
            guard let shortcut = bindings[action]?.shortcut else { continue }
            let retargeted = shortcut.retargetingHyper(includesShift: includesShift)
            guard retargeted != shortcut else { continue }
            let binding = HotKeyBinding.combo(retargeted)
            // Skip a collision rather than clobber it: the second registration would fail silently.
            guard conflictOwner(of: binding, excluding: action) == nil else { continue }
            setBinding(binding, for: action)
        }
    }

    /// A hold reserves its physical modifier across both tap gestures.
    func conflictOwner(
        of binding: HotKeyBinding, excluding action: HotKeyAction, includingExternal: Bool = false
    ) -> String? {
        for candidate in candidateActions where candidate != action {
            guard let other = self.binding(for: candidate) else { continue }
            if binding.conflicts(with: other, holdsModifier: false) {
                return displayName(of: candidate)
            }
        }
        if includingExternal, let shortcut = binding.shortcut, center.isReservedOutsideApp(shortcut) {
            return String(localized: "macOS or another app")
        }
        return nil
    }

    /// Every action that could hold a binding: the search space for conflicts and the map.
    private var candidateActions: [HotKeyAction] {
        if let candidateActionsCache { return candidateActionsCache }
        var actions = HotKeyAction.builtInActions
        actions += boundBundleIDs.map { .app(bundleID: $0) }
        actions += boundPaneBundleIDs.map { .settingsPane(bundleID: $0) }
        candidateActionsCache = actions
        return actions
    }

    func displayName(of action: HotKeyAction) -> String {
        switch action {
        case .togglePalette:
            return String(localized: "App Launcher")
        case .command(let id):
            return id.name
        case .app(let bundleID), .settingsPane(let bundleID):
            return displayName?(action) ?? bundleID
        }
    }

    /// Hands a combo to Carbon; a modifier-only binding has no per-action registration.
    private func register(_ action: HotKeyAction) {
        guard isActive, let shortcut = binding(for: action)?.shortcut else { return }
        guard allowsAction?(action) ?? true else {
            suppressedActions.insert(action)
            return
        }
        suppressedActions.remove(action)
        center.register(
            id: action.defaultsKey, shortcut: shortcut,
            onKeyDown: { [weak self] _ in self?.perform(action) }, onKeyUp: nil)
    }

    /// Rebuilt wholesale, so the map can't drift from what is on disk.
    private func syncModifierTaps() {
        guard isActive else { return }
        modifierTaps = [:]
        for action in candidateActions {
            guard let binding = binding(for: action), binding.usesModifierTapMonitor else { continue }
            modifierTaps[binding] = action
        }
        modifierTapMonitor.update(bound: Set(modifierTaps.keys))
    }

    func perform(_ action: HotKeyAction) {
        // The category switch, the way each feature switch already guards its own funnel.
        guard allowsAction?(action) ?? true else { return }
        switch action {
        case .togglePalette: onTogglePalette?()
        case .command(let id): onRunCommand?(id)
        case .app(let bundleID): AppLauncher.toggle(bundleID: bundleID)
        case .settingsPane(let bundleID): AppLauncher.openSettingsPane(bundleID: bundleID)
        }
    }

    private func applyPause() {
        let paused = isRecording
        guard paused != center.isPaused else { return }
        if paused { secureInputPressedActions.removeAll(keepingCapacity: true) }
        center.isPaused = paused
        modifierTapMonitor.isPaused = paused
        if secureInputEquivalentsIncludeShift != nil { syncSecureInputEquivalents() }
    }

    private func index(_ id: String, bound: Bool, key: String) {
        var set = Set(defaults.stringArray(forKey: key) ?? [])
        if bound { set.insert(id) } else { set.remove(id) }
        defaults.set(Array(set), forKey: key)
    }
}
