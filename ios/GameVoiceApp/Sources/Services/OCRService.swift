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
// Device-verified (iPhone 14 Pro): metadataOutputRectConverted returns
//   sensorRect.minX ≈ portrait_y_top, sensorRect.maxX ≈ portrait_y_bottom
//   (same direction — NOT inverted). Vision BL then needs:
//     vision.x = sensor.minY
//     vision.y = 1 - sensor.maxX
//     vision.w = sensor.height
//     vision.h = sensor.width
// Portrait bottom 25% → sensor (0.75, 0, 0.25, 1) → vision (0, 0, 1, 0.25).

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
            // Physical derivation (device-verified, 2026-11-30):
            // metadataOutputRectConverted for back camera in portrait returns:
            //   sensorRect.minX ≈ portrait_y_top  (SAME direction: sensor x = portrait y_tl)
            //   sensorRect.minY ≈ portrait_x_left (cropped for aspect-fill)
            // Vision BL origin: y_bl = 1 - portrait_y_bottom = 1 - sensorRect.maxX
            return CGRect(
                x: sensorRect.minY,
                y: 1.0 - sensorRect.maxX,  // ← NOT sensorRect.minX
                width: sensorRect.height,
                height: sensorRect.width
            )
        case .left, .leftMirrored:
            // Front camera or rotated back camera; empirical analogue of .right
            return CGRect(
                x: 1 - sensorRect.maxY,
                y: sensorRect.minX,
                width: sensorRect.height,
                height: sensorRect.width
            )
        case .down, .downMirrored:
            // 180°: upright TL = (1-maxX, 1-maxY); Vision BL y = sensor.minY.
            // Bottom-of-screen strip in landscapeRight lands at vision y≈0 (not top).
            return CGRect(
                x: 1 - sensorRect.maxX,
                y: sensorRect.minY,
                width: sensorRect.width,
                height: sensorRect.height
            )
        default:
            // .up / .upMirrored: natural orientation, only flip Y for BL origin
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
        let supported = supportedLanguages()
        if supported.contains(languageCode) { return true }
        return supported.contains {
            $0.hasPrefix(languageCode + "-")
                || languageCode.hasPrefix($0 + "-")
                || $0.split(separator: "-").first.map(String.init) == languageCode
        }
    }

    func checkLanguageSupport(_ language: SubtitleLanguage) -> Bool {
        language.resolvedVisionLanguage(supported: supportedLanguages()) != nil
    }

    func supportedLanguages() -> [String] {
        (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        )) ?? []
    }

    /// GTA subtitle languages the device can actually OCR.
    func availableSubtitleLanguages() -> [SubtitleLanguage] {
        let supported = supportedLanguages()
        return SubtitleLanguage.allCases.filter {
            $0.resolvedVisionLanguage(supported: supported) != nil
        }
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
            let roi = OCRObservationFilter.sanitizedROI(visionROI)
            // Vision treats an empty/null regionOfInterest as the FULL image — refuse that.
            guard !roi.isNull, roi.width > 0.001, roi.height > 0.001 else {
                let bad = String(
                    format: "(%.3f,%.3f,%.3f,%.3f)",
                    visionROI.origin.x, visionROI.origin.y, visionROI.width, visionROI.height
                )
                ocrLog.error("OCR refused empty/invalid ROI \(bad) — would scan full frame")
                Task { await completion(nil) }
                return
            }

            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else {
                    ocrLog.debug("OCR no observations: \(error?.localizedDescription ?? "nil")")
                    Task { await completion(nil) }
                    return
                }
                let sorted = observations.sorted { $0.boundingBox.minY > $1.boundingBox.minY }
                var boxes: [CGRect] = []
                var texts: [String] = []
                var confs: [Float] = []
                for obs in sorted {
                    guard let best = obs.topCandidates(1).first, best.confidence > 0.1 else { continue }
                    boxes.append(obs.boundingBox)
                    texts.append(best.string)
                    confs.append(best.confidence)
                }
                let filtered = OCRObservationFilter.filter(
                    boundingBoxes: boxes, texts: texts, confidences: confs, roi: roi
                )
                let text = filtered.texts.joined(separator: "\n")
                let confidence = filtered.confidences.max() ?? 0
                ocrLog.debug(
                    "OCR: \(filtered.texts.count)/\(observations.count) in-ROI conf=\(String(format: "%.2f", confidence)) text='\(text.prefix(60))'"
                )
                Task {
                    await completion(
                        OCRResult(
                            text: text,
                            confidence: confidence,
                            observationCount: filtered.texts.count
                        )
                    )
                }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.0
            request.regionOfInterest = roi

            let roiStr = String(format: "(%.3f,%.3f,%.3f,%.3f)", roi.minX, roi.minY, roi.width, roi.height)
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
                        x: roi.minX * extent.width,
                        y: roi.minY * extent.height,
                        width: roi.width * extent.width,
                        height: roi.height * extent.height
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
            let roi = OCRObservationFilter.sanitizedROI(visionROI)
            guard !roi.isNull, roi.width > 0.001, roi.height > 0.001 else {
                Task { await completion(nil) }
                return
            }
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else { Task { await completion(nil) }; return }
                let sorted = observations.sorted { $0.boundingBox.minY > $1.boundingBox.minY }
                var boxes: [CGRect] = []
                var texts: [String] = []
                var confs: [Float] = []
                for obs in sorted {
                    guard let best = obs.topCandidates(1).first, best.confidence > 0.1 else { continue }
                    boxes.append(obs.boundingBox)
                    texts.append(best.string)
                    confs.append(best.confidence)
                }
                let filtered = OCRObservationFilter.filter(
                    boundingBoxes: boxes, texts: texts, confidences: confs, roi: roi
                )
                let text = filtered.texts.joined(separator: "\n")
                let confidence = filtered.confidences.max() ?? 0
                Task {
                    await completion(
                        OCRResult(
                            text: text,
                            confidence: confidence,
                            observationCount: filtered.texts.count
                        )
                    )
                }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.0
            request.regionOfInterest = roi
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            try? handler.perform([request])
        }
    }
}

// MARK: - OCR result

struct OCRResult {
    let text: String
    let confidence: Float
    /// Raw Vision observation count (before confidence filtering).
    let observationCount: Int

    init(text: String, confidence: Float, observationCount: Int = 0) {
        self.text = text
        self.confidence = confidence
        self.observationCount = observationCount
    }
}
