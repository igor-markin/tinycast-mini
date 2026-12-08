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

    static let clips: [AppLanguage: (one: String, two: String)] = [
        .english: ("1 clip", "2 clips"), .german: ("1 Clip", "2 Clips"),
        .spanish: ("1 recorte", "2 recortes"), .french: ("1 clip", "2 clips"),
        .japanese: ("1件のクリップ", "2件のクリップ"), .korean: ("클립 1개", "클립 2개"),
        .portuguese: ("1 clipe", "2 clipes"), .russian: ("1 фрагмент", "2 фрагмента"),
        .chineseSimplified: ("1 条剪贴内容", "2 条剪贴内容")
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
            overrides: ["fr": "Aucun réglage système à afficher."]),
        ContextualLabel(key: "unit-category-time", source: "Time", overrides: ["fr": "Durée"]),
        ContextualLabel(
            key: "emoji-skin-tone-light", source: "Light",
            overrides: ["fr": "Claire", "ja": "明るい", "ko": "밝은 피부색", "ru": "Светлый"]),
        ContextualLabel(
            key: "emoji-skin-tone-medium", source: "Medium",
            overrides: [
                "es": "Medio", "ja": "中間", "ko": "중간 피부색", "pt": "Médio", "ru": "Средний", "zh-Hans": "中等"
            ]),
        ContextualLabel(
            key: "emoji-skin-tone-dark", source: "Dark",
            overrides: ["fr": "Foncée", "ja": "濃い", "ko": "어두운 피부색", "ru": "Тёмный"])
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
        let (one, two) = try #require(Self.clips[language], "every language has plural forms to check")
        let bundle = try Self.strings(for: language)
        let locale = Locale(identifier: language.rawValue)
        let (single, pair) = (1, 2)
        #expect(String(localized: "\(single) clips", bundle: bundle, locale: locale) == one)
        #expect(String(localized: "\(pair) clips", bundle: bundle, locale: locale) == two)
    }

    @Test(arguments: AppLanguage.allCases)
    func mixedStringAndCountArgumentsSurviveTranslation(_ language: AppLanguage) throws {
        let bundle = try Self.strings(for: language)
        let message = "Unknown key"
        let count = 3
        let text = String(
            localized: "settings.json: \(message) (+\(count) more)", bundle: bundle,
            locale: Locale(identifier: language.rawValue))
        #expect(text.contains(message))
        #expect(text.contains("3"))
        #expect(!text.contains("%@"))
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

    /// The plural follows the total, argument 2, not the selected count printed before it.
    @Test(arguments: [
        (AppLanguage.english, 1, 2, "1 of 2 files selected · 5 MB"),
        (.english, 2, 1, "2 of 1 file selected · 5 MB"),
        (.russian, 1, 5, "Выбрано 1 из 5 файлов · 5 MB"),
        (.russian, 5, 1, "Выбрано 5 из 1 файла · 5 MB")
    ])
    func pluralSubstitutionsFollowTheirOwnArgument(
        _ language: AppLanguage, _ selected: Int, _ total: Int, _ expected: String
    ) throws {
        let size = "5 MB"
        let text = String(
            localized: "\(selected) of \(total) files selected · \(size)",
            bundle: try Self.strings(for: language), locale: Locale(identifier: language.rawValue))
        #expect(text == expected)
    }

    @Test(arguments: [(5, "5 фрагментов"), (21, "21 фрагмент")])
    func russianSelectsManyAndOneByItsOwnRules(_ count: Int, _ expected: String) throws {
        let text = String(
            localized: "\(count) clips", bundle: try Self.strings(for: .russian),
            locale: Locale(identifier: "ru"))
        #expect(text == expected)
    }

    /// The app's own compiled tables for one language, which stand in for a launch into it.
    private static func strings(for language: AppLanguage) throws -> Bundle {
        let table = try #require(Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"))
        return try #require(Bundle(url: table))
    }
}
