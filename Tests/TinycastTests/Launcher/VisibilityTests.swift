import Foundation
import Testing

@testable import Tinycast

@MainActor
struct VisibilityTests {
    private static let app = AppEntry(
        id: "/Applications/Example.app", name: "Example", url: URL(filePath: "/Applications/Example.app"),
        bundleID: "com.example.app", kind: .application)

    private let scratch: ScratchDefaults
    private let store: VisibilityStore

    init() throws {
        scratch = try ScratchDefaults("visibility")
        store = VisibilityStore(defaults: scratch.defaults)
    }

    @Test func aHiddenItemStaysHiddenAfterARelaunchUntilItIsShown() {
        store.setItemVisible(false, for: Self.app)
        #expect(!store.isVisible(Self.app))
        #expect(!VisibilityStore(defaults: scratch.defaults).isVisible(Self.app))
        store.setItemVisible(true, for: Self.app)
        #expect(VisibilityStore(defaults: scratch.defaults).isVisible(Self.app))
    }

    @Test func anOffCategoryHidesItsEntriesAndSilencesTheirShortcuts() {
        store.setKindEnabled(false, for: .application)
        #expect(!store.isVisible(Self.app))
        #expect(!store.allowsHotKey(.app(bundleID: "com.example.app")))
        #expect(store.allowsHotKey(.settingsPane(bundleID: "com.example.pane")))
        #expect(store.allowsHotKey(.togglePalette))
    }

    @Test func aFeaturesOwnCommandIgnoresTheCommandsSwitch() throws {
        store.setKindEnabled(false, for: .command)
        let owned = try #require(CommandCatalog.entry(for: .clipboardHistory))
        let general = try #require(CommandCatalog.entry(for: .settings))
        #expect(store.isVisible(owned))
        #expect(!store.isVisible(general))
        #expect(store.allowsHotKey(.command(.clipboardHistory)))
        #expect(!store.allowsHotKey(.command(.settings)))
    }

    @Test func aReloadInvalidatesTheListOnlyWhenSomethingChanged() {
        let other = VisibilityStore(defaults: scratch.defaults)
        let revision = store.revision
        store.reload()
        #expect(store.revision == revision)
        other.setItemVisible(false, for: Self.app)
        store.reload()
        #expect(!store.isVisible(Self.app))
        #expect(store.revision != revision)
    }
}
