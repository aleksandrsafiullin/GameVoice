import Foundation

// MARK: - Stats tracker
// Thread-safe. Stores last N events and running counters.

public final class StatsTracker {
    public let maxEvents: Int
    private let lock = NSLock()

    private var _events: [PipelineEvent] = []
    private var _spokenCount: Int = 0
    private var _dedupedCount: Int = 0
    private var _droppedCount: Int = 0
    private var _errorCount: Int = 0

    // Rolling average latencies (exponential moving average, α = 0.2)
    private var _avgCaptureToOCR: Double? = nil
    private var _avgOCRToSynth: Double? = nil
    private var _avgSynthToAudio: Double? = nil
    private static let ema: Double = 0.2

    public init(maxEvents: Int = 20) {
        self.maxEvents = maxEvents
    }

    public func record(_ event: PipelineEvent) {
        lock.lock(); defer { lock.unlock() }
        _events.append(event)
        if _events.count > maxEvents { _events.removeFirst() }
        switch event.kind {
        case .spoken:
            _spokenCount += 1
            update(avg: &_avgCaptureToOCR, with: event.captureToOCRMs)
            update(avg: &_avgOCRToSynth, with: event.ocrToSynthMs)
            update(avg: &_avgSynthToAudio, with: event.synthToAudioMs)
        case .deduped: _dedupedCount += 1
        case .dropped: _droppedCount += 1
        case .error:   _errorCount += 1
        case .ocrEmpty, .ocrJitter: break
        }
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        _events.removeAll()
        _spokenCount = 0; _dedupedCount = 0; _droppedCount = 0; _errorCount = 0
        _avgCaptureToOCR = nil; _avgOCRToSynth = nil; _avgSynthToAudio = nil
    }

    public var events: [PipelineEvent] {
        lock.lock(); defer { lock.unlock() }
        return _events
    }
    public var spokenCount: Int   { lock.lock(); defer { lock.unlock() }; return _spokenCount }
    public var dedupedCount: Int  { lock.lock(); defer { lock.unlock() }; return _dedupedCount }
    public var droppedCount: Int  { lock.lock(); defer { lock.unlock() }; return _droppedCount }
    public var errorCount: Int    { lock.lock(); defer { lock.unlock() }; return _errorCount }

    public var avgCaptureToOCRMs: Double? {
        lock.lock(); defer { lock.unlock() }; return _avgCaptureToOCR
    }
    public var avgOCRToSynthMs: Double? {
        lock.lock(); defer { lock.unlock() }; return _avgOCRToSynth
    }
    public var avgSynthToAudioMs: Double? {
        lock.lock(); defer { lock.unlock() }; return _avgSynthToAudio
    }

    private func update(avg: inout Double?, with value: Double?) {
        guard let v = value else { return }
        if avg == nil { avg = v } else { avg = Self.ema * v + (1 - Self.ema) * avg! }
    }
}
