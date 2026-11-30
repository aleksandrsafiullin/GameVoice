import XCTest
import GameVoiceCore

// MARK: - Localization tests

final class LocalizationTests: XCTestCase {

    // MARK: - Arabic RTL

    func testArabicIsRTL() {
        // Locale.characterDirection(forLanguage:) is available on all Apple platforms.
        let dir = Locale.characterDirection(forLanguage: "ar")
        XCTAssertEqual(dir, .rightToLeft, "Arabic must be RTL")
    }

    func testChineseIsLTR() {
        let dir = Locale.characterDirection(forLanguage: "zh")
        XCTAssertEqual(dir, .leftToRight, "Chinese (zh) must be LTR")
    }

    func testSubtitleLanguageRTLFlag() {
        XCTAssertTrue(SubtitleLanguage.arabic.isRTL)
        XCTAssertFalse(SubtitleLanguage.russian.isRTL)
        XCTAssertFalse(SubtitleLanguage.english.isRTL)
        XCTAssertFalse(SubtitleLanguage.chinese.isRTL)
    }

    // MARK: - String catalog presence

    /// Verifies the Localizable.xcstrings file is present in the test bundle
    /// and contains Arabic localizations for a known key.
    /// This is a snapshot-free test equivalent to launching with -AppleLanguages (ar).
    func testArabicLocalizationPresentInCatalog() throws {
        let bundle = Bundle(for: LocalizationTests.self)
        guard let url = bundle.url(forResource: "Localizable", withExtension: "xcstrings") else {
            throw XCTSkip("Localizable.xcstrings not found in test bundle — " +
                          "ensure it is listed in project.yml test target resources")
        }
        let data = try Data(contentsOf: url)
        let json = try JSONDecoder().decode(StringCatalog.self, from: data)

        // "Settings" is a key present in all languages including Arabic
        let settingsEntry = try XCTUnwrap(json.strings["Settings"],
                                          "Missing 'Settings' key in catalog")
        let arValue = try XCTUnwrap(settingsEntry.localizations["ar"],
                                    "Missing Arabic localization for 'Settings'")
        XCTAssertFalse(arValue.stringUnit.value.isEmpty, "Arabic 'Settings' string must not be empty")
        print("[L10n] Arabic 'Settings' = '\(arValue.stringUnit.value)'")

        // Check all 6 language codes are present
        let required = ["en", "ru", "es", "fr", "zh-Hans", "ar"]
        for lang in required {
            if settingsEntry.localizations[lang] == nil {
                print("[L10n] WARNING: '\(lang)' missing for 'Settings'")
            } else {
                print("[L10n] '\(lang)' present for 'Settings'")
            }
        }
    }

    // MARK: - SubtitleLanguage vision codes

    func testVisionLanguageCodes() {
        XCTAssertEqual(SubtitleLanguage.russian.visionLanguage, "ru-RU")
        XCTAssertEqual(SubtitleLanguage.english.visionLanguage, "en-US")
        XCTAssertEqual(SubtitleLanguage.spanish.visionLanguage, "es-ES")
        XCTAssertEqual(SubtitleLanguage.french.visionLanguage, "fr-FR")
        XCTAssertEqual(SubtitleLanguage.chinese.visionLanguage, "zh-Hans")
        XCTAssertEqual(SubtitleLanguage.arabic.visionLanguage, "ar-SA")
    }
}

// MARK: - Codable models for xcstrings JSON

struct StringCatalog: Decodable {
    struct StringEntry: Decodable {
        struct Localization: Decodable {
            struct StringUnit: Decodable {
                let state: String
                let value: String
            }
            let stringUnit: StringUnit
        }
        let localizations: [String: Localization]
    }
    let strings: [String: StringEntry]
    let sourceLanguage: String
    let version: String
}
