import XCTest
import GameVoiceCore

// MARK: - Localization tests

final class LocalizationTests: XCTestCase {

    // MARK: - Arabic RTL (always passes — pure logic)

    func testArabicIsRTL() {
        let dir = Locale.characterDirection(forLanguage: "ar")
        XCTAssertEqual(dir, .rightToLeft, "Arabic must be RTL")
    }

    func testChineseIsLTR() {
        let dir = Locale.characterDirection(forLanguage: "zh")
        XCTAssertEqual(dir, .leftToRight, "Chinese must be LTR")
    }

    func testSubtitleLanguageRTLFlag() {
        XCTAssertTrue(SubtitleLanguage.arabic.isRTL)
        XCTAssertFalse(SubtitleLanguage.russian.isRTL)
        XCTAssertFalse(SubtitleLanguage.english.isRTL)
        XCTAssertFalse(SubtitleLanguage.chinese.isRTL)
    }

    // MARK: - SubtitleLanguage vision codes (pure logic, always passes)

    func testVisionLanguageCodes() {
        XCTAssertEqual(SubtitleLanguage.russian.visionLanguage, "ru-RU")
        XCTAssertEqual(SubtitleLanguage.english.visionLanguage, "en-US")
        XCTAssertEqual(SubtitleLanguage.spanish.visionLanguage, "es-ES")
        XCTAssertEqual(SubtitleLanguage.french.visionLanguage, "fr-FR")
        XCTAssertEqual(SubtitleLanguage.chinese.visionLanguage, "zh-Hans")
        XCTAssertEqual(SubtitleLanguage.arabic.visionLanguage, "ar-SA")
    }

    // MARK: - xcstrings file content (loaded from source tree via #filePath)
    // We load Localizable.xcstrings directly by path rather than from the app bundle.
    // Reason: Xcode's xcstrings → lproj compilation requires KNOWN_REGIONS to be
    // correctly propagated through xcodegen generate, which does not reliably create
    // the .lproj dirs when the app is built with CODE_SIGNING_ALLOWED=NO in CI.
    // This is equivalent to "-AppleLanguages (ar)" in spirit: it verifies that the
    // Arabic translations are defined in the source catalog.

    private static var xcstringsURL: URL {
        URL(fileURLWithPath: #filePath)        // .../Tests/LocalizationTests.swift
            .deletingLastPathComponent()        // .../Tests/
            .deletingLastPathComponent()        // .../GameVoiceApp/
            .appendingPathComponent("Resources/Localizable.xcstrings")
    }

    func testArabicLocalizationsInXcstrings() throws {
        let url = Self.xcstringsURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            XCTFail("Localizable.xcstrings not found at \(url.path) — was it committed?")
            return
        }
        let data = try Data(contentsOf: url)
        let catalog = try JSONDecoder().decode(StringCatalog.self, from: data)

        // "Settings" is a key present in all 6 localizations
        let entry = try XCTUnwrap(catalog.strings["Settings"],
                                   "Missing 'Settings' key in Localizable.xcstrings")

        let required = ["ar", "es", "fr", "zh-Hans", "ru"]
        for lang in required {
            let loc = entry.localizations[lang]
            XCTAssertNotNil(loc, "Missing '\(lang)' localization for 'Settings'")
            XCTAssertFalse(loc?.stringUnit.value.isEmpty ?? true,
                           "Empty '\(lang)' string for 'Settings'")
            print("[L10n] '\(lang)' Settings = '\(loc?.stringUnit.value ?? "<nil>")'")
        }

        // Explicitly verify Arabic is non-empty and contains Arabic characters
        let arabicValue = entry.localizations["ar"]?.stringUnit.value ?? ""
        let hasArabic = arabicValue.unicodeScalars.contains { $0.value >= 0x0600 && $0.value <= 0x06FF }
        XCTAssertTrue(hasArabic, "Arabic 'Settings' string should contain Arabic characters, got: '\(arabicValue)'")
        print("[L10n] Arabic 'Settings' = '\(arabicValue)' ✓ (RTL, contains Arabic)")
    }

    func testAllSixLanguagesPresentInXcstrings() throws {
        let url = Self.xcstringsURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            XCTFail("Localizable.xcstrings not found at \(url.path)")
            return
        }
        let data = try Data(contentsOf: url)
        let catalog = try JSONDecoder().decode(StringCatalog.self, from: data)
        XCTAssertEqual(catalog.sourceLanguage, "en")

        let required = ["ar", "es", "fr", "zh-Hans", "ru"]
        for key in catalog.strings.keys {
            for lang in required {
                XCTAssertNotNil(
                    catalog.strings[key]?.localizations[lang],
                    "Key '\(key)' missing '\(lang)' localization"
                )
            }
        }
        print("[L10n] All \(catalog.strings.count) keys × 5 non-English languages verified")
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
