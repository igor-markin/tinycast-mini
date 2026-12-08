import Foundation
import Testing

@testable import Tinycast

struct DeepLinkTests {
    static let scheme = "tinycast-mini"

    static let namedActions: [HotKeyAction] = CommandID.allCases.compactMap(\.hotKeyAction)

    static let unnamedActions: [HotKeyAction] = [
        .togglePalette, .app(bundleID: "com.apple.Safari"),
        .settingsPane(bundleID: "com.apple.Wallpaper-Settings.extension"), .command(.quit)
    ]

    // MARK: - Entry rows

    @Test(arguments: CommandID.allCases)
    func aCommandLinksOnlyWhenItTakesAShortcut(_ command: CommandID) {
        if let action = command.hotKeyAction {
            #expect(Self.roundTrip(command.rawValue) == action)
        } else {
            #expect(DeepLink.url(forEntryID: command.rawValue, scheme: Self.scheme) == nil)
        }
    }

    @Test(arguments: namedActions)
    func anActionsEntryIDParsesBackToIt(_ action: HotKeyAction) {
        #expect(action.entryID.flatMap(HotKeyAction.init(entryID:)) == action)
    }

    @Test(arguments: unnamedActions)
    func anActionWithoutAnEntryIDHasNoLink(_ action: HotKeyAction) {
        #expect(action.entryID == nil)
    }

