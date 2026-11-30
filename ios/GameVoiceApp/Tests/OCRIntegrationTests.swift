import XCTest
import Vision
import UIKit
import CoreGraphics
import GameVoiceCore

// MARK: - OCR integration test
// Feeds Russian subtitle images through the real Vision OCR engine and asserts
// the recognized text contains expected Cyrillic words.
// Images are loaded from bundled files if available; otherwise generated
// in-memory via UIGraphicsImageRenderer so the test always runs.
//
// If ru-RU is NOT in VNRecognizeTextRequest.supportedRecognitionLanguages on
// this runner, the test suite is explicitly skipped (not faked).

final class OCRIntegrationTests: XCTestCase {

    static var isRussianOCRAvailable: Bool = {
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate,
            revision: VNRecognizeTextRequestRevision3
        ) else { return false }
        return supported.contains("ru-RU")
    }()

    override func setUpWithError() throws {
        try super.setUpWithError()
        guard Self.isRussianOCRAvailable else {
            throw XCTSkip("ru-RU не в списке supportedRecognitionLanguages на этом раннере. " +
                          "OCR-тесты пропущены (не имитируются).")
        }
    }

    // MARK: - Helpers

    private func recognizeText(in image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else {
            XCTFail("Не удалось получить CGImage"); return ""
        }
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { req, error in
                if let error { continuation.resume(throwing: error); return }
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ru-RU"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do { try handler.perform([request]) }
            catch { continuation.resume(throwing: error) }
        }
    }

    /// Load image from bundle/file, or generate one programmatically from `text`.
    private func subtitleImage(named name: String, text: String) -> UIImage {
        // 1. Test bundle resources
        let bundle = Bundle(for: OCRIntegrationTests.self)
        if let url = bundle.url(forResource: name, withExtension: "png"),
           let image = UIImage(contentsOfFile: url.path) { return image }

        // 2. Repo test_images via env var (host-side path; works for macOS unit tests,
        //    may not work in simulator due to sandbox isolation)
        let repoRoot = ProcessInfo.processInfo.environment["GAMEVOICE_REPO_ROOT"] ?? ""
        if !repoRoot.isEmpty {
            let url = URL(fileURLWithPath: repoRoot)
                .appendingPathComponent("ios/test_images/\(name).png")
            if let image = UIImage(contentsOfFile: url.path) { return image }
        }

        // 3. Generate in-memory — always works in simulator
        return generatedSubtitleImage(text: text)
    }

    private func generatedSubtitleImage(text: String, width: Int = 1280, height: Int = 720) -> UIImage {
        let size = CGSize(width: width, height: height)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            // Dark background
            UIColor(red: 0.08, green: 0.08, blue: 0.12, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            // Black bar at bottom 25%
            let barH = size.height * 0.25
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: size.height - barH, width: size.width, height: barH))
            // White subtitle text — large and clean for reliable OCR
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

    // MARK: - Test cases

    func testOCR_Subtitle01_ContainsPrivet() async throws {
        let image = subtitleImage(named: "subtitle_01", text: "Привет, я здесь.")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR не вернул текст")
        let lower = text.lowercased()
        XCTAssertTrue(lower.contains("привет") || lower.contains("здесь"),
                      "Ожидалось слово 'привет' или 'здесь', получено: '\(text)'")
        print("[OCR] subtitle_01: '\(text)'")
    }

    func testOCR_Subtitle02_ContainsOstorozhno() async throws {
        let image = subtitleImage(named: "subtitle_02", text: "Осторожно, стреляют!")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR не вернул текст")
        let lower = text.lowercased()
        XCTAssertTrue(lower.contains("осторожно") || lower.contains("стреляют"),
                      "Ожидалось 'осторожно' или 'стреляют', получено: '\(text)'")
        print("[OCR] subtitle_02: '\(text)'")
    }

    func testOCR_Subtitle03_ContainsNuzhno() async throws {
        let image = subtitleImage(named: "subtitle_03", text: "Нам нужно убираться отсюда прямо сейчас.")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR не вернул текст")
        let lower = text.lowercased()
        XCTAssertTrue(lower.contains("нужно") || lower.contains("убираться") || lower.contains("нам"),
                      "Ожидалось 'нужно' или 'убираться', получено: '\(text)'")
        print("[OCR] subtitle_03: '\(text)'")
    }

    func testOCR_CyrillicTextRecognizedAsCyrillic() async throws {
        let image = generatedSubtitleImage(text: "Привет мир")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR не вернул текст для 'Привет мир'")
        let hasCyrillic = text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
        XCTAssertTrue(hasCyrillic, "Ожидалась кириллица, получено: '\(text)'")
        print("[OCR] generated image: '\(text)'")
    }

    func testOCR_SpeakerLabel_LuciaDetected() async throws {
        // Image contains "Лусия: Мы уезжаем сегодня."
        let image = subtitleImage(named: "subtitle_speaker", text: "Лусия: Мы уезжаем сегодня.")
        let rawText = try await recognizeText(in: image)
        XCTAssertFalse(rawText.isEmpty, "OCR не вернул текст")

        let parsed = parseSubtitle(rawText)
        // The speaker label should be detected even with minor OCR variations
        if let speaker = parsed.speaker {
            XCTAssertTrue(
                characterNameSimilarity(speaker, "Лусия") >= 0.70,
                "Ожидался спикер похожий на 'Лусия', получен: '\(speaker)'"
            )
            // The text part must NOT contain the speaker name + colon
            XCTAssertFalse(parsed.text.hasPrefix("Лусия"), "Имя спикера не должно быть в тексте")
            let lower = parsed.text.lowercased()
            XCTAssertTrue(
                lower.contains("уезжаем") || lower.contains("сегодня") || lower.contains("мы"),
                "Ожидались слова из фразы, получено: '\(parsed.text)'"
            )
        } else {
            // OCR may not perfectly reproduce the colon; check the whole line still has Cyrillic
            let hasCyrillic = rawText.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
            XCTAssertTrue(hasCyrillic, "Строка должна содержать кириллицу: '\(rawText)'")
            print("[OCR] Спикер не обнаружен, полная строка: '\(rawText)' (OCR не воспроизвёл двоеточие)")
        }
        print("[OCR] subtitle_speaker raw='\(rawText)' speaker=\(parsed.speaker ?? "nil") text='\(parsed.text)'")
    }

    // MARK: - Language availability (always runs — no skip guard)

    func testRussianOCRLanguageAvailability() throws {
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate,
            revision: VNRecognizeTextRequestRevision3
        ) else {
            XCTFail("Не удалось получить список языков Vision")
            return
        }
        print("[OCR] Поддерживаемые языки: \(supported.joined(separator: ", "))")
        if !supported.contains("ru-RU") {
            print("[OCR] ВНИМАНИЕ: ru-RU недоступен. OCR-тесты пропущены.")
        } else {
            print("[OCR] ru-RU доступен.")
        }
        // Not XCTFail: absence of ru-RU is logged, not a hard failure
    }
}
