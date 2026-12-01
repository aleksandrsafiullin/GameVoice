import Foundation
import SwiftUI
import ObjectiveC

// MARK: - UI language selection (independent of Subtitle Language / TTS)

/// In-app interface language. Independent of `SubtitleLanguage` (OCR/TTS).
enum AppUILanguage: String, CaseIterable, Identifiable, Codable {
    case system = "system"
    case english = "en"
    case russian = "ru"
    case spanish = "es"
    case french = "fr"
    case chinese = "zh-Hans"
    case arabic = "ar"

    var id: String { rawValue }

    /// Endonym (or fixed "System") — never run through localization.
    var endonym: String {
        switch self {
        case .system:  return "System"
        case .english: return "English"
        case .russian: return "Русский"
        case .spanish: return "Español"
        case .french:  return "Français"
        case .chinese: return "中文"
        case .arabic:  return "العربية"
        }
    }

    /// Bundled `.lproj` code; `nil` means follow system preferred languages.
    var languageCode: String? {
        switch self {
        case .system: return nil
        case .english, .russian, .spanish, .french, .chinese, .arabic:
            return rawValue
        }
    }

    var isRTL: Bool { self == .arabic }
}

// MARK: - Resolver (pure; unit-tested)

enum AppUILanguageResolver {
    static let bundledCodes = ["en", "ar", "es", "fr", "zh-Hans", "ru"]
    static let defaultsKey = "AppUILanguage_v1"

    /// Chosen code → concrete bundled language; System → best match of preferred, else `en`.
    static func resolvedCode(
        for selection: AppUILanguage,
        preferredLanguages: [String]
    ) -> String {
        if let code = selection.languageCode {
            return code
        }
        return matchBundled(preferredLanguages) ?? "en"
    }

    /// Map `Locale.preferredLanguages`-style tags onto a shipped `.lproj`.
    static func matchBundled(_ preferredLanguages: [String]) -> String? {
        for pref in preferredLanguages {
            if let match = matchOne(pref) { return match }
        }
        return nil
    }

    private static func matchOne(_ pref: String) -> String? {
        if bundledCodes.contains(pref) { return pref }
        for code in bundledCodes where pref == code || pref.hasPrefix(code + "-") {
            return code
        }
        let locale = Locale(identifier: pref)
        if let lang = locale.language.languageCode?.identifier {
            if lang == "zh" { return bundledCodes.contains("zh-Hans") ? "zh-Hans" : nil }
            if bundledCodes.contains(lang) { return lang }
        }
        return nil
    }

    /// `.lproj` Bundle for the resolved code, falling back to `en`, then `appBundle`.
    static func stringsBundle(
        for selection: AppUILanguage,
        appBundle: Bundle,
        preferredLanguages: [String]
    ) -> Bundle {
        let code = resolvedCode(for: selection, preferredLanguages: preferredLanguages)
        if let path = appBundle.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        if let path = appBundle.path(forResource: "en", ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return appBundle
    }
}

// MARK: - Live Bundle.main override

/// Routes `Bundle.main.localizedString` (and thus `String(localized:)` /
/// `NSLocalizedString`) through the chosen `.lproj` without restarting.
enum AppLanguageBundleOverride {
    fileprivate(set) static var current: Bundle?
    private static var didSwizzle = false

    static func apply(languageCode: String?, appBundle: Bundle = .main) {
        installIfNeeded(on: appBundle)
        if let languageCode,
           let path = appBundle.path(forResource: languageCode, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            current = bundle
        } else {
            // System: clear override so Bundle uses AppleLanguages / preferred.
            current = nil
        }
    }

    private static func installIfNeeded(on appBundle: Bundle) {
        guard !didSwizzle else { return }
        object_setClass(appBundle, LanguageAwareBundle.self)
        didSwizzle = true
    }
}

private final class LanguageAwareBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let override = AppLanguageBundleOverride.current {
            return override.localizedString(forKey: key, value: value, table: tableName)
        }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }
}

// MARK: - Observable store

@MainActor
final class AppLanguageStore: ObservableObject {
    @Published var selection: AppUILanguage {
        didSet {
            guard oldValue != selection else { return }
            defaults.set(selection.rawValue, forKey: AppUILanguageResolver.defaultsKey)
            applyOverride()
        }
    }

    private let defaults: UserDefaults

    init(
        defaults: UserDefaults = .standard,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) {
        self.defaults = defaults
        var initial = defaults.string(forKey: AppUILanguageResolver.defaultsKey) ?? AppUILanguage.system.rawValue
#if DEBUG
        if let forced = ScreenshotMode.forcedUILanguageCode,
           AppUILanguage(rawValue: forced) != nil {
            initial = forced
            defaults.set(forced, forKey: AppUILanguageResolver.defaultsKey)
        }
#endif
        selection = AppUILanguage(rawValue: initial) ?? .system
        self.preferredLanguages = preferredLanguages
        applyOverride()
    }

    /// Injected for tests; production uses `Locale.preferredLanguages`.
    var preferredLanguages: [String]

    var resolvedLanguageCode: String {
        AppUILanguageResolver.resolvedCode(for: selection, preferredLanguages: preferredLanguages)
    }

    var locale: Locale {
        Locale(identifier: resolvedLanguageCode)
    }

    var layoutDirection: LayoutDirection {
        // RTL when the *resolved* UI language is Arabic (explicit or via System).
        resolvedLanguageCode == "ar" || resolvedLanguageCode.hasPrefix("ar-")
            ? .rightToLeft
            : .leftToRight
    }

    var stringsBundle: Bundle {
        AppUILanguageResolver.stringsBundle(
            for: selection,
            appBundle: .main,
            preferredLanguages: preferredLanguages
        )
    }

    private func applyOverride() {
        // Only pin Bundle when user picked a concrete language; System stays nil.
        AppLanguageBundleOverride.apply(languageCode: selection.languageCode)
    }
}
