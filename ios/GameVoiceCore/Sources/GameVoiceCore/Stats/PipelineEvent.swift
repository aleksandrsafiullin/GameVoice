import Foundation

// MARK: - Pipeline events and latency stats

public enum EventKind: String, Codable, CaseIterable {
    case spoken
    case deduped
    case dropped
    case error
    case ocrEmpty
    case ocrJitter
}

public struct PipelineEvent: Identifiable, Codable {
    public let id: UUID
    public let timestamp: Date
    public let kind: EventKind
    public let text: String
    public let speaker: String?     // non-nil when a speaker label was parsed
    public let detail: String

    // Latency breakdown (nil if not measured)
    public let captureToOCRMs: Double?
    public let ocrToSynthMs: Double?
    public let synthToAudioMs: Double?

    public init(
        kind: EventKind,
        text: String,
        speaker: String? = nil,
        detail: String = "",
        captureToOCRMs: Double? = nil,
        ocrToSynthMs: Double? = nil,
        synthToAudioMs: Double? = nil
    ) {
        self.id = UUID()
        self.timestamp = Date()
        self.kind = kind
        self.text = text
        self.speaker = speaker
        self.detail = detail
        self.captureToOCRMs = captureToOCRMs
        self.ocrToSynthMs = ocrToSynthMs
        self.synthToAudioMs = synthToAudioMs
    }
}

// MARK: - Latency timing tokens

public struct LatencyToken {
    public let captureTime: Double    // ProcessInfo.processInfo.systemUptime
    public var ocrDoneTime: Double?
    public var synthStartTime: Double?
    public var audioStartTime: Double?

    public init() {
        self.captureTime = ProcessInfo.processInfo.systemUptime
    }

    public var captureToOCRMs: Double? {
        guard let t = ocrDoneTime else { return nil }
        return (t - captureTime) * 1000
    }
    public var ocrToSynthMs: Double? {
        guard let o = ocrDoneTime, let s = synthStartTime else { return nil }
        return (s - o) * 1000
    }
    public var synthToAudioMs: Double? {
        guard let s = synthStartTime, let a = audioStartTime else { return nil }
        return (a - s) * 1000
    }
}
