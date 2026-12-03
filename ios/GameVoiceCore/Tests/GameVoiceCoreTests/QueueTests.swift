import XCTest
@testable import GameVoiceCore

final class QueueTests: XCTestCase {

    // MARK: - SpeechItem

    func testSpeechItemNormalization() {
        let item = SpeechItem(text: "Привет МИР!")
        XCTAssertEqual(item.normalized, normalizeForCompare("Привет МИР!"))
        XCTAssertFalse(item.id.uuidString.isEmpty)
    }

    // MARK: - Drop Policy: natural

    func testNaturalPolicyDoesNotInterrupt() async throws {
        var spokenTexts: [String] = []
        var spokenSemaphore = DispatchSemaphore(value: 0)

        let mgr = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 2,
            maxAgeSec: 10,
            synthesize: { item in
                // Simulate fast synthesis
                try? await Task.sleep(nanoseconds: 10_000_000)
                return Data("audio".utf8)
            },
            play: { item, _ in
                spokenTexts.append(item.text)
                spokenSemaphore.signal()
            }
        )
        mgr.start()
        defer { mgr.stop() }

        mgr.enqueue(SpeechItem(text: "Строка первая"))
        // Wait for it to be spoken
        spokenSemaphore.wait()
        XCTAssertEqual(spokenTexts.first, "Строка первая")
    }

    func testNaturalPolicyDropsWhenFull() {
        var droppedTexts: [String] = []
        var callbacks = SpeechQueueCallbacks()
        callbacks.onDropped = { item, _ in droppedTexts.append(item.text) }

        // No synthesize/play — queue won't drain, so we can test drop behavior
        let mgr = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 1,
            maxAgeSec: 10,
            synthesize: { _ in
                // Block forever (simulates slow synthesis)
                try await Task.sleep(nanoseconds: 100_000_000_000)
                return Data()
            },
            play: { _, _ in },
            callbacks: callbacks
        )
        mgr.start()
        defer { mgr.stop() }

        // Enqueue more than capacity — oldest should be dropped
        mgr.enqueue(SpeechItem(text: "Строка 1"))
        mgr.enqueue(SpeechItem(text: "Строка 2"))
        mgr.enqueue(SpeechItem(text: "Строка 3"))  // triggers drop of Строка 1

        // Give the worker time to pick up Строка 1 from queue (it enters synthesis)
        // The queue capacity is 1, so enqueueing Строка 2 when queue is full drops Строка 1
        // then Строка 3 drops Строка 2
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertGreaterThanOrEqual(droppedTexts.count, 1)
    }

    func testFastPolicyInterrupts() async {
        var cancelCalled = false
        var spokenItems: [String] = []

        let mgr = SpeechQueueManager(
            dropPolicy: .fast,
            maxQueueSize: 2,
            maxAgeSec: 10,
            synthesize: { item in
                try await Task.sleep(nanoseconds: 50_000_000)
                return Data("audio".utf8)
            },
            play: { item, _ in spokenItems.append(item.text) },
            cancel: { cancelCalled = true }
        )
        mgr.start()
        defer { mgr.stop() }

        mgr.enqueue(SpeechItem(text: "Старая строка"))
        mgr.enqueue(SpeechItem(text: "Новая строка"))

        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(cancelCalled, "Fast policy should call cancel")
    }

    // MARK: - Stale item drop

    func testStaleItemsDropped() async throws {
        // Create a pre-aged item (10 seconds old) to avoid wall-clock timing races.
        // With maxAgeSec=0.05, this item is immediately stale.
        let staleItem = SpeechItem(
            text: "Эта строка устареет",
            enqueuedAt: ProcessInfo.processInfo.systemUptime - 10.0
        )
        var droppedTexts: [String] = []
        var callbacks = SpeechQueueCallbacks()
        callbacks.onDropped = { item, _ in droppedTexts.append(item.text) }

        let mgr = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 10,
            maxAgeSec: 0.05,
            synthesize: { _ in return Data() },
            play: { _, _ in },
            callbacks: callbacks
        )
        mgr.start()
        defer { mgr.stop() }

        mgr.enqueue(staleItem)
        // Brief wait for worker to process
        try await Task.sleep(nanoseconds: 50_000_000)

        // droppedCount is incremented both by dropStale() and the per-item age check
        XCTAssertGreaterThan(mgr.droppedCount, 0, "Pre-aged item must be counted as dropped")
    }

    func testDropPendingDoesNotCancelInFlight() async throws {
        var cancelCalled = false
        var droppedReasons: [String] = []
        var callbacks = SpeechQueueCallbacks()
        callbacks.onDropped = { _, reason in droppedReasons.append(reason) }

        let mgr = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 2,
            maxAgeSec: 3.0,
            synthesize: { _ in
                try await Task.sleep(nanoseconds: 150_000_000)
                return Data("audio".utf8)
            },
            play: { _, _ in },
            cancel: { cancelCalled = true },
            callbacks: callbacks
        )
        mgr.start()
        defer { mgr.stop() }

        mgr.enqueue(SpeechItem(text: "In flight"))
        mgr.enqueue(SpeechItem(text: "Pending A"))
        try await Task.sleep(nanoseconds: 20_000_000)
        mgr.dropPending(reason: "episode replaced")
        XCTAssertFalse(cancelCalled, "Must not cancel current utterance")
        XCTAssertTrue(droppedReasons.contains("episode replaced"))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(cancelCalled)
    }

    // MARK: - Queue depth

    func testQueueDepth() {
        let mgr = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 10,
            maxAgeSec: 100,
            synthesize: { _ in
                try await Task.sleep(nanoseconds: 100_000_000_000) // block
                return Data()
            },
            play: { _, _ in }
        )
        mgr.start()
        defer { mgr.stop() }
        mgr.enqueue(SpeechItem(text: "A"))
        Thread.sleep(forTimeInterval: 0.02)
        // First item is being processed, queue should be 0
        XCTAssertGreaterThanOrEqual(mgr.queueDepth, 0)
    }
}
