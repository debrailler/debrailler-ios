import BrailleTranslation
import XCTest
@testable import Debrailler

final class SettingsTests: XCTestCase {
    private func makeDefaults(_ name: String = #function) -> UserDefaults {
        let suite = "org.debrailler.research.tests.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    @MainActor
    func testDefaultsAndPersistenceAcrossInstances() {
        let defaults = makeDefaults()
        let initial = AppSettings(defaults: defaults)
        XCTAssertEqual(initial.theme, .system)
        XCTAssertEqual(initial.defaultBrailleTable, .russian)
        XCTAssertEqual(initial.defaultPageSide, .unknown)
        XCTAssertEqual(initial.language, .system)

        initial.theme = .dark
        initial.defaultBrailleTable = .chineseSimplified
        initial.defaultPageSide = .double
        initial.language = .chineseSimplified

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.theme, .dark)
        XCTAssertEqual(reloaded.defaultBrailleTable, .chineseSimplified)
        XCTAssertEqual(reloaded.defaultPageSide, .double)
        XCTAssertEqual(reloaded.language, .chineseSimplified)
        XCTAssertEqual(reloaded.resolvedLocale.identifier, "zh-Hans")
    }

    @MainActor
    func testLegacyBrailleTablePreferenceMigratesWhenNewKeyIsUnset() {
        let defaults = makeDefaults()
        defaults.set(BrailleTable.german.rawValue, forKey: AppSettings.legacyBrailleTableKey)
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.defaultBrailleTable, .german)
    }

    func testAllSupportedLocalesResolveSettingsAndDomainStrings() {
        let locales: [(AppLanguage, String)] = [
            (.english, "en"),
            (.russian, "ru"),
            (.german, "de"),
            (.chineseSimplified, "zh-Hans")
        ]

        for (language, identifier) in locales {
            let locale = Locale(identifier: identifier)
            XCTAssertEqual(AppLocale.resolvedLocale(for: language).identifier, identifier)

            for theme in AppTheme.allCases {
                let text = theme.localizedLabel(locale: locale)
                XCTAssertFalse(text.isEmpty, "\(identifier) \(theme)")
                XCTAssertFalse(text.hasPrefix("theme."), "\(identifier) leaked key: \(text)")
            }

            for table in BrailleTable.allCases {
                let text = table.localizedLabel(locale: locale)
                XCTAssertFalse(text.isEmpty, "\(identifier) \(table)")
                XCTAssertFalse(text.hasPrefix("braille."), "\(identifier) leaked key: \(text)")
            }

            for mode in PageSideMode.allCases {
                let text = mode.localizedLabel(locale: locale)
                XCTAssertFalse(text.isEmpty, "\(identifier) \(mode)")
            }

            for cue in CaptureCue.allCases {
                XCTAssertFalse(cue.title(locale: locale).isEmpty, "\(identifier) \(cue)")
                XCTAssertFalse(cue.detail(locale: locale).isEmpty, "\(identifier) \(cue)")
            }
        }

        // Verify distinct translations across all four languages.
        let titles = locales.map { AppLocale.string("Translate Braille", locale: Locale(identifier: $0.1)) }
        XCTAssertEqual(Set(titles).count, 4, "Expected distinct translations for Translate Braille: \(titles)")

        let lightThemeRu = AppTheme.light.localizedLabel(locale: Locale(identifier: "ru"))
        let lightStepRu = AppLocale.string("capture.step.light", defaultValue: "Light", locale: Locale(identifier: "ru"))
        XCTAssertEqual(lightThemeRu, "Светлая")
        XCTAssertEqual(lightStepRu, "Свет")

        let lightThemeZh = AppTheme.light.localizedLabel(locale: Locale(identifier: "zh-Hans"))
        let lightStepZh = AppLocale.string("capture.step.light", defaultValue: "Light", locale: Locale(identifier: "zh-Hans"))
        XCTAssertEqual(lightThemeZh, "浅色")
        XCTAssertEqual(lightStepZh, "光线")

        XCTAssertEqual(AppLocale.string("Settings", locale: Locale(identifier: "de")), "Einstellungen")
        XCTAssertEqual(AppLocale.string("Settings", locale: Locale(identifier: "ru")), "Настройки")
        XCTAssertEqual(AppLocale.string("Settings", locale: Locale(identifier: "zh-Hans")), "设置")
    }

    func testRussianBrailleLanguageHeadingsAndOptions() {
        let locale = Locale(identifier: "ru_RU")
        let languages = BrailleLanguage.allCases
        XCTAssertEqual(languages.map { $0.localizedLabel(locale: locale) },
                       ["Русский", "Английский", "Немецкий", "Французский", "Испанский", "Китайский"])
        for language in languages {
            let options = language.tables.map { $0.optionLabel(locale: locale) }
            XCTAssertEqual(Set(options).count, options.count)
        }
    }
}
