import Foundation
import UIKit
import Vision
import CoreVideo
import CoreImage
import os
import GameVoiceCore

private let ocrLog = Logger(subsystem: "com.gamevoice", category: "ocr")

// MARK: - Vision coordinate conversion
//
// COORDINATE SPACES:
//
// 1. Layer space      – portrait screen pixels, top-left origin
// 2. Sensor space     – landscape normalized [0,1], top-left origin
//                       returned by previewLayer.metadataOutputRectConverted(fromLayerRect:)
// 3. Vision ROI space – oriented image normalized [0,1], BOTTOM-LEFT origin
//                       required by VNRecognizeTextRequest.regionOfInterest
//
// For orientation .right (back camera in portrait, sensor is landscape):
//   The buffer is rotated 90° CCW to produce the viewed portrait image.
//   After that rotation the mapping is:
//     sensor_x → vision_y (bottom-left; sensor left ↔ portrait bottom)
//     sensor_y → vision_x
//     sensor_width  ↔ vision_height
//     sensor_height ↔ vision_width
//
// Derivation (back camera, portrait, sensor landscape 1920×1080):
//   Portrait bottom-left (vx=0, vy=0) ↔ sensor (sx=0, sy=0) ↔ landscape left-top
//   Portrait top-right   (vx=1, vy=1) ↔ sensor (sx=1, sy=1) ↔ landscape right-bottom
//   For a portrait region (x,y_tl,w,h) → sensor (y_tl, 1-x-w, h, w) using
//   metadataOutputRectConverted, then Vision = (sy, sx, sh, sw).

extension OCRService {
    /// Convert a rect from sensor/capture-output space (landscape, top-left origin, normalised)
    /// into Vision regionOfInterest space (oriented image, bottom-left origin, normalised).
    ///
    /// This is a **pure function** with no side effects — testable without a live camera.
    ///
    /// - Parameters:
    ///   - sensorRect: Output of `previewLayer.metadataOutputRectConverted(fromLayerRect:)`
    ///   - orientation: The orientation passed to VNImageRequestHandler
    static func visionROI(fromSensorRect sensorRect: CGRect,
                          orientation: CGImagePropertyOrientation) -> CGRect {
        switch orientation {
        case .right, .rightMirrored:
            // Sensor x → vision y (from bottom), sensor y → vision x
            return CGRect(
                x: sensorRect.minY,
                y: sensorRect.minX,
                width: sensorRect.height,
                height: sensorRect.width
            )
        case .left, .leftMirrored:
            // Sensor rotated opposite; flip both axes then swap
            return CGRect(
                x: 1 - sensorRect.maxY,
                y: 1 - sensorRect.maxX,
                width: sensorRect.height,
                height: sensorRect.width
            )
        case .down, .downMirrored:
            // 180° rotation: flip both axes
            return CGRect(
                x: 1 - sensorRect.maxX,
                y: 1 - sensorRect.maxY,
                width: sensorRect.width,
                height: sensorRect.height
            )
        default:
            // .up / .upMirrored: natural orientation, only flip Y for bottom-left origin
            return CGRect(
                x: sensorRect.minX,
                y: 1 - sensorRect.maxY,
                width: sensorRect.width,
                height: sensorRect.height
            )
        }
    }
}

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
    // `visionROI` MUST be in Vision space (bottom-left origin, 0–1) already converted via
    // OCRService.visionROI(fromSensorRect:orientation:).
    //
    // `orientation`: .right for the back camera in portrait (landscape buffer rotated 90° CCW).

    func recognize(
        pixelBuffer: CVPixelBuffer,
        visionROI: CGRect,
        orientation: CGImagePropertyOrientation = .right,
        language: String = "ru-RU",
        debugCropHandler: ((UIImage) -> Void)? = nil,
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
                let sorted = observations.sorted { $0.boundingBox.minY > $1.boundingBox.minY }
                let lines = sorted.compactMap { obs -> (String, Float)? in
                    guard let best = obs.topCandidates(1).first, best.confidence > 0.1 else { return nil }
                    return (best.string, best.confidence)
                }
                let text = lines.map { $0.0 }.joined(separator: "\n")
                let confidence = lines.map { $0.1 }.max() ?? 0
                ocrLog.debug("OCR: \(lines.count) lines conf=\(String(format: "%.2f", confidence)) text='\(text.prefix(60))'")
                Task { await completion(text.isEmpty ? nil : OCRResult(text: text, confidence: confidence)) }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.0
            request.regionOfInterest = visionROI

            let roiStr = String(format: "(%.3f,%.3f,%.3f,%.3f)", visionROI.minX, visionROI.minY, visionROI.width, visionROI.height)
            ocrLog.debug("OCR request: lang=\(language) orientation=\(orientation.rawValue) roi=\(roiStr)")

            let handler = VNImageRequestHandler(
                cvPixelBuffer: pixelBuffer,
                orientation: orientation,
                options: [:]
            )

            // Produce debug crop if handler requested
            if let debugCropHandler {
                if let ciImage = CIImage(cvPixelBuffer: pixelBuffer).oriented(CGImagePropertyOrientation(rawValue: orientation.rawValue) ?? .up) as CIImage? {
                    let context = CIContext()
                    let extent = ciImage.extent
                    let cropRect = CGRect(
                        x: visionROI.minX * extent.width,
                        y: visionROI.minY * extent.height,
                        width: visionROI.width * extent.width,
                        height: visionROI.height * extent.height
                    )
                    if let cropped = context.createCGImage(ciImage.cropped(to: cropRect), from: cropRect) {
                        debugCropHandler(UIImage(cgImage: cropped))
                    }
                }
            }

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
    // For a CGImage in natural orientation (.up), Vision uses bottom-left origin.
    // A SubtitleRegion with UIKit top-left origin must have its Y-axis flipped.

    func recognize(
        cgImage: CGImage,
        region: SubtitleRegion,
        language: String = "ru-RU",
        completion: @escaping @Sendable (OCRResult?) async -> Void
    ) {
        let visionROI = CGRect(
            x: region.x,
            y: 1.0 - region.y - region.height,
            width: region.width,
            height: region.height
        )
        recognizeCGImage(cgImage, visionROI: visionROI, language: language, completion: completion)
    }

    /// Recognise in a CGImage with explicit orientation (used in tests to simulate camera orientation).
    func recognizeCGImage(
        _ cgImage: CGImage,
        visionROI: CGRect,
        orientation: CGImagePropertyOrientation = .up,
        language: String = "en-US",
        completion: @escaping @Sendable (OCRResult?) async -> Void
    ) {
        queue.async {
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else { Task { await completion(nil) }; return }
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
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            try? handler.perform([request])
        }
    }
}

// MARK: - OCR result

struct OCRResult {
    let text: String
    let confidence: Float
}
