import XCTest
import Vision
import GameVoiceCore
@testable import GameVoiceApp

/// Reports Vision OCR language support for the GTA subtitle set and gates picker membership.
final class SubtitleLanguageSupportTests: XCTestCase {

    func testVisionSupportedLanguagesReportedAndGated() throws {
        let supported = try VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        )
        // Always print for CI summary (Polish especially).
        print("[VisionOCR] supportedRecognitionLanguages (\(supported.count)):")
        for code in supported.sorted() {
            print("[VisionOCR]   \(code)")
        }

        let ocr = OCRService()
        XCTAssertEqual(Set(ocr.supportedLanguages()), Set(supported))

        let available = ocr.availableSubtitleLanguages()
        print("[VisionOCR] available SubtitleLanguage cases: \(available.map(\.rawValue))")

        for lang in SubtitleLanguage.allCases {
            let resolved = lang.resolvedVisionLanguage(supported: supported)
            let offered = available.contains(lang)
            print(
                "[VisionOCR] \(lang.rawValue) display=\(lang.displayName) " +
                "resolved=\(resolved ?? "nil") offered=\(offered)"
            )
            XCTAssertEqual(
                offered, resolved != nil,
                "\(lang.rawValue): picker membership must match resolvedVisionLanguage"
            )
        }

        // Core languages we expect on modern iOS runners.
        XCTAssertNotNil(
            SubtitleLanguage.english.resolvedVisionLanguage(supported: supported),
            "en must be supported. Got: \(supported)"
        )

        let polish = SubtitleLanguage.polish.resolvedVisionLanguage(supported: supported)
        print("[VisionOCR] Polish (pl) resolved=\(polish ?? "NOT SUPPORTED")")
        if polish == nil {
            print("[VisionOCR] NOTE: Polish unavailable on this SDK — correctly gated out of picker")
        }
    }

    func testAppleAndGoogleLanguageCodesExistForAllCases() {
        for lang in SubtitleLanguage.allCases {
            XCTAssertFalse(lang.avSpeechLanguage.isEmpty, lang.rawValue)
            XCTAssertFalse(lang.googleLanguageCode.isEmpty, lang.rawValue)
            XCTAssertNotNil(
                LanguageVoiceTable.googleVoices[lang],
                "Missing Google voice table for \(lang.rawValue)"
            )
            XCTAssertFalse(
                LanguageVoiceTable.googleVoices[lang]?.isEmpty ?? true,
                "Empty Google voice table for \(lang.rawValue)"
            )
        }
    }

    func testSpanishMexicoFallsBackToEsESWhenNeeded() {
        // Simulate a device that only has es-ES (common).
        let supported = ["en-US", "es-ES", "fr-FR"]
        XCTAssertEqual(
            SubtitleLanguage.spanishMexico.resolvedVisionLanguage(supported: supported),
            "es-ES"
        )
        XCTAssertNil(
            SubtitleLanguage.polish.resolvedVisionLanguage(supported: supported)
        )
    }
}
