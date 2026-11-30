import Foundation
import Vision
import CoreVideo
import CoreImage
import GameVoiceCore

// MARK: - Vision OCR service

final class OCRService {
    private let queue = DispatchQueue(label: "com.gamevoice.ocr", qos: .userInitiated)

    /// Returns true if ru-RU is in the supported recognition languages (kept for compatibility).
    func checkRussianSupport() -> Bool { checkLanguageSupport("ru-RU") }

    /// Returns true if `languageCode` (e.g. "fr-FR") is supported on this device.
    func checkLanguageSupport(_ languageCode: String) -> Bool {
        guard let supported = try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate,
            revision: VNRecognizeTextRequestRevision3
        ) else { return false }
        return supported.contains(languageCode)
    }

    /// All supported recognition languages on this device/iOS version.
    func supportedLanguages() -> [String] {
        (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate,
            revision: VNRecognizeTextRequestRevision3
        )) ?? []
    }

    /// Recognise text in `pixelBuffer` cropped to `region` (normalized [0,1] coords).
    func recognize(
        pixelBuffer: CVPixelBuffer,
        region: SubtitleRegion,
        language: String = "ru-RU",
        completion: @escaping @Sendable (String?) async -> Void
    ) {
        queue.async {
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else {
                    Task { await completion(nil) }
                    return
                }
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                let text = lines.joined(separator: "\n")
                Task { await completion(text.isEmpty ? nil : text) }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.regionOfInterest = CGRect(
                x: region.x,
                y: region.y,
                width: region.width,
                height: region.height
            )

            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
            try? handler.perform([request])
        }
    }

    /// Recognise text in a CGImage (used for demo/test mode).
    func recognize(
        cgImage: CGImage,
        region: SubtitleRegion,
        language: String = "ru-RU",
        completion: @escaping @Sendable (String?) async -> Void
    ) {
        queue.async {
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil,
                      let observations = req.results as? [VNRecognizedTextObservation]
                else {
                    Task { await completion(nil) }
                    return
                }
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                let text = lines.joined(separator: "\n")
                Task { await completion(text.isEmpty ? nil : text) }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [language]
            request.usesLanguageCorrection = true
            request.regionOfInterest = CGRect(
                x: region.x,
                y: region.y,
                width: region.width,
                height: region.height
            )

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }
}
