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
    @Published var bufferWidth: Int = 0
    @Published var bufferHeight: Int = 0
    /// iOS 17+ videoRotationAngle on the capture connection; -1 if N/A
    @Published var videoRotationAngle: Double = -1
    /// Recommended horizon-level capture angle from RotationCoordinator.
    @Published var recommendedCaptureAngle: Double = -1
    /// Legacy videoOrientation.rawValue; -1 if N/A
    @Published var videoOrientationRaw: Int = -1
    @Published var connectionRotationExplicitlySet: Bool = false
    /// windowScene.interfaceOrientation.rawValue
    @Published var interfaceOrientationRaw: Int = 0
    /// UIDevice.current.orientation.rawValue
    @Published var deviceOrientationRaw: Int = 0
    /// CGImagePropertyOrientation passed to VNImageRequestHandler
    @Published var visionOrientationRaw: UInt32 = 0
    @Published var lensLabel: String = "1×"

    // OCR
    @Published var lastOCRText: String = ""
    @Published var lastOCRConfidence: Float = 0
    @Published var lastOCRObservationCount: Int = 0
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

    // TTS
    @Published var lastTTSVoiceID: String = ""

    // ROI crop thumbnail (the exact image slice Vision processes)
    @Published var lastROICrop: UIImage? = nil

    // Errors
    @Published var lastError: String = ""
    @Published var lastEventTimestamp: Date = Date()

    // StoreKit tip jar diagnostics
    @Published var tipRequestedIDs: [String] = []
    @Published var tipReturnedCount: Int = -1
    @Published var tipLoadError: String = ""
    @Published var tipLoadNote: String = ""

    func reset() {
        framesRequested = 0; framesReceived = 0; framesOCRd = 0
        bufferWidth = 0; bufferHeight = 0
        videoRotationAngle = -1; recommendedCaptureAngle = -1
        videoOrientationRaw = -1
        connectionRotationExplicitlySet = false
        interfaceOrientationRaw = 0; deviceOrientationRaw = 0
        visionOrientationRaw = 0; lensLabel = "1×"
        lastOCRText = ""; lastOCRConfidence = 0; lastOCRObservationCount = 0
        visionROI = .zero
        stabilizerState = .empty; stabilizerSkipReason = ""
        lastParsedSpeaker = nil; lastParsedText = ""
        queueDepth = 0; lastEnqueuedText = ""
        lastTTSVoiceID = ""
        lastError = ""; lastROICrop = nil
        tipRequestedIDs = []; tipReturnedCount = -1
        tipLoadError = ""; tipLoadNote = ""
    }
}
