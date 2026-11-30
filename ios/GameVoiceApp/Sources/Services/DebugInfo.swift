import Foundation
import UIKit
import AVFoundation
import GameVoiceCore

// MARK: - Debug pipeline info (shown in the debug overlay)
// Every pipeline stage writes here on the main actor.
// Published changes drive DebugOverlayView.

@MainActor
final class DebugInfo: ObservableObject {
    // Camera
    @Published var framesRequested: Int = 0
    @Published var framesReceived: Int = 0
    @Published var framesOCRd: Int = 0

    // OCR
    @Published var lastOCRText: String = ""
    @Published var lastOCRConfidence: Float = 0
    @Published var visionROI: CGRect = .zero   // Vision coordinates (bottom-left origin)

    // Stabilizer
    @Published var stabilizerState: SubtitleState = .empty
    @Published var stabilizerSkipReason: String = ""

    // Parser
    @Published var lastParsedSpeaker: String? = nil
    @Published var lastParsedText: String = ""

    // Queue
    @Published var queueDepth: Int = 0
    @Published var lastEnqueuedText: String = ""

    // ROI crop thumbnail (the exact image slice Vision processes)
    @Published var lastROICrop: UIImage? = nil

    // Errors
    @Published var lastError: String = ""
    @Published var lastEventTimestamp: Date = Date()

    func reset() {
        framesRequested = 0; framesReceived = 0; framesOCRd = 0
        lastOCRText = ""; lastOCRConfidence = 0; visionROI = .zero
        stabilizerState = .empty; stabilizerSkipReason = ""
        lastParsedSpeaker = nil; lastParsedText = ""
        queueDepth = 0; lastEnqueuedText = ""
        lastError = ""; lastROICrop = nil
    }
}
