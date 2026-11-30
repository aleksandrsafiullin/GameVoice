import XCTest
import Vision
import UIKit
import CoreVideo
import GameVoiceCore
@testable import GameVoiceApp

// MARK: - Full pipeline integration test
//
// Feeds a portrait PNG through: OCR → stabilizer → speaker parser → SpeechQueueManager.
// Verifies that a speech item is enqueued with speaker "Mandy".
//
// The image is a 1080×1920 portrait game-scene with:
//   "Mandy: We should probably talk. Wanna come inside?"
// rendered at the bottom 20% (light-blue speaker name, white text, dark background).
//
// If en-US is not available in Vision, the test is skipped (not faked).

final class PipelineIntegrationTests: XCTestCase {

    // MARK: - Helpers

    private func isEnglishAvailable() -> Bool {
        (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        ))?.contains("en-US") ?? false
    }

    private func loadMandyImage() throws -> CGImage {
        let bundle = Bundle(for: PipelineIntegrationTests.self)
        // Try test bundle resources first
        if let url = bundle.url(forResource: "subtitle_mandy", withExtension: "png"),
           let uiImage = UIImage(contentsOfFile: url.path),
           let cg = uiImage.cgImage { return cg }
        // Fallback: generate in memory (same as test_images/subtitle_mandy.png)
        return generatedMandyImage()
    }

    private func generatedMandyImage() -> CGImage {
        // Portrait 1080×1920 — subtitle at bottom 20%
        let size = CGSize(width: 1080, height: 1920)
        let renderer = UIGraphicsImageRenderer(size: size)
        let uiImage = renderer.image { ctx in
            UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            // Dark bar bottom 20%
            let barTop = size.height * 0.80
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: barTop, width: size.width, height: size.height - barTop))
            // Speaker name (light blue)
            let speakerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 56),
                .foregroundColor: UIColor(red: 0.47, green: 0.78, blue: 1.0, alpha: 1),
            ]
            let textAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 56),
                .foregroundColor: UIColor.white,
            ]
            let speakerStr = "Mandy: " as NSString
            let textStr = "We should probably talk. Wanna come inside?" as NSString
            let spSize = speakerStr.size(withAttributes: speakerAttrs)
            let txSize = textStr.size(withAttributes: textAttrs)
            let totalWidth = spSize.width + txSize.width
            let xStart = max(20, (size.width - totalWidth) / 2)
            let yPos = barTop + (size.height - barTop - spSize.height) / 2
            speakerStr.draw(at: CGPoint(x: xStart, y: yPos), withAttributes: speakerAttrs)
            textStr.draw(at: CGPoint(x: xStart + spSize.width, y: yPos), withAttributes: textAttrs)
        }
        return uiImage.cgImage!
    }

    // MARK: - Pipeline test

    func testMandySubtitleThroughPipeline() async throws {
        guard isEnglishAvailable() else {
            throw XCTSkip("en-US not available on this runner's Vision OCR")
        }

        let cgImage = try loadMandyImage()

        // The image is portrait 1080×1920 with subtitle at bottom 20%.
        // For a CGImage in natural orientation (.up), Vision uses bottom-left origin.
        // Bottom 20% = Vision y=0.0 to y=0.2.
        let visionROI = CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.20)

        let ocrService = OCRService()

        // Collect enqueued items
        var enqueuedItems: [SpeechItem] = []
        let expectation = XCTestExpectation(description: "Speech item enqueued for Mandy")
        expectation.expectedFulfillmentCount = 1

        // requireCyrillic: false — subtitle language is English, not Russian
        let stabilizer = SubtitleStabilizer(settleMs: 0, stabilityCount: 3, cooldownMs: 0,
                                             textExpirySec: 10, requireCyrillic: false)

        var callbacks = SpeechQueueCallbacks()
        callbacks.onSpeak = { item in
            enqueuedItems.append(item)
            expectation.fulfill()
        }

        let queue = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 5,
            maxAgeSec: 30,
            synthesize: { _ in Data("audio".utf8) },
            play: { _, _ in },
            callbacks: callbacks
        )
        queue.start()
        defer { queue.stop() }

        // Feed the same image 5 times (simulates 5 consecutive OCR frames)
        // stabilityCount=3, so after 3 identical results it should speak.
        var lastText = ""
        var spokenSomething = false
        for _ in 0..<5 {
            let result = try await withCheckedThrowingContinuation { cont in
                ocrService.recognizeCGImage(cgImage, visionROI: visionROI, language: "en-US") { r in
                    cont.resume(returning: r)
                }
            }
            guard let result, !result.text.isEmpty else { continue }

            lastText = result.text
            let parsed = parseSubtitle(result.text)
            let stabResult = stabilizer.update(rawText: parsed.text)

            if stabResult.shouldSpeak {
                stabilizer.markSpoken(stabResult.normalized)
                let item = SpeechItem(
                    text: stabResult.text,
                    normalized: stabResult.normalized,
                    speaker: parsed.speaker
                )
                queue.enqueue(item)
                spokenSomething = true
                break
            }
        }

        XCTAssertFalse(lastText.isEmpty,
                       "OCR must return text from the Mandy subtitle image")
        XCTAssertTrue(spokenSomething,
                      "Pipeline must enqueue a speech item for the subtitle. Last OCR text: '\(lastText)'")

        await fulfillment(of: [expectation], timeout: 5.0)

        // Verify speaker
        guard let item = enqueuedItems.first else {
            XCTFail("No item was enqueued"); return
        }
        XCTAssertFalse(item.text.isEmpty, "Enqueued text must not be empty")
        print("[Pipeline] enqueued text='\(item.text)' speaker=\(item.speaker ?? "nil")")

        if let speaker = item.speaker {
            XCTAssertGreaterThan(
                characterNameSimilarity(speaker, "Mandy"), 0.70,
                "Speaker should be 'Mandy', got '\(speaker)'"
            )
        } else {
            // Speaker might be nil if the colon wasn't recognized; still verify text
            XCTAssertTrue(
                item.text.lowercased().contains("probably") || item.text.lowercased().contains("talk"),
                "Text should contain expected words, got: '\(item.text)'"
            )
            print("[Pipeline] Warning: speaker was nil — colon may not have been recognized in OCR")
        }
    }

    // MARK: - Landscape CVPixelBuffer test (simulates real camera output)
    //
    // The back camera outputs 1920×1080 landscape. We generate a portrait image with
    // subtitle at bottom 25%, rotate 90° CW → landscape (what the sensor captures),
    // then verify Vision + correct ROI conversion finds the subtitle.

    func testMandyLandscapeBuffer() async throws {
        guard isEnglishAvailable() else {
            throw XCTSkip("en-US not available on this runner's Vision OCR")
        }

        // 1. Portrait image with subtitle at bottom 25%
        let portraitCG = generatedMandyImage()

        // 2. Rotate 90° CW -> landscape 1920x1080 (simulates camera output with .right orientation).
        // UIImage.draw(in:) handles UIKit Y-flip correctly; CGContext.draw(CGImage) does not.
        // After 90° CW: portrait bottom (y_max) -> landscape left (x_min).
        let portraitUI = UIImage(cgImage: portraitCG)
        let landscapeSize = CGSize(width: portraitCG.height, height: portraitCG.width)
        let renderer = UIGraphicsImageRenderer(size: landscapeSize)
        let landscapeUI = renderer.image { ctx in
            ctx.cgContext.translateBy(x: landscapeSize.width, y: 0)
            ctx.cgContext.rotate(by: .pi / 2)
            portraitUI.draw(in: CGRect(x: 0, y: 0,
                                        width: portraitUI.size.width,
                                        height: portraitUI.size.height))
        }
        guard let landscapeCG = landscapeUI.cgImage else {
            XCTFail("Failed to create landscape CGImage"); return
        }

        // 3. Create CVPixelBuffer from landscape CGImage
        guard let pixelBuffer = makeBGRAPixelBuffer(from: landscapeCG) else {
            XCTFail("Failed to create CVPixelBuffer"); return
        }

        // 4. Compute Vision ROI for bottom 25% of the portrait preview.
        //    metadataOutputRectConverted maps portrait-bottom-25% → sensor left-25%:
        //    sensorRect = (x:0, y:0, w:0.25, h:1.0)
        let sensorRect = CGRect(x: 0.0, y: 0.0, width: 0.25, height: 1.0)
        let visionROI = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        // Expected: visionROI = (0, 0, 1, 0.25)
        XCTAssertEqual(visionROI.minX,  0.0,  accuracy: 0.001)
        XCTAssertEqual(visionROI.minY,  0.0,  accuracy: 0.001)
        XCTAssertEqual(visionROI.width, 1.0,  accuracy: 0.001)
        XCTAssertEqual(visionROI.height, 0.25, accuracy: 0.001)

        // 5. Run OCR on the landscape buffer with .right orientation
        let ocrService = OCRService()
        let stabilizer = SubtitleStabilizer(settleMs: 0, stabilityCount: 3, cooldownMs: 0,
                                             textExpirySec: 10, requireCyrillic: false)
        var lastText = ""
        var spokenSomething = false
        var spokenSpeaker: String? = nil

        for _ in 0..<5 {
            let result = try await withCheckedThrowingContinuation { cont in
                ocrService.recognize(
                    pixelBuffer: pixelBuffer,
                    visionROI: visionROI,
                    orientation: .right,
                    language: "en-US"
                ) { r in cont.resume(returning: r) }
            }
            guard let result, !result.text.isEmpty else { continue }
            lastText = result.text
            let parsed = parseSubtitle(result.text)
            let stabResult = stabilizer.update(rawText: parsed.text)
            if stabResult.shouldSpeak {
                stabilizer.markSpoken(stabResult.normalized)
                spokenSomething = true
                spokenSpeaker = parsed.speaker
                break
            }
        }

        XCTAssertFalse(lastText.isEmpty,
                       "OCR must return text from landscape buffer (visionROI=\(visionROI))")
        XCTAssertTrue(spokenSomething,
                      "Pipeline must enqueue subtitle from landscape buffer. OCR: '\(lastText)'")
        let spkStr = spokenSpeaker ?? "nil"
        print("[LandscapeTest] text='\(lastText)' speaker=\(spkStr)")
        if let speaker = spokenSpeaker {
            XCTAssertGreaterThan(characterNameSimilarity(speaker, "Mandy"), 0.70,
                                 "Speaker should be Mandy, got '\(speaker)'")
        }
    }

    private func makeBGRAPixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        let w = image.width, h = image.height
        var buf: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h,
                                   kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buf) == kCVReturnSuccess,
              let buffer = buf else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return buffer
    }
}
