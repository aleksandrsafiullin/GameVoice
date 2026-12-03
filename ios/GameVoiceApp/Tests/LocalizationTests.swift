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
        XCTAssertFalse(SubtitleLanguage.chineseSimplified.isRTL)
    }

    // MARK: - SubtitleLanguage vision codes (pure logic, always passes)

    func testVisionLanguageCodes() {
        XCTAssertEqual(SubtitleLanguage.russian.visionLanguage, "ru-RU")
        XCTAssertEqual(SubtitleLanguage.english.visionLanguage, "en-US")
        XCTAssertEqual(SubtitleLanguage.spanishSpain.visionLanguage, "es-ES")
        XCTAssertEqual(SubtitleLanguage.spanishMexico.visionLanguage, "es-MX")
        XCTAssertEqual(SubtitleLanguage.french.visionLanguage, "fr-FR")
        XCTAssertEqual(SubtitleLanguage.german.visionLanguage, "de-DE")
        XCTAssertEqual(SubtitleLanguage.italian.visionLanguage, "it-IT")
        XCTAssertEqual(SubtitleLanguage.portugueseBrazil.visionLanguage, "pt-BR")
        XCTAssertEqual(SubtitleLanguage.polish.visionLanguage, "pl-PL")
        XCTAssertEqual(SubtitleLanguage.japanese.visionLanguage, "ja-JP")
        XCTAssertEqual(SubtitleLanguage.korean.visionLanguage, "ko-KR")
        XCTAssertEqual(SubtitleLanguage.chineseSimplified.visionLanguage, "zh-Hans")
        XCTAssertEqual(SubtitleLanguage.chineseTraditional.visionLanguage, "zh-Hant")
        XCTAssertEqual(SubtitleLanguage.arabic.visionLanguage, "ar-SA")
    }

    func testLegacyRawValuesStillDecode() {
        XCTAssertEqual(SubtitleLanguage(rawValue: "es"), .spanishSpain)
        XCTAssertEqual(SubtitleLanguage(rawValue: "zh"), .chineseSimplified)
    }

    // MARK: - Catalog verification via #filePath
    // We load Localizable.xcstrings from the source tree to avoid the xcstrings→lproj
    // compilation gap described in DECISIONS.md L*.

    private static var xcstringsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // .../Tests/
            .deletingLastPathComponent()   // .../GameVoiceApp/
            .appendingPathComponent("Resources/Localizable.xcstrings")
    }

    private func loadCatalog() throws -> StringCatalog {
        let url = Self.xcstringsURL
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path),
                      "Localizable.xcstrings not found at \(url.path)")
        return try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: url))
    }

    func testCatalogHasExpectedKeyCount() throws {
        let catalog = try loadCatalog()
        // We require at least 95 keys (93 from l10n sweep + 4 adFree strings)
        XCTAssertGreaterThanOrEqual(
            catalog.strings.count, 95,
            "Expected ≥95 catalog keys, got \(catalog.strings.count). " +
            "Run ios/scripts/check_localizations.py to see missing keys."
        )
        print("[L10n] Catalog key count: \(catalog.strings.count)")
    }

    func testAllKeysHaveSixLanguages() throws {
        let catalog = try loadCatalog()
        let required = ["en", "ar", "es", "fr", "zh-Hans", "ru"]
        var missing: [String] = []
        for (key, entry) in catalog.strings {
            for lang in required {
                if entry.localizations[lang] == nil {
                    missing.append("'\(key)' missing '\(lang)'")
                } else if entry.localizations[lang]?.stringUnit.value.isEmpty ?? true {
                    missing.append("'\(key)' empty '\(lang)'")
                }
            }
        }
        XCTAssertTrue(missing.isEmpty,
                      "Missing/empty translations (\(missing.count)): \(missing.prefix(10).joined(separator: "; "))")
        if missing.isEmpty {
            print("[L10n] All \(catalog.strings.count) keys × 6 languages complete")
        }
    }

    func testArabicSettingsKeyPresentAndRTL() throws {
        let catalog = try loadCatalog()
        let entry = try XCTUnwrap(catalog.strings["Settings"], "'Settings' key not in catalog")
        let arValue = try XCTUnwrap(entry.localizations["ar"], "Arabic translation missing for 'Settings'")
        XCTAssertFalse(arValue.stringUnit.value.isEmpty)
        let hasArabic = arValue.stringUnit.value.unicodeScalars.contains { $0.value >= 0x0600 && $0.value <= 0x06FF }
        XCTAssertTrue(hasArabic, "Arabic 'Settings' should contain Arabic chars: '\(arValue.stringUnit.value)'")
        print("[L10n] Arabic 'Settings' = '\(arValue.stringUnit.value)' ✓")
    }

    func testKnownKeysPresent() throws {
        let catalog = try loadCatalog()
        let mustExist = [
            "Settings", "Statistics", "Character Voices", "Support the Author",
            "Done", "Start", "Stop", "Reset", "Assign", "Test", "Test Phrase",
            "Clear Cache", "Restore Purchases", "Load GTA VI Preset", "Reset All Voices",
            "Thank You!", "Ready", "Capturing subtitles\u{2026}", "Stopped",
            "No audio output", "Speaker", "Subtitle Region", "Subtitle Language",
            "TTS Provider", "Provider", "Apple (built-in)", "Voice", "Speaking Rate",
            "API Key", "Subscription Key", "OCR", "Frame Rate (FPS)", "Stabilizer",
            "Settle Delay (ms)", "Cooldown (ms)", "Deduplication Window (s)",
            "Stability Frames", "Speech Queue", "Queue Mode",
            "Natural (don't interrupt)", "Fast (interrupt)",
            "Max Queue Size", "Max Queue Age (s)", "Audio", "Choose Bluetooth Speaker",
            "Cache", "Cache Size", "Demo Mode", "Demo Mode (no camera)",
            "Narrator (nil speaker)", "Characters", "No characters yet",
            "Voice not assigned", "Presets",
            "Select Voice", "Preview", "Premium", "Enhanced", "Standard",
            "All", "Male", "Female", "Debug Overlay",
            "Latency (ms, moving average)", "Capture → OCR", "OCR → Synth Start",
            "Synth → First Audio", "Counters", "Spoken", "Deduped", "Dropped",
            "Errors", "Recent Events", "No events",
            "Support the Developer", "Thank you for your support!",
            "Huge Thank You!", "Your support helps develop the app.",
            "Purchase pending", "No TTS provider", "Provider not found",
            "TTS Error: %@", "Vision OCR: %@ not supported on this device.",
            "%d KB / %d KB", "%d ms", "OCR: %d ms", "%d assigned",
            "Test OK: %d KB",             "Test audio phrase",
            "Any tip removes ads forever.",
            "Ads removed!",
            "Ad-free",
            "To restore on a new device, tap Restore Purchases.",
        ]
        var notFound: [String] = []
        for key in mustExist {
            if catalog.strings[key] == nil { notFound.append(key) }
        }
        XCTAssertTrue(notFound.isEmpty,
                      "These keys are missing from the catalog: \(notFound)")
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
