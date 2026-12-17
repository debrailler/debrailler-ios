import BrailleTranslation
import Foundation
import os
import SwiftUI
import UIKit

enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    var id: Self { self }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var uiInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    var labelKey: StaticString {
        switch self {
        case .system: "theme.system"
        case .light: "theme.light"
        case .dark: "theme.dark"
        }
    }

    var defaultLabel: String.LocalizationValue {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    func localizedLabel(locale: Locale) -> String {
        AppLocale.string(labelKey, defaultValue: defaultLabel, locale: locale)
    }
}

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case russian = "ru"
    case german = "de"
    case chineseSimplified = "zh-Hans"

    var id: Self { self }

    var localeIdentifier: String? {
        self == .system ? nil : rawValue
    }

    /// Native language name (autonym) so users can always identify their language.
    var nativeName: String? {
        switch self {
        case .system: nil
        case .english: "English"
        case .russian: "Русский"
        case .german: "Deutsch"
        case .chineseSimplified: "简体中文"
        }
    }

    private var localizedNameKey: StaticString {
        switch self {
        case .system: "language.system"
        case .english: "language.english"
        case .russian: "language.russian"
        case .german: "language.german"
        case .chineseSimplified: "language.chineseSimplified"
        }
    }

    private var defaultLocalizedName: String.LocalizationValue {
        switch self {
        case .system: "System"
        case .english: "English"
        case .russian: "Russian"
        case .german: "German"
        case .chineseSimplified: "Chinese (Simplified)"
        }
    }

    func displayName(in locale: Locale) -> String {
        nativeName ?? AppLocale.string("language.system", defaultValue: "System", locale: locale)
    }

    func localizedSubtitle(in locale: Locale) -> String? {
        switch self {
        case .system:
            return AppLocale.string("Follows device language", locale: locale)
        case .english, .russian, .german, .chineseSimplified:
            let localized = AppLocale.string(localizedNameKey, defaultValue: defaultLocalizedName, locale: locale)
            return localized == nativeName ? nil : localized
        }
    }
}

enum AppLocale {
    private static let lock = OSAllocatedUnfairLock<Locale>(initialState: .autoupdatingCurrent)

    static var current: Locale {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }

    static func resolvedLocale(for language: AppLanguage) -> Locale {
        if let identifier = language.localeIdentifier {
            return Locale(identifier: identifier)
        }
        return .autoupdatingCurrent
    }

    static func string(_ value: String.LocalizationValue, locale: Locale? = nil) -> String {
        let activeLocale = locale ?? current
        let resource = LocalizedStringResource(value, locale: activeLocale, bundle: .main)
        return String(localized: resource)
    }

    static func string(_ key: StaticString, defaultValue: String.LocalizationValue, locale: Locale? = nil) -> String {
        let activeLocale = locale ?? current
        let resource = LocalizedStringResource(key, defaultValue: defaultValue, locale: activeLocale, bundle: .main)
        return String(localized: resource)
    }
}

extension PageOrientation {
    func localizedLabel(locale: Locale) -> String {
        let label: String.LocalizationValue = switch self {
        case .automatic: "Auto (0° or 180°)"
        case .original: "Original"
        case .right: "90° right"
        case .halfTurn: "180°"
        case .left: "90° left"
        }
        return AppLocale.string(label, locale: locale)
    }
}

extension PageSideMode {
    var labelKey: String.LocalizationValue {
        switch self {
        case .unknown: "Not set"
        case .single: "Single-sided"
        case .double: "Double-sided"
        }
    }

    func localizedLabel(locale: Locale) -> String {
        AppLocale.string(labelKey, locale: locale)
    }
}

extension BrailleLanguage {
    func localizedLabel(locale: Locale) -> String {
        let name = locale.localizedString(forLanguageCode: rawValue) ?? rawValue
        guard locale.language.languageCode == .russian else { return name }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}

extension BrailleTable {
    /// The containing section or submenu already names the language.
    func optionLabel(locale: Locale) -> String {
        let variant: String.LocalizationValue
        switch self {
        case .russian, .spanish: return localizedLabel(locale: locale)
        case .englishUncontracted, .frenchUncontracted: variant = "Uncontracted"
        case .englishContracted, .frenchContracted: variant = "Contracted"
        case .german: return AppLocale.string("braille.variant.germanUncontracted", defaultValue: "Uncontracted", locale: locale)
        case .germanPartiallyContracted: variant = "Partially contracted"
        case .chinesePinyin: variant = "Pinyin"
        case .chineseSimplified:
            variant = BrailleTranslator.hasHanziLexicon ? "Simplified" : "Simplified (Pinyin fallback)"
        case .chineseTwoCellPinyin: variant = "Two-cell (Pinyin)"
        case .chineseTwoCellSimplified:
            variant = BrailleTranslator.hasHanziLexicon ? "Two-cell (Simplified)" : "Two-cell Simplified (Pinyin fallback)"
        }
        return AppLocale.string(variant, locale: locale)
    }

