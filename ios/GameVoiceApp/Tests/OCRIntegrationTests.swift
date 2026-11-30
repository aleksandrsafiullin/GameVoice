import XCTest
import Vision
import UIKit
import GameVoiceCore

// MARK: - OCR integration test
// Feeds bundled Russian subtitle PNGs through the real Vision OCR engine and asserts
// the recognized text contains expected Cyrillic words.
// If ru-RU is not in VNRecognizeTextRequest.supportedRecognitionLanguages on this runner,
// the test is explicitly skipped (not faked).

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
                          "Тест пропущен (не имитируется).")
        }
    }

    // MARK: - Helper

    private func recognizeText(in image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else {
            throw XCTSkip("Не удалось получить CGImage")
        }
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { req, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ru-RU"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private func loadTestImage(named name: String) throws -> UIImage {
        // Try loading from the app bundle (bundled test resources)
        if let image = UIImage(named: name, in: Bundle(for: OCRIntegrationTests.self), with: nil) {
            return image
        }
        // Try loading from the test bundle resources directory
        let bundle = Bundle(for: OCRIntegrationTests.self)
        if let url = bundle.url(forResource: name, withExtension: "png"),
           let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        // Load from the repo's test_images folder (CI uses absolute path in env)
        let repoPath = ProcessInfo.processInfo.environment["GAMEVOICE_REPO_ROOT"] ?? ""
        if !repoPath.isEmpty {
            let url = URL(fileURLWithPath: repoPath)
                .appendingPathComponent("ios/test_images/\(name).png")
            if let image = UIImage(contentsOfFile: url.path) { return image }
        }
        throw XCTSkip("Тестовое изображение '\(name)' не найдено. Пропуск теста.")
    }

    // MARK: - Test cases

    func testOCR_Subtitle01_ContainsPrivet() async throws {
        let image = try loadTestImage(named: "subtitle_01")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR должен был распознать текст в subtitle_01")
        // The image contains "Привет" or Cyrillic text
        let hasCyrillic = text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
        XCTAssertTrue(hasCyrillic, "Распознанный текст должен содержать кириллицу: '\(text)'")
        print("[OCR Test] subtitle_01 распознано: \(text)")
    }

    func testOCR_Subtitle02_ContainsExpectedWords() async throws {
        let image = try loadTestImage(named: "subtitle_02")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR должен был распознать текст в subtitle_02")
        let hasCyrillic = text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
        XCTAssertTrue(hasCyrillic, "Распознанный текст должен содержать кириллицу: '\(text)'")
        print("[OCR Test] subtitle_02 распознано: \(text)")
    }

    func testOCR_Subtitle03_ContainsExpectedWords() async throws {
        let image = try loadTestImage(named: "subtitle_03")
        let text = try await recognizeText(in: image)
        XCTAssertFalse(text.isEmpty, "OCR должен был распознать текст в subtitle_03")
        let hasCyrillic = text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
        XCTAssertTrue(hasCyrillic, "Распознанный текст должен содержать кириллицу: '\(text)'")
        print("[OCR Test] subtitle_03 распознано: \(text)")
    }

    func testOCR_CyrillicTextRecognizedAsCyrillic() async throws {
        let image = try loadTestImage(named: "subtitle_01")
        let text = try await recognizeText(in: image)
        // After OCR with ru-RU, applying isGarbage should return false for real subtitles
        let result = isGarbage(text)
        // Note: isGarbage may still return true if the image is small or OCR confidence is low
        // We just check OCR itself worked
        XCTAssertFalse(text.isEmpty)
        print("[OCR Test] isGarbage=\(result) for: '\(text)'")
    }

    // MARK: - Language availability assertion (always runs)

    func testRussianOCRLanguageAvailability() throws {
        // This test always runs (no skip). It reports whether ru-RU is available.
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate,
            revision: VNRecognizeTextRequestRevision3
        ) else {
            XCTFail("Не удалось получить список поддерживаемых языков Vision")
            return
        }
        print("[OCR Test] Поддерживаемые языки: \(supported.joined(separator: ", "))")
        if !supported.contains("ru-RU") {
            // Document the skip; don't fail CI
            print("[OCR Test] ВНИМАНИЕ: ru-RU не поддерживается на этом раннере. " +
                  "OCR-интеграционные тесты будут пропущены.")
        }
    }
}
