import XCTest
@testable import GameVoiceApp

final class AppUILanguageTests: XCTestCase {

    func testResolvedCode_explicitLanguages() {
        for lang in AppUILanguage.allCases where lang != .system {
            let code = AppUILanguageResolver.resolvedCode(
                for: lang,
                preferredLanguages: ["de-DE"]
            )
            XCTAssertEqual(code, lang.rawValue, "Explicit \(lang) should ignore preferred")
        }
    }

    func testResolvedCode_systemUsesPreferredBundled() {
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: ["ru-RU", "en-US"]),
            "ru"
        )
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: ["es-MX"]),
            "es"
        )
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: ["zh-Hans-CN"]),
            "zh-Hans"
        )
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: ["zh-CN"]),
            "zh-Hans"
        )
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: ["ar-SA"]),
            "ar"
        )
    }

    func testResolvedCode_systemFallsBackToEnglish() {
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: ["de-DE", "ja-JP"]),
            "en"
        )
        XCTAssertEqual(
            AppUILanguageResolver.resolvedCode(for: .system, preferredLanguages: []),
            "en"
        )
    }

    func testStringsBundle_chosenCodePointsAtLproj() {
        let appBundle = Bundle(for: AppViewModel.self)
        for lang in [AppUILanguage.russian, .english, .arabic, .chinese] {
            let bundle = AppUILanguageResolver.stringsBundle(
                for: lang,
                appBundle: appBundle,
                preferredLanguages: ["en-US"]
            )
            let expected = lang.rawValue
            XCTAssertTrue(
                bundle.bundlePath.hasSuffix("\(expected).lproj")
                    || bundle.bundlePath.contains("/\(expected).lproj"),
                "Expected \(expected).lproj, got \(bundle.bundlePath)"
            )
            // Spot-check a known key resolves in that bundle.
            let value = bundle.localizedString(forKey: "Settings", value: "<<<MISSING>>>", table: nil)
            XCTAssertNotEqual(value, "<<<MISSING>>>", "\(expected): Settings missing")
            if lang == .russian {
                XCTAssertEqual(value, "Настройки")
            }
            if lang == .english {
                XCTAssertEqual(value, "Settings")
            }
        }
    }

    func testStringsBundle_systemUsesPreferred() {
        let appBundle = Bundle(for: AppViewModel.self)
        let bundle = AppUILanguageResolver.stringsBundle(
            for: .system,
            appBundle: appBundle,
            preferredLanguages: ["fr-FR"]
        )
        XCTAssertTrue(bundle.bundlePath.contains("fr.lproj"), bundle.bundlePath)
        let value = bundle.localizedString(forKey: "Settings", value: "<<<MISSING>>>", table: nil)
        XCTAssertEqual(value, "Paramètres")
    }

    func testEndonymsAreFixedAndNonEmpty() {
        let expected: [AppUILanguage: String] = [
            .system: "System",
            .english: "English",
            .russian: "Русский",
            .spanish: "Español",
            .french: "Français",
            .chinese: "中文",
            .arabic: "العربية",
        ]
        for (lang, endonym) in expected {
            XCTAssertEqual(lang.endonym, endonym)
        }
    }

    func testArabicSelectionIsRTLFlag() {
        XCTAssertTrue(AppUILanguage.arabic.isRTL)
        XCTAssertFalse(AppUILanguage.russian.isRTL)
        XCTAssertFalse(AppUILanguage.system.isRTL)
    }

    /// Live in-app switch must change a known UI string without relaunch.
    /// Uses L10n.t + pinned .lproj (the device path), not String(localized:).
    @MainActor
    func testLiveLanguageSwitchChangesKnownString() {
        let suite = "AppUILanguageTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let appBundle = Bundle(for: AppViewModel.self)

        let store = AppLanguageStore(
            defaults: defaults,
            preferredLanguages: ["ru-RU"],
            appBundle: appBundle
        )

        store.selection = .russian
        XCTAssertEqual(L10n.t("Settings"), "Настройки")
        XCTAssertEqual(L10n.t("Start"), "Старт")

        store.selection = .english
        XCTAssertEqual(L10n.t("Settings"), "Settings")
        XCTAssertEqual(L10n.t("Start"), "Start")

        store.selection = .french
        XCTAssertEqual(L10n.t("Settings"), "Paramètres")
    }
}
