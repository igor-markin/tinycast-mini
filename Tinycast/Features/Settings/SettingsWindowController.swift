import SwiftUI

/// The Settings window itself; it lives in Settings' own process, whose lifetime it sets.
@MainActor
final class SettingsWindowController {
    private let window: AppWindowController
    /// Environment injection only — never for state this type owns.
    private unowned let core: AppCore
    /// The open window's session; the window's chrome and view tree own it, so this self-nils.
    private weak var navigation: SettingsNavigationState?

    init(core: AppCore, onClose: @escaping () -> Void) {
        self.core = core
        window = AppWindowController(
            title: String(localized: "Settings"), contentSize: Theme.Size.settingsWindow, resizable: true,
            autosaveName: "SettingsWindow", activation: nil, onClose: onClose)
    }

    /// A fresh window mounts on the request's tab; an open one navigates to it, recording history.
    func show(_ request: SettingsRequest) {
        if window.focus() {
            if let tab = request.tab { navigation?.select(tab, revealing: request.target) }
            return
        }
        let navigation = SettingsNavigationState(tab: request.tab ?? .general)
        navigation.select(navigation.tab, revealing: request.target)
        self.navigation = navigation
        let hosting = NSHostingController(
            rootView: SettingsRootView().settingsEnvironment(core: core, navigation: navigation))
        // Keep the window's size authoritative: an unconstrained fill would drive the frame.
        hosting.sizingOptions = []
        // The back/forward chevrons, the pane title and the sidebar's search field all ride on it.
        hosting.sceneBridgingOptions = [.toolbars, .title]
        window.show(chrome: SettingsWindowChrome()) { hosting }
    }

    func focus() -> Bool {
        window.focus()
    }

    /// ⌘Q and the window's close button land here; closing it ends Settings' process.
    func close() {
        window.close()
    }
}

extension View {
    func settingsEnvironment(core: AppCore, navigation: SettingsNavigationState) -> some View {
        environment(
            \.shortcutDeepLink,
            ShortcutDeepLink(
                url: { [launcher = core.launcherCoordinator] in launcher.deepLink(for: $0) },
                copy: { [links = core.deepLinkCoordinator] in links.copy($0) })
        )
        .environment(navigation)
        .environment(core)
        .environment(core.mainApp)
        .environment(core.settings)
        .environment(core.appIndex)
        .environment(core.hotKeys)
        .environment(core.visibility)
        .environment(core.aliases)
        .scrollContentBackground(.hidden)
        .motionScope()
    }
}
