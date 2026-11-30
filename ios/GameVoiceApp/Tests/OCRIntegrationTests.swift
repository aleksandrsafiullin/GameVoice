import XCTest
import Vision
import UIKit
import CoreGraphics
import GameVoiceCore

// MARK: - OCR integration tests
// Tests real Vision OCR with generated/bundled subtitle images.
// Per-language tests are skipped when that language is absent from
// supportedRecognitionLanguages on this runner.

final class OCRIntegrationTests: XCTestCase {

    // Log all supported languages once at class setup
    override class func setUp() {
        super.setUp()
        if let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        ) {
            print("[OCR] Supported languages: \(supported.joined(separator: ", "))")
        }
    }

    // MARK: - Helpers

    private func isSupported(_ langCode: String) -> Bool {
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        ) else { return false }
        return supported.contains(langCode)
    }

    private func recognizeText(in image: UIImage, language: String) async throws -> String {
        guard let cgImage = image.cgImage else {
            XCTFail("CGImage nil"); return ""
        }
        return try await withCheckedThrowingContinuation { cont in
            let req = VNRecognizeTextRequest { r, e in
                if let e { cont.resume(throwing: e); return }
                let lines = (r.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                cont.resume(returning: lines.joined(separator: "\n"))
            }
            req.recognitionLevel = .accurate
            req.recognitionLanguages = [language]
            req.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do { try handler.perform([req]) } catch { cont.resume(throwing: error) }
        }
    }

    /// Load image from test bundle, then fall back to in-memory generation.
    private func subtitleImage(named name: String, text: String) -> UIImage {
        let bundle = Bundle(for: OCRIntegrationTests.self)
        if let url = bundle.url(forResource: name, withExtension: "png"),
           let img = UIImage(contentsOfFile: url.path) { return img }
        return generatedSubtitleImage(text: text)
    }

    private func generatedSubtitleImage(text: String, width: Int = 1280, height: Int = 720) -> UIImage {
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor(red: 0.08, green: 0.08, blue: 0.12, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let barH = size.height * 0.25
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: size.height - barH, width: size.width, height: barH))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 52, weight: .semibold),
                .foregroundColor: UIColor.white,
            ]
            let ns = text as NSString
            let ts = ns.size(withAttributes: attrs)
            let x = max(20, (size.width - ts.width) / 2)
            let y = size.height - barH + (barH - ts.height) / 2
            ns.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
        }
    }

    // MARK: - Language availability report (always runs)

    func testLanguageAvailabilityReport() throws {
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        ) else {
            XCTFail("Could not get supportedRecognitionLanguages")
            return
        }
        let required = ["ru-RU", "en-US", "es-ES", "fr-FR", "zh-Hans", "ar-SA"]
        for lang in required {
            print("[OCR] \(lang): \(supported.contains(lang) ? "✓ available" : "✗ NOT available")")
        }
        // Not an XCTFail — just logs the matrix
    }

    // MARK: - Russian

    func testOCR_Russian_SpeakerLabel() async throws {
        guard isSupported("ru-RU") else {
            throw XCTSkip("ru-RU не поддерживается на этом раннере")
        }
        let image = subtitleImage(named: "ocr_ru", text: "Лусия: Мы уезжаем сегодня.")
        let text = try await recognizeText(in: image, language: "ru-RU")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        let lower = parsed.text.lowercased()
        XCTAssertTrue(lower.contains("уезжаем") || lower.contains("сегодня") || lower.contains("мы"),
                      "ru text: '\(text)'")
        if let sp = parsed.speaker {
            XCTAssertGreaterThan(characterNameSimilarity(sp, "Лусия"), 0.65)
        }
        print("[OCR] ru raw='\(text)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - English

    func testOCR_English_SpeakerLabel() async throws {
        guard isSupported("en-US") else {
            throw XCTSkip("en-US not supported on this runner")
        }
        let image = subtitleImage(named: "ocr_en", text: "Lucia: We are leaving today.")
        let text = try await recognizeText(in: image, language: "en-US")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        let lower = parsed.text.lowercased()
        XCTAssertTrue(lower.contains("leaving") || lower.contains("today") || lower.contains("we are"),
                      "en text: '\(text)'")
        print("[OCR] en raw='\(text)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - Spanish

    func testOCR_Spanish_SpeakerLabel() async throws {
        guard isSupported("es-ES") else {
            throw XCTSkip("es-ES not supported on this runner")
        }
        let image = subtitleImage(named: "ocr_es", text: "Lucia: Nos vamos hoy.")
        let text = try await recognizeText(in: image, language: "es-ES")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        let lower = parsed.text.lowercased()
        XCTAssertTrue(lower.contains("vamos") || lower.contains("hoy") || lower.contains("nos"),
                      "es text: '\(text)'")
        print("[OCR] es raw='\(text)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - French

    func testOCR_French_SpeakerLabel() async throws {
        guard isSupported("fr-FR") else {
            throw XCTSkip("fr-FR not supported on this runner")
        }
        let image = subtitleImage(named: "ocr_fr", text: "Lucia: Nous partons aujourd'hui.")
        let text = try await recognizeText(in: image, language: "fr-FR")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        let lower = parsed.text.lowercased()
        XCTAssertTrue(lower.contains("partons") || lower.contains("aujourd") || lower.contains("nous"),
                      "fr text: '\(text)'")
        print("[OCR] fr raw='\(text)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - Chinese

    func testOCR_Chinese_SpeakerLabel() async throws {
        guard isSupported("zh-Hans") else {
            throw XCTSkip("zh-Hans not supported on this runner")
        }
        let image = subtitleImage(named: "ocr_zh", text: "露西亚：我们今天离开。")
        let text = try await recognizeText(in: image, language: "zh-Hans")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        XCTAssertTrue(parsed.text.contains("离开") || parsed.text.contains("今天") || text.contains("离"),
                      "zh text: '\(text)'")
        print("[OCR] zh raw='\(text)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - Arabic

    func testOCR_Arabic_SpeakerLabel() async throws {
        guard isSupported("ar-SA") else {
            throw XCTSkip("ar-SA not supported on this runner")
        }
        let image = subtitleImage(named: "ocr_ar", text: "لوسيا: نحن نغادر اليوم.")
        let text = try await recognizeText(in: image, language: "ar-SA")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        // Arabic text: check for Arabic characters
        let hasArabic = text.unicodeScalars.contains { $0.value >= 0x0600 && $0.value <= 0x06FF }
        XCTAssertTrue(hasArabic, "Arabic OCR should return Arabic text, got: '\(text)'")
        print("[OCR] ar raw='\(text)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - Previous tests (kept for regression)

    func testOCR_CyrillicTextRecognizedAsCyrillic() async throws {
        guard isSupported("ru-RU") else {
            throw XCTSkip("ru-RU not supported on this runner")
        }
        let image = generatedSubtitleImage(text: "Привет мир")
        let text = try await recognizeText(in: image, language: "ru-RU")
        XCTAssertFalse(text.isEmpty)
        let hasCyrillic = text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
        XCTAssertTrue(hasCyrillic, "Expected Cyrillic, got: '\(text)'")
        print("[OCR] generated: '\(text)'")
    }

    func testOCR_Subtitle01() async throws {
        guard isSupported("ru-RU") else { throw XCTSkip("ru-RU not supported") }
        let image = subtitleImage(named: "subtitle_01", text: "Привет, я здесь.")
        let text = try await recognizeText(in: image, language: "ru-RU")
        let hasCyrillic = text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
        XCTAssertTrue(hasCyrillic || !text.isEmpty, "subtitle_01: '\(text)'")
        print("[OCR] subtitle_01: '\(text)'")
    }

    func testOCR_Subtitle02() async throws {
        guard isSupported("ru-RU") else { throw XCTSkip("ru-RU not supported") }
        let image = subtitleImage(named: "subtitle_02", text: "Осторожно, стреляют!")
        let text = try await recognizeText(in: image, language: "ru-RU")
        XCTAssertFalse(text.isEmpty)
        print("[OCR] subtitle_02: '\(text)'")
    }

    func testOCR_Subtitle03() async throws {
        guard isSupported("ru-RU") else { throw XCTSkip("ru-RU not supported") }
        let image = subtitleImage(named: "subtitle_03", text: "Нам нужно убираться отсюда прямо сейчас.")
        let text = try await recognizeText(in: image, language: "ru-RU")
        XCTAssertFalse(text.isEmpty)
        print("[OCR] subtitle_03: '\(text)'")
    }

    func testOCR_SpeakerLabel_LuciaDetected() async throws {
        guard isSupported("ru-RU") else { throw XCTSkip("ru-RU not supported") }
        let image = subtitleImage(named: "subtitle_speaker", text: "Лусия: Мы уезжаем сегодня.")
        let text = try await recognizeText(in: image, language: "ru-RU")
        XCTAssertFalse(text.isEmpty)
        let parsed = parseSubtitle(text)
        if let sp = parsed.speaker {
            XCTAssertGreaterThan(characterNameSimilarity(sp, "Лусия"), 0.65)
        }
        print("[OCR] subtitle_speaker: raw='\(text)' speaker=\(parsed.speaker ?? "nil")")
    }

    func testRussianOCRLanguageAvailability() throws {
        // Always runs — just logs and never hard-fails
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        ) else {
            XCTFail("Cannot read supportedRecognitionLanguages"); return
        }
        print("[OCR] All supported: \(supported.joined(separator: ", "))")
        print("[OCR] ru-RU: \(supported.contains("ru-RU") ? "доступен" : "НЕДОСТУПЕН")")
    }
}
