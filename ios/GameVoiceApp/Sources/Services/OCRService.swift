import Foundation
import Vision
import CoreVideo
import CoreImage
import os
import GameVoiceCore

private let ocrLog = Logger(subsystem: "com.gamevoice", category: "ocr")

// MARK: - Vision OCR service

final class OCRService {
    private let queue = DispatchQueue(label: "com.gamevoice.ocr", qos: .userInitiated)

    // MARK: - Language support

    func checkRussianSupport() -> Bool { checkLanguageSupport("ru-RU") }

    func checkLanguageSupport(_ languageCode: String) -> Bool {
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        ) else { return false }
        return supported.contains(languageCode)
    }

    func supportedLanguages() -> [String] {
        (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        )) ?? []
    }

    // MARK: - Camera frame recognition (CVPixelBuffer)
    //
    // `visionROI` MUST already be in Vision coordinate space (bottom-left origin, 0–1
    // normalized) obtained via `previewLayer.metadataOutputRectConverted(fromLayerRect:)`.
    //
    // `orientation`: use .right for the back camera in portrait mode (the native pixel
    // buffer is landscape; .right means "rotate 90° CCW" to match the portrait display).

    func recognize(
        pixelBuffer: CVPixelBuffer,
        visionROI: CGRect,
        orientation: CGImagePropertyOrientation = .right,
        language: String = "ru-RU",
        completion: @escaping @Sendable (OCRResult?) async -> Void
    ) {
        queue.async {
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else {
                    ocrLog.debug("OCR no observations: \(error?.localizedDescription ?? "nil")")
                    Task { await completion(nil) }
                    return
                }
                // Sort top-to-bottom in image coordinates (Y descends from bottom in Vision)
                let sorted = observations.sorted { $0.boundingBox.minY > $1.boundingBox.minY }
                let lines = sorted.compactMap { obs -> (String, Float)? in
                    guard let best = obs.topCandidates(1).first, best.confidence > 0.1 else { return nil }
                    return (best.string, best.confidence)
                }
                let text = lines.map { $0.0 }.joined(separator: "\n")
                let confidence = lines.map { $0.1 }.max() ?? 0
                ocrLog.debug("OCR result: \(lines.count) lines, maxConf=\(confidence, format: .fixed(precision: 2)), text='\(text.prefix(60))'")
                Task { await completion(text.isEmpty ? nil : OCRResult(text: text, confidence: confidence)) }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.0
            request.regionOfInterest = visionROI
            let roiStr = String(format: "(%.3f,%.3f,%.3f,%.3f)",
                               visionROI.minX, visionROI.minY, visionROI.width, visionROI.height)
            ocrLog.debug("OCR request: lang=\(language) orientation=\(orientation.rawValue) roi=\(roiStr)")

            let handler = VNImageRequestHandler(
                cvPixelBuffer: pixelBuffer,
                orientation: orientation,
                options: [:]
            )
            do {
                try handler.perform([request])
            } catch {
                ocrLog.error("VNImageRequestHandler.perform failed: \(error)")
                Task { await completion(nil) }
            }
        }
    }

    // MARK: - CGImage recognition (demo mode / tests)
    //
    // For a CGImage in natural orientation (.up — the default), Vision's coordinate system
    // has y=0 at the BOTTOM. A `SubtitleRegion` stored with UIKit top-left origin must
    // have its Y-axis flipped before use as a regionOfInterest.

    func recognize(
        cgImage: CGImage,
        region: SubtitleRegion,
        language: String = "ru-RU",
        completion: @escaping @Sendable (OCRResult?) async -> Void
    ) {
        // Flip Y: UIKit top-left → Vision bottom-left origin
        let visionROI = CGRect(
            x: region.x,
            y: 1.0 - region.y - region.height,
            width: region.width,
            height: region.height
        )
        recognizeCGImage(cgImage, visionROI: visionROI, language: language, completion: completion)
    }

    /// Low-level CGImage recognize with a pre-converted Vision ROI (used in tests).
    func recognizeCGImage(
        _ cgImage: CGImage,
        visionROI: CGRect,
        language: String = "en-US",
        completion: @escaping @Sendable (OCRResult?) async -> Void
    ) {
        queue.async {
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else {
                    Task { await completion(nil) }
                    return
                }
                let sorted = observations.sorted { $0.boundingBox.minY > $1.boundingBox.minY }
                let lines = sorted.compactMap { obs -> (String, Float)? in
                    guard let best = obs.topCandidates(1).first, best.confidence > 0.1 else { return nil }
                    return (best.string, best.confidence)
                }
                let text = lines.map { $0.0 }.joined(separator: "\n")
                let confidence = lines.map { $0.1 }.max() ?? 0
                Task { await completion(text.isEmpty ? nil : OCRResult(text: text, confidence: confidence)) }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.0
            request.regionOfInterest = visionROI

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }
}

// MARK: - OCR result

struct OCRResult {
    let text: String
    let confidence: Float
}
