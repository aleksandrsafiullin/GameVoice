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

// MARK: - Live localization (explicit .lproj lookup)
//
// Root cause of the device bug: `String(localized:)` / String Catalog lookup follows
// system preferred languages and does **not** reliably go through a Bundle.main
// `localizedString(forKey:)` swizzle on current iOS. Pinning AppleLanguages alone
// is also flaky without relaunch. Every UI string must resolve via `L10n.t`, which
// reads the chosen `.lproj` Bundle directly.

enum AppLanguageBundleOverride {
    /// Active `.lproj` (nil = System → prefer AppleLanguages / Bundle.main).
    private(set) static var current: Bundle?
    /// App bundle that owns the `.lproj` folders (usually `.main` on device).
    private(set) static var appBundle: Bundle = .main
    private static let appleLanguagesKey = "AppleLanguages"

    static func apply(languageCode: String?, appBundle: Bundle = .main) {
        self.appBundle = appBundle
        if let languageCode,
           let path = appBundle.path(forResource: languageCode, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            current = bundle
            // Helps Bundle.preferredLocalizations / some system APIs; L10n does not rely on it.
            UserDefaults.standard.set([languageCode], forKey: appleLanguagesKey)
        } else {
            current = nil
            UserDefaults.standard.removeObject(forKey: appleLanguagesKey)
        }
    }

    /// Bundle used for string lookup right now.
    static func activeStringsBundle(
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> Bundle {
        if let current { return current }
        return AppUILanguageResolver.stringsBundle(
            for: .system,
            appBundle: appBundle,
            preferredLanguages: preferredLanguages
        )
    }
}

/// In-app localization entry point — always hits the pinned `.lproj`.
enum L10n {
    static func t(_ key: String) -> String {
        let bundle = AppLanguageBundleOverride.activeStringsBundle()
        let value = bundle.localizedString(forKey: key, value: "<<<MISSING>>>", table: nil)
        if value != "<<<MISSING>>>" { return value }
        // Fall back to main / catalog so missing keys still show something.
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: arguments)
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
        preferredLanguages: [String] = Locale.preferredLanguages,
        appBundle: Bundle = .main
    ) {
        self.defaults = defaults
        self.appBundle = appBundle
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
    private let appBundle: Bundle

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
            appBundle: appBundle,
            preferredLanguages: preferredLanguages
        )
    }

    private func applyOverride() {
        // Only pin Bundle when user picked a concrete language; System stays nil override.
        AppLanguageBundleOverride.apply(languageCode: selection.languageCode, appBundle: appBundle)
    }
}