    @Test func aCommandsLinkReadsAsItsEntryID() {
        #expect(
            DeepLink.url(forEntryID: "command:clipboard-history", scheme: Self.scheme)?.absoluteString
                == "tinycast-mini://command/clipboard-history")
    }

    @Test func aLinkIsBuiltInTheSchemeItIsGiven() {
        #expect(
            DeepLink.url(forEntryID: "command:search-files", scheme: "tinycast-mini-dev")?.absoluteString
                == "tinycast-mini-dev://command/search-files")
    }

    @Test func schemeAndKindAreCaseInsensitive() {
        #expect(Self.resolve("TINYCAST-MINI://Command/clipboard-history") == .command(.clipboardHistory))
    }

    // MARK: - Refusals

    @Test(arguments: ["/Applications/Safari.app", "command:nope", "extension:demo/search"])
    func anEntryIDOutsideTheLinkableRowsHasNoLink(_ entryID: String) {
        #expect(DeepLink.url(forEntryID: entryID, scheme: Self.scheme) == nil)
    }

    @Test(arguments: [
        ("raycast://command/clipboard-history", "tinycast-mini"),
        ("tinycast-mini-dev://command/clipboard-history", "tinycast-mini"),
        ("tinycast-mini://command/clipboard-history", "tinycast-mini-dev"),
        ("tinycast-mini://extensions/demo/search", "tinycast-mini"),
        ("tinycast-mini://extensions/owner/demo/search?arguments=%7B%7D", "tinycast-mini")
    ])
    func aLinkThatIsNotThisBuildsBuiltInFallsThrough(_ link: String, _ scheme: String) {
        #expect(Self.parse(link, scheme: scheme) == nil)
    }

    @Test(arguments: ["tinycast-mini://command", "tinycast-mini://command/", "tinycast-mini://command/nope"])
    func aMissingOrUnknownCommandDoesNotResolve(_ link: String) {
        #expect(Self.resolve(link) == nil)
    }

    @Test(arguments: [
        "tinycast-mini://search/more", "tinycast-mini://settings", "tinycast-mini://settings/ai/providers",
        "tinycast-mini://note/a/b.md", "tinycast-mini://note/.", "tinycast-mini://note/..",
        "tinycast-mini://note/%2E%2E", "tinycast-mini://chat/nope", "tinycast-mini://window-size"
    ])
    func aMalformedRouteIsRefused(_ link: String) {
        #expect(Self.parse(link) == nil)
    }

    // MARK: - Routes

    @Test(arguments: [
        ("tinycast-mini://", DeepLink.launcher(fallbackText: nil)),
        ("tinycast-mini://search?fallbackText=2%2B2", .launcher(fallbackText: "2+2")),
        ("tinycast-mini://settings/Permissions", .settings(slug: "permissions")),
        ("tinycast-mini://command/clipboard-history", .entry(.command(.clipboardHistory), .none)),
        (
            "tinycast-mini://command/search-files?fallbackText=40",
            .entry(.command(.searchFiles), DeepLinkInput(fallbackText: "40"))
        )
    ])
    func aRouteParsesToItsDestination(_ link: String, _ expected: DeepLink) {
        #expect(Self.parse(link) == expected)
    }

    // MARK: - Input

    @Test(arguments: [("fallbackText=caf%C3%A9%20%F0%9F%98%80", "café 😀"), ("FALLBACKTEXT=hi", "hi")])
    func fallbackTextIsPercentDecodedUnderAnyCase(_ query: String, _ expected: String) throws {
        #expect(try #require(Self.input(query)).fallbackText == expected)
    }

    @Test(arguments: ["fallbackText=", "launchType=background"])
    func anEmptyOrUnknownParameterIsNoInput(_ query: String) throws {
        #expect(try #require(Self.input(query)).isEmpty)
    }

    @Test(arguments: [
        ("arguments=%7B%22Query%22%3A%22rust%22%7D", DeepLinkInput.Arguments.named(["Query": "rust"])),
        ("arguments=%5B%22a%22%2C%22b%22%5D", .positional(["a", "b"])),
        (
            "arguments=%7B%22n%22%3A3%2C%22x%22%3A1.5%2C%22b%22%3Atrue%2C%22z%22%3Anull%7D",
            .named(["n": "3", "x": "1.5", "b": "true", "z": ""])
        )
    ])
    func argumentsDecodeAsTheTextAFieldWouldHold(_ query: String, _ expected: DeepLinkInput.Arguments) throws
    {
        #expect(try #require(Self.input(query)).arguments == expected)
    }

    @Test(arguments: [
        ("context=%7B%22name%22%3A%22Docs%22%7D", DeepLinkInput.Context.fields(["name": "Docs"])),
        (
            "context=%5B%7B%22name%22%3A%22A%22%7D%2C%7B%22name%22%3A%22B%22%7D%5D",
            .list([["name": "A"], ["name": "B"]])
        )
    ])
    func contextIsAnObjectOrABatchOfThem(_ query: String, _ expected: DeepLinkInput.Context) throws {
        #expect(try #require(Self.input(query)).context == expected)
    }

    @Test(arguments: [
        "arguments=nope", "arguments=%7B%22a%22%3A%7B%7D%7D", "context=%5B%22a%22%5D",
        "context=%5B%7B%22a%22%3A%5B%5D%7D%5D",
        "fallbackText=" + String(repeating: "a", count: DeepLinkInput.maximumParameterBytes + 1)
    ])
    func malformedOrOversizedInputRefusesTheLink(_ query: String) {
        #expect(Self.input(query) == nil)
    }

    @Test func theCapCountsBytesSoCombiningMarksCannotHideInOneCharacter() {
        let marks = "a" + String(repeating: "\u{301}", count: DeepLinkInput.maximumParameterBytes)
        #expect(DeepLinkInput(queryItems: [URLQueryItem(name: "fallbackText", value: marks)]) == nil)
    }

    // MARK: - Field values

    @Test func positionalValuesFillFieldsInOrderAndDropExtras() {
        let input = DeepLinkInput(
            fallbackText: "ignored", arguments: .positional(["main", "fix", "x", "extra"]))
        #expect(
            input.fieldValues(names: Self.fieldNames, fieldID: Self.position)
                == ["$1": "main", "$2": "fix", "$3": "x"])
    }

    @Test func aNamedValueFillsOnlyTheFirstFieldOfThatName() {
        let input = DeepLinkInput(arguments: .named(["Branch": "main", "Other": "y"]))
        #expect(input.fieldValues(names: Self.fieldNames, fieldID: Self.position) == ["$1": "main"])
    }

    @Test func withoutArgumentsFallbackTextFillsTheFirstField() {
        let names = ["Query", "Site"]
        let input = DeepLinkInput(fallbackText: "rust")
        #expect(input.fieldValues(names: names, fieldID: { names[$0] }) == ["Query": "rust"])
    }

    @Test func noInputFillsNothing() {
        #expect(DeepLinkInput.none.fieldValues(names: Self.fieldNames, fieldID: Self.position).isEmpty)
    }

    // MARK: - Settings

    @Test func everySettingsTabHasASlugOfItsOwn() {
        let slugs = SettingsTab.allCases.map(\.slug)
        #expect(Set(slugs).count == slugs.count)
    }

    @Test func eachSlugOpensItsOwnTab() {
        for tab in SettingsTab.allCases {
            #expect(SettingsTab(slug: tab.slug) == tab, "settings/\(tab.slug)")
        }
    }

    @Test func anUnknownSlugOpensNothing() {
        #expect(SettingsTab(slug: "nope") == nil)
    }

    // MARK: - Encoding

    @Test(arguments: [
        DeepLinkInput(fallbackText: "a & b = c + d # é 😀 %20"),
        DeepLinkInput(arguments: .named(["Query": "x/y?z", "Site": ""])),
        DeepLinkInput(arguments: .positional(["a", "", "c"])),
        DeepLinkInput(context: .fields(["name": "Docs", "link": "https://a.b/?q=1"])),
        DeepLinkInput(fallbackText: "t", context: .list([["name": "A"], ["name": "B"]]))
    ])
    func aBuiltLinkReadsBackAsItsInput(_ input: DeepLinkInput) throws {
        let url = try #require(
            DeepLink.url(forEntryID: "command:search-files", scheme: Self.scheme, input: input))
        #expect(DeepLink(url: url, scheme: Self.scheme) == .entry(.command(.searchFiles), input))
    }

    @Test func aLinkWithNoInputHasNoQuery() throws {
        let url = try #require(DeepLink.url(forEntryID: "command:search-files", scheme: Self.scheme))
        #expect(url.query == nil)
    }

    @Test func aSummaryShowsTheInputAsItWasSent() {
        #expect(DeepLinkInput(arguments: .named(["q": "rust"])).summary == #"{"q":"rust"}"#)
    }

    @Test func aLongSummaryIsCut() {
        let summary = DeepLinkInput(fallbackText: String(repeating: "x", count: 500)).summary
        #expect(summary.count == 161)
        #expect(summary.hasSuffix("…"))
    }

    // MARK: - Consent

    @Test(arguments: [
        (HotKeyAction.command(.clipboardHistory), false),
        (.command(.settings), false),
        (.togglePalette, false),
        (.settingsPane(bundleID: "com.apple.Wallpaper-Settings.extension"), false),
        (.command(.pasteSequentially), true),
        (.command(.quit), true),
        (.app(bundleID: "com.apple.Safari"), true)
    ])
    func onlyAnActionThatReachesOutsideTinycastAsks(_ action: HotKeyAction, _ asks: Bool) {
        #expect(DeepLinkConsentPolicy.requiresConsent(action) == asks)
    }

    @Test func aScreenWithNoInputNeverAsks() {
        #expect(!DeepLinkConsentPolicy.requiresConsent(.command(.searchFiles), input: .none))
    }

    @Test func anyInputAsksSinceAPageChoseIt() {
        #expect(DeepLinkConsentPolicy.requiresConsent(.command(.searchFiles), input: Self.downloads))
    }

    @Test func aGrantWithInputNeverCoversTheRowWithout() {
        #expect(
            DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: Self.downloads)
                != DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: .none))
    }

    @Test func aGrantCoversOnlyItsExactInput() {
        #expect(
            DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: Self.downloads)
                != DeepLinkConsentPolicy.key(
                    entryID: Self.consentEntryID, input: DeepLinkInput(fallbackText: "~/")))
    }

    @Test func aKeyReadsBackEvenWithAQuestionMarkInAPath() throws {
        let key = DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: Self.downloads)
        let parts = try #require(DeepLinkConsentPolicy.parts(ofKey: key))
        #expect(parts.entryID == Self.consentEntryID)
        #expect(parts.input == Self.downloads)
    }

    @Test func aPlainKeyIsTheRowAlone() throws {
        let parts = try #require(DeepLinkConsentPolicy.parts(ofKey: "command:search-files"))
        #expect(parts.input == .none)
    }

    // MARK: - Helpers

    private static let fieldNames = ["Branch", "Message", "Branch"]
    private static let consentEntryID = "/Users/me/Apps/What?.app"
    private static let downloads = DeepLinkInput(fallbackText: "~/Downloads/")

    private static func position(_ index: Int) -> String { "$\(index + 1)" }

    private static func parse(_ link: String, scheme: String = scheme) -> DeepLink? {
        URL(string: link).flatMap { DeepLink(url: $0, scheme: scheme) }
    }

    private static func resolve(_ link: String) -> HotKeyAction? {
        guard case .entry(let action, _)? = parse(link) else { return nil }
        return action
    }

    private static func input(_ query: String) -> DeepLinkInput? {
        guard case .entry(_, let input)? = parse("tinycast-mini://command/clipboard-history?" + query) else {
            return nil
        }
        return input
    }

    private static func roundTrip(_ entryID: String) -> HotKeyAction? {
        guard let url = DeepLink.url(forEntryID: entryID, scheme: scheme),
            case .entry(let action, _)? = DeepLink(url: url, scheme: scheme)
        else { return nil }
        return action
    }
}
