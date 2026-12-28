import Foundation
import Testing

@testable import Tinycast

struct LanguageTests {
    struct Reading: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let stored: [String]?
        var system: [String] = []
        let language: AppLanguage
    }

    struct ContextualLabel: CustomTestStringConvertible, Sendable {
        let key: String
        let source: String
        var overrides: [String: String] = [:]

        var testDescription: String { key }
    }

    static let readings = [
        Reading(testDescription: "nothing stored", stored: nil, language: .english),
        Reading(testDescription: "an empty list", stored: [], language: .english),
        Reading(testDescription: "a fresh installation", stored: nil, system: ["fr-FR"], language: .french),
        Reading(
            testDescription: "an unsupported system language", stored: nil, system: ["it-IT", "fr-FR"],
            language: .english),
        Reading(
            testDescription: "a stored choice over the system", stored: ["de"], system: ["fr-FR"],
            language: .german),
        Reading(testDescription: "an empty stored choice", stored: [], system: ["fr-FR"], language: .english),
        Reading(testDescription: "de-DE", stored: ["de-DE"], language: .german),
        Reading(testDescription: "pt-BR", stored: ["pt-BR"], language: .portuguese),
        Reading(testDescription: "pt-PT", stored: ["pt-PT"], language: .portuguese),
        Reading(testDescription: "zh-Hans-CN", stored: ["zh-Hans-CN"], language: .chineseSimplified),
        Reading(testDescription: "an unshipped language", stored: ["it"], language: .english)
    ]

    static let delays: [AppLanguage: (one: String, two: String)] = [
        .english: ("After 1 second", "After 2 seconds"), .german: ("Nach 1 Sekunde", "Nach 2 Sekunden"),
        .spanish: ("Después de 1 segundo", "Después de 2 segundos"),
        .french: ("Après 1 seconde", "Après 2 secondes"), .japanese: ("1秒後", "2秒後"),
        .korean: ("1초 후", "2초 후"), .portuguese: ("Após 1 segundo", "Após 2 segundos"),
        .russian: ("Через 1 секунду", "Через 2 секунды"), .chineseSimplified: ("1 秒后", "2 秒后")
    ]

    static let rootSearchTerms: [(key: String, french: String)] = [
        ("Pop to Root Search", "Revenir à la recherche principale"),
        ("Close window and pop to root", "Fermer la fenêtre et revenir à la recherche principale"),
        (
            "Esc to go back or ⌘ Esc to go to root search",
            "Échap pour revenir en arrière ou ⌘ Échap pour revenir à la recherche principale"
        ),
        (
            "Esc to close or ⌘ Esc to go to root search",
            "Échap pour fermer ou ⌘ Échap pour revenir à la recherche principale"
        )
    ]

    static let contextualLabels = [
        ContextualLabel(
            key: "applications-empty", source: "Nothing here yet.",
            overrides: ["fr": "Aucune application à afficher."]),
        ContextualLabel(
            key: "system-settings-empty", source: "Nothing here yet.",
            overrides: ["fr": "Aucun réglage système à afficher."])
    ]

    static let frenchLabels = [
        ("Medium", "Moyenne"), ("High", "Élevée"), ("Light", "Clair"), ("Dark", "Sombre"),
        ("Pinned", "Épinglés"), ("Off", "Désactivé")
    ]

    // MARK: Reading a stored list

    @Test(arguments: readings)
    func aStoredListReadsBackAsItsChoice(_ reading: Reading) {
        #expect(
            AppLanguage(storedPreferences: reading.stored, systemPreferences: reading.system)
                == reading.language)
    }

    @Test(arguments: AppLanguage.allCases)
    func aFreshInstallationSupportsEachLanguage(_ language: AppLanguage) {
        #expect(AppLanguage(storedPreferences: nil, systemPreferences: [language.rawValue]) == language)
    }

    @Test(arguments: AppLanguage.allCases)
    func eachLanguageRoundTrips(_ language: AppLanguage) {
        #expect(AppLanguage(storedPreferences: [language.rawValue]) == language)
    }

    @Test(arguments: AppLanguage.allCases)
    func eachChoiceLaunchesIntoItsOwnLocalization(_ language: AppLanguage) {
        let shipped = ["en", "de", "es", "fr", "ja", "ko", "pt", "ru", "zh-Hans"]
        #expect(
            Bundle.preferredLocalizations(from: shipped, forPreferences: [language.rawValue]).first
                == language.rawValue)
    }

    @Test func everyLanguageNamesItselfDistinctly() {
        #expect(Set(AppLanguage.allCases.map(\.title)).count == AppLanguage.allCases.count)
    }

    @Test func anUnknownRawValueIsRejected() {
        #expect(AppLanguage(rawValue: "klingon") == nil)
    }

    // MARK: The shipped catalogs

    @Test(arguments: AppLanguage.allCases)
    func pluralFormsAreSelectedAtRuntime(_ language: AppLanguage) throws {
        let (one, two) = try #require(Self.delays[language], "every language has plural forms to check")
        let bundle = try Self.strings(for: language)
        let locale = Locale(identifier: language.rawValue)
        let (single, pair) = (1, 2)
        #expect(String(localized: "After \(single) seconds", bundle: bundle, locale: locale) == one)
        #expect(String(localized: "After \(pair) seconds", bundle: bundle, locale: locale) == two)
    }

    @Test(arguments: [AppLanguage.english, .french], rootSearchTerms)
    func rootSearchTerminologyIsPreserved(
        _ language: AppLanguage, _ term: (key: String, french: String)
    ) throws {
        let label = try Self.strings(for: language).localizedString(forKey: term.key, value: nil, table: nil)
        #expect(label == (language == .french ? term.french : term.key))
    }

    @Test(arguments: AppLanguage.allCases, contextualLabels)
    func aContextualKeyResolvesInItsContext(_ language: AppLanguage, _ label: ContextualLabel) throws {
        let bundle = try Self.strings(for: language)
        let expected =
            label.overrides[language.rawValue]
            ?? bundle.localizedString(forKey: label.source, value: nil, table: nil)
        #expect(bundle.localizedString(forKey: label.key, value: nil, table: nil) == expected)
    }

    @Test(arguments: frenchLabels)
    func aFrenchLabelResolvesInItsContext(_ key: String, _ french: String) throws {
        #expect(try Self.strings(for: .french).localizedString(forKey: key, value: nil, table: nil) == french)
    }

    @Test(arguments: [(5, "Через 5 секунд"), (21, "Через 21 секунду")])
    func russianSelectsManyAndOneByItsOwnRules(_ count: Int, _ expected: String) throws {
        let text = String(
            localized: "After \(count) seconds", bundle: try Self.strings(for: .russian),
            locale: Locale(identifier: "ru"))
        #expect(text == expected)
    }

    /// The app's own compiled tables for one language, which stand in for a launch into it.
    private static func strings(for language: AppLanguage) throws -> Bundle {
        let table = try #require(Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"))
        return try #require(Bundle(url: table))
    }
}
