import AppKit
import OSLog

/// Runs built-in `tinycast-mini://` links. See docs/features/deeplinks.md.
@MainActor
final class DeepLinkCoordinator {
    struct AllowedLink: Identifiable {
        let id: String
        let name: String
    }

    private enum ConsentChoice: Int {
        case alwaysAllow, runOnce, cancel
    }

    private static let logger = Logger(subsystem: "com.tinycast", category: "DeepLinks")

    private let scheme: String
    private let settings: AppSettings
    private let hotKeys: HotKeyManager
    private let paletteCoordinator: PaletteCoordinator
    private let settingsCoordinator: SettingsCoordinator
    private unowned let core: AppCore
    private var isAskingConsent = false

    init(
        scheme: String, settings: AppSettings, hotKeys: HotKeyManager,
        paletteCoordinator: PaletteCoordinator, settingsCoordinator: SettingsCoordinator,
        core: AppCore
    ) {
        self.scheme = scheme
        self.settings = settings
        self.hotKeys = hotKeys
        self.paletteCoordinator = paletteCoordinator
        self.settingsCoordinator = settingsCoordinator
        self.core = core
    }

    func handles(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme
    }

    func open(_ url: URL) {
        guard let link = DeepLink(url: url, scheme: scheme) else { return reportUnknownLink() }
        switch link {
        case .launcher(let text):
            openLauncher(typing: text)
        case .settings(let slug):
            guard let tab = SettingsTab(slug: slug) else { return reportUnknownLink() }
            settingsCoordinator.showSettings(tab: tab)
        case .entry(let action, let input):
            run(action, input: input)
        }
    }

    // MARK: - Building and copying links

    func url(forEntryID entryID: String) -> URL? {
        DeepLink.url(forEntryID: entryID, scheme: scheme)
    }

    func copy(_ url: URL) {
        guard Paster.copyPlainText(url.absoluteString) else {
            core.showMessage(String(localized: "Couldn’t copy link"), tone: .danger)
            return
        }
        core.showMessage(String(localized: "Deeplink copied"))
    }

    // MARK: - Allowed links

    /// Named for Settings; a row deleted since keeps its ID as its name, so it can still go.
    var allowedLinks: [AllowedLink] {
        settings.allowedDeepLinks.map { AllowedLink(id: $0, name: consentName(forKey: $0)) }
    }

    func revoke(_ link: AllowedLink) {
        settings.allowedDeepLinks.removeAll { $0 == link.id }
    }

    private func consentName(forKey key: String) -> String {
        guard let parts = DeepLinkConsentPolicy.parts(ofKey: key),
            let action = parts.entryID == DeepLink.searchHost
                ? .togglePalette : HotKeyAction(entryID: parts.entryID)
        else { return key }
        let name = hotKeys.displayName(of: action)
        return parts.input.isEmpty ? name : name + " · " + parts.input.summary
    }

    // MARK: - Running

    private func reportUnknownLink() {
        core.showMessage(String(localized: "Tinycast Mini can’t open this link"), tone: .danger)
    }

    /// The gate hotkeys use, reported rather than silent: a link has no other way to say no.
    private func isAllowed(_ action: HotKeyAction) -> Bool {
        guard core.allowsHotKeyAction(action) else {
            let name = hotKeys.displayName(of: action)
            core.showMessage(String(localized: "“\(name)” is turned off"), tone: .danger)
            return false
        }
        return true
    }

    private func run(_ action: HotKeyAction, input: DeepLinkInput) {
        // Every parsed link names a row; one that didn't would run unasked, so it never runs.
        guard let entryID = action.entryID else { return }
        // Before any question: asking about a row that isn't there only teaches a page what is.
        guard exists(action) else { return reportUnknownLink() }
        guard isAllowed(action) else { return }
        runAfterConsent(
            name: hotKeys.displayName(of: action), input: input,
            key: DeepLinkConsentPolicy.key(entryID: entryID, input: input),
            asks: DeepLinkConsentPolicy.requiresConsent(action, input: input)
        ) { [weak self] in
            // The question was a wait, and a feature switched off meanwhile must still win.
            guard let self, core.allowsHotKeyAction(action) else { return }
            dispatch(action, input: input)
        }
    }

    /// The catalogs' rows always exist; a row you made is known by the name it resolves to.
    private func exists(_ action: HotKeyAction) -> Bool {
        switch action {
        case .command: true
        default: hotKeys.displayName?(action) != nil
        }
    }

    /// Typed text is one Return from running a row, so it asks like any other input.
    private func openLauncher(typing text: String?) {
        guard let text else {
            return paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
        }
        let input = DeepLinkInput(fallbackText: text)
        runAfterConsent(
            name: hotKeys.displayName(of: .togglePalette), input: input,
            key: DeepLinkConsentPolicy.key(entryID: DeepLink.searchHost, input: input), asks: true
        ) { [weak self] in
            self?.paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: false, seeding: text)
        }
    }

    /// One question at a time; a link arriving meanwhile is dropped, since nobody saw it.
    private func runAfterConsent(
        name: String, input: DeepLinkInput, key: String, asks: Bool,
        _ body: @escaping @MainActor () -> Void
    ) {
        guard asks, !settings.allowedDeepLinks.contains(key) else {
            return body()
        }
        guard !isAskingConsent else {
            Self.logger.notice("Dropped a link that arrived while another awaited consent")
            return
        }
        isAskingConsent = true
        Task {
            let choice = await askConsent(name: name, input: input)
            isAskingConsent = false
            guard choice != .cancel else { return }
            if choice == .alwaysAllow, !settings.allowedDeepLinks.contains(key) {
                settings.allowedDeepLinks.append(key)
            }
            body()
        }
    }

    /// Cancel is the default: the panel takes key, and a stray Return must not run anything.
    private func askConsent(name: String, input: DeepLinkInput) async -> ConsentChoice {
        let message =
            input.isEmpty
            ? String(localized: "An app or web page asked Tinycast Mini to run this. Allow only links you trust.")
            : String(
                localized: """
                    An app or web page asked Tinycast Mini to run this with “\(input.summary)”. \
                    Allow only links you trust.
                    """)
        let answer = await core.choose(
            title: String(localized: "Run “\(name)” from a link?"),
            message: message,
            symbol: "link",
            options: [
                DialogAction(title: String(localized: "Always Allow")),
                DialogAction(title: String(localized: "Run Once")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: ConsentChoice.cancel.rawValue)
        return ConsentChoice(rawValue: answer) ?? .cancel
    }

    /// Input reaches the targets that take it; everything else runs as its hotkey would.
    private func dispatch(_ action: HotKeyAction, input: DeepLinkInput) {
        if !input.isEmpty, run(action, with: input) { return }
        hotKeys.perform(action)
    }

    // MARK: - Input

    private func run(_ action: HotKeyAction, with input: DeepLinkInput) -> Bool {
        guard case .command(let id) = action, let text = input.fallbackText else { return false }
        return open(id, with: text)
    }

    /// The screens that take text open on it already typed; it is never sent or run.
    private func open(_ id: CommandID, with text: String) -> Bool {
        switch id {
        case .clipboardHistory: paletteCoordinator.togglePalette(mode: .clipboard, seeding: text)
        case .searchEmoji: paletteCoordinator.togglePalette(mode: .emoji, seeding: text)
        case .searchFiles: core.fileSearchCoordinator.show(query: text)
        default: return false
        }
        return true
    }
}