    private var labelKey: StaticString {
        switch self {
        case .russian: "braille.russian"
        case .englishUncontracted: "braille.englishUncontracted"
        case .englishContracted: "braille.englishContracted"
        case .german: "braille.german"
        case .germanPartiallyContracted: "braille.germanPartiallyContracted"
        case .frenchUncontracted: "braille.frenchUncontracted"
        case .frenchContracted: "braille.frenchContracted"
        case .spanish: "braille.spanish"
        case .chinesePinyin: "braille.chinesePinyin"
        case .chineseSimplified: "braille.chineseSimplified"
        case .chineseTwoCellPinyin: "braille.chineseTwoCellPinyin"
        case .chineseTwoCellSimplified: "braille.chineseTwoCellSimplified"
        }
    }

    private var defaultLabel: String.LocalizationValue {
        switch self {
        case .russian: "Russian"
        case .englishUncontracted: "English (uncontracted)"
        case .englishContracted: "English (contracted)"
        case .german: "German (uncontracted)"
        case .germanPartiallyContracted: "German (partially contracted)"
        case .frenchUncontracted: "French (uncontracted)"
        case .frenchContracted: "French (contracted)"
        case .spanish: "Spanish"
        case .chinesePinyin: "Chinese (Pinyin)"
        case .chineseSimplified: "Chinese (Simplified)"
        case .chineseTwoCellPinyin: "Chinese two-cell (Pinyin)"
        case .chineseTwoCellSimplified: "Chinese two-cell (Simplified)"
        }
    }

    func localizedLabel(locale: Locale) -> String {
        if !BrailleTranslator.hasHanziLexicon {
            switch self {
            case .chineseSimplified:
                return AppLocale.string("Chinese Simplified (Pinyin fallback)", locale: locale)
            case .chineseTwoCellSimplified:
                return AppLocale.string("Chinese two-cell Simplified (Pinyin fallback)", locale: locale)
            default: break
            }
        }
        return AppLocale.string(labelKey, defaultValue: defaultLabel, locale: locale)
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let themeKey = "appTheme"
    static let defaultBrailleTableKey = "defaultBrailleTable"
    static let legacyBrailleTableKey = "brailleTable"
    static let defaultPageSideKey = "defaultPageSide"
    static let languageKey = "appLanguage"

    private let defaults: UserDefaults

    @Published var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Self.themeKey)
            applyWindowInterfaceStyle()
        }
    }

    @Published var defaultBrailleTable: BrailleTable {
        didSet {
            defaults.set(defaultBrailleTable.rawValue, forKey: Self.defaultBrailleTableKey)
        }
    }

    @Published var defaultPageSide: PageSideMode {
        didSet {
            defaults.set(defaultPageSide.rawValue, forKey: Self.defaultPageSideKey)
        }
    }

    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: Self.languageKey)
            AppLocale.current = resolvedLocale
        }
    }

    var resolvedLocale: Locale {
        AppLocale.resolvedLocale(for: language)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedTheme = defaults.string(forKey: Self.themeKey).flatMap(AppTheme.init(rawValue:)) ?? .system
        let storedTable = defaults.string(forKey: Self.defaultBrailleTableKey).flatMap(BrailleTable.init(rawValue:))
            ?? defaults.string(forKey: Self.legacyBrailleTableKey).flatMap(BrailleTable.init(rawValue:))
            ?? .russian
        let storedSide = defaults.string(forKey: Self.defaultPageSideKey).flatMap(PageSideMode.init(rawValue:))
            ?? .unknown
        let storedLanguage = defaults.string(forKey: Self.languageKey).flatMap(AppLanguage.init(rawValue:))
            ?? .system

        self.theme = storedTheme
        self.defaultBrailleTable = storedTable
        self.defaultPageSide = storedSide
        self.language = storedLanguage

        AppLocale.current = AppLocale.resolvedLocale(for: storedLanguage)
        applyWindowInterfaceStyle()
    }

    func applyWindowInterfaceStyle() {
        let style = theme.uiInterfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: themeKey)
        defaults.removeObject(forKey: defaultBrailleTableKey)
        defaults.removeObject(forKey: legacyBrailleTableKey)
        defaults.removeObject(forKey: defaultPageSideKey)
        defaults.removeObject(forKey: languageKey)
    }
}
