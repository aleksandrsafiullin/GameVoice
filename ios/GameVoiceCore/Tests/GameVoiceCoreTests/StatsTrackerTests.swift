import XCTest
@testable import GameVoiceCore

final class StatsTrackerTests: XCTestCase {

    func testInitialCountsAreZero() {
        let tracker = StatsTracker()
        XCTAssertEqual(tracker.spokenCount, 0)
        XCTAssertEqual(tracker.dedupedCount, 0)
        XCTAssertEqual(tracker.droppedCount, 0)
        XCTAssertEqual(tracker.errorCount, 0)
        XCTAssertNil(tracker.avgCaptureToOCRMs)
    }

    func testSpokenCountIncreases() {
        let tracker = StatsTracker()
        let event = PipelineEvent(kind: .spoken, text: "Привет", captureToOCRMs: 50, ocrToSynthMs: 20, synthToAudioMs: 30)
        tracker.record(event)
        XCTAssertEqual(tracker.spokenCount, 1)
    }

    func testDedupedCountIncreases() {
        let tracker = StatsTracker()
        tracker.record(PipelineEvent(kind: .deduped, text: "Привет"))
        XCTAssertEqual(tracker.dedupedCount, 1)
    }

    func testDroppedCountIncreases() {
        let tracker = StatsTracker()
        tracker.record(PipelineEvent(kind: .dropped, text: "Строка"))
        XCTAssertEqual(tracker.droppedCount, 1)
    }

    func testErrorCountIncreases() {
        let tracker = StatsTracker()
        tracker.record(PipelineEvent(kind: .error, text: "", detail: "TTS failed"))
        XCTAssertEqual(tracker.errorCount, 1)
    }

    func testLatencyAverageComputed() {
        let tracker = StatsTracker()
        tracker.record(PipelineEvent(kind: .spoken, text: "A", captureToOCRMs: 100))
        XCTAssertNotNil(tracker.avgCaptureToOCRMs)
        XCTAssertEqual(tracker.avgCaptureToOCRMs!, 100, accuracy: 1)
    }

    func testEMALatencyUpdate() {
        let tracker = StatsTracker()
        tracker.record(PipelineEvent(kind: .spoken, text: "A", captureToOCRMs: 100))
        tracker.record(PipelineEvent(kind: .spoken, text: "B", captureToOCRMs: 200))
        // EMA α=0.2: second = 0.2*200 + 0.8*100 = 40 + 80 = 120
        XCTAssertEqual(tracker.avgCaptureToOCRMs!, 120, accuracy: 1)
    }

    func testMaxEventsRetained() {
        let tracker = StatsTracker(maxEvents: 5)
        for i in 0..<10 {
            tracker.record(PipelineEvent(kind: .spoken, text: "Line \(i)"))
        }
        XCTAssertEqual(tracker.events.count, 5)
        XCTAssertEqual(tracker.events.last?.text, "Line 9")
    }

    func testReset() {
        let tracker = StatsTracker()
        tracker.record(PipelineEvent(kind: .spoken, text: "A", captureToOCRMs: 100))
        tracker.reset()
        XCTAssertEqual(tracker.spokenCount, 0)
        XCTAssertEqual(tracker.events.count, 0)
        XCTAssertNil(tracker.avgCaptureToOCRMs)
    }
}
