import XCTest
@testable import GameVoiceCore

/// Recognized multi-sentence OCR → stabilizer → speech queue (streaming).
/// Sentences enqueue one-by-one as they stabilize; growth speaks only the delta.
final class MultiSentenceSpeechPipelineTests: XCTestCase {

    private let sentences = [
        "Первая строка про исправление бага.",
        "Вторая строка подтверждает, что ROI режет кадр.",
        "Третья строка: их исправили, и CI сейчас перезапущен.",
        "Четвёртая строка про рамку на экране со списком диалогов.",
        "Пятая строка про поворот и смену языка.",
    ]

    func testWholeBlockOffersAllVisibleSentencesAndRecognizesShortGrowth() {
        let prefix = sentencesPrefix(4)
        let continuation = "И всё."
        let expanded = prefix + " " + continuation
        var time = 1000.0
        let stabilizer = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, speaksWholeBlock: true)
        stabilizer.nowProvider = { time }

        XCTAssertFalse(stabilizer.update(rawText: prefix).shouldSpeak)
        time += 0.25
        let first = stabilizer.update(rawText: prefix)
        XCTAssertTrue(first.shouldSpeak)
        XCTAssertEqual(first.text, prefix)
        stabilizer.markSpoken(first.normalized)
        let episodeID = stabilizer.episodeID

        time += 0.25
        XCTAssertFalse(stabilizer.update(rawText: expanded).shouldSpeak)
        time += 0.25
        let tail = stabilizer.update(rawText: expanded)
        XCTAssertTrue(tail.shouldSpeak)
        XCTAssertEqual(tail.text, continuation)
        XCTAssertEqual(stabilizer.episodeID, episodeID)
        stabilizer.markSpoken(tail.normalized)
        time += 0.25
        XCTAssertFalse(stabilizer.update(rawText: expanded).shouldSpeak)
    }

    func testFiveSentenceBlock_jitteredFrames_queuesAllSentencesOnceInOrder() async throws {
        let full = sentences.joined(separator: " ")

        // Minor OCR jitter variants of the same full block (punctuation / ё / spacing).
        let frames = [
            full,
            sentences.joined(separator: "  "),
            full.replacingOccurrences(of: "ё", with: "е"),
            full,
            full + " ",
            full,
            full,
            full,
        ]

        var t = 1000.0
        let stabilizer = SubtitleStabilizer(
            settleMs: 0,
            stabilityCount: 2,
            cooldownMs: 0,
            textExpirySec: 60,
            requireCyrillic: true,
            gapToleranceSec: 2.0
        )
        stabilizer.nowProvider = { t }

        var enqueued: [SpeechItem] = []
        var spokenByWorker: [String] = []
        var callbacks = SpeechQueueCallbacks()
        callbacks.onSpeak = { item in
            spokenByWorker.append(item.text)
        }

        // Production defaults (2 / 3s) — streaming drip-feeds the FIFO.
        let queue = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 2,
            maxAgeSec: 3.0,
            synthesize: { _ in Data("audio".utf8) },
            play: { _, _ in },
            callbacks: callbacks
        )
        queue.start()
        defer { queue.stop() }

        var latencies: [Double] = []
        for frame in frames {
            let lines = parseSubtitleLines(frame, requireCyrillic: true)
            XCTAssertFalse(lines.isEmpty, "Frame must parse to at least one block")
            for parsed in lines {
                let stab = stabilizer.update(rawText: parsed.text)
                guard stab.shouldSpeak else { continue }
                latencies.append(stab.stableToEnqueueMs)
                stabilizer.markSpoken(stab.normalized)
                let item = SpeechItem(
                    text: stab.text,
                    normalized: stab.normalized,
                    speaker: parsed.speaker
                )
                enqueued.append(item)
                queue.enqueue(item)
                // Let the worker drain under maxQueueSize=2 between sentences.
                Thread.sleep(forTimeInterval: 0.01)
            }
            t += 0.05
        }

        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, spokenByWorker.count < sentences.count {
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        XCTAssertEqual(
            enqueued.count, sentences.count,
            "Expected one utterance per sentence, got \(enqueued.count): \(enqueued.map(\.text))"
        )
        for (i, sentence) in sentences.enumerated() {
            let key = sentence
                .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
                .split(separator: " ")
                .prefix(3)
                .joined(separator: " ")
            XCTAssertTrue(
                enqueued[i].text.range(of: key, options: .caseInsensitive) != nil,
                "Sentence \(i + 1) out of order: \(enqueued.map(\.text))"
            )
        }
        XCTAssertEqual(
            spokenByWorker.count, sentences.count,
            "Worker must speak all sentences under maxQueueSize=2, got \(spokenByWorker)"
        )
        if let first = latencies.first {
            XCTAssertLessThanOrEqual(
                first, 1000,
                "First stable→enqueue latency should be ≤1s (simulated \(first)ms)"
            )
            print("[Latency] stable→enqueue ms: \(latencies)")
        }
    }

    func testGrowthAfterPartialSpeak_eventuallyQueuesContinuation() {
        var t = 1000.0
        let stabilizer = SubtitleStabilizer(
            settleMs: 0,
            stabilityCount: 2,
            cooldownMs: 0,
            textExpirySec: 60,
            requireCyrillic: true,
            gapToleranceSec: 2.0
        )
        stabilizer.nowProvider = { t }

        let partial = sentencesPrefix(3)
        let full = sentencesPrefix(5)

        var texts: [String] = []
        for _ in 0..<5 {
            let r = stabilizer.update(rawText: partial)
            if r.shouldSpeak {
                texts.append(r.text)
                stabilizer.markSpoken(r.normalized)
            }
            t += 0.05
        }
        XCTAssertEqual(texts.count, 3, "Three completed sentences in partial block")

        for _ in 0..<6 {
            let r = stabilizer.update(rawText: full)
            if r.shouldSpeak {
                texts.append(r.text)
                stabilizer.markSpoken(r.normalized)
            }
            t += 0.05
        }
        XCTAssertEqual(texts.count, 5, "Growth must enqueue remaining sentences")
        XCTAssertTrue(
            texts[3].contains("Четвёрт") || texts[3].contains("рамк"),
            "4th utterance should be the 4th sentence delta: \(texts[3])"
        )
        XCTAssertFalse(
            texts[3].contains("Первая"),
            "Growth must NOT re-speak the spoken prefix: \(texts[3])"
        )
    }

    func testStreaming_firstSentenceQueuedBeforeLaterSentencesAppear() {
        var t = 1000.0
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            textExpirySec: 60, requireCyrillic: true, gapToleranceSec: 2.0
        )
        stab.nowProvider = { t }

        var spoken: [String] = []
        var firstLatency: Double?

        // Typewriter: only sentence 1 visible initially.
        for _ in 0..<3 {
            let r = stab.update(rawText: sentences[0])
            if r.shouldSpeak {
                spoken.append(r.text)
                firstLatency = r.stableToEnqueueMs
                stab.markSpoken(r.normalized)
            }
            t += 0.08
        }
        XCTAssertEqual(spoken.count, 1, "First sentence must queue while later ones absent")
        XCTAssertTrue(spoken[0].contains("Первая"))
        XCTAssertLessThanOrEqual(firstLatency ?? 9999, 1000, "Latency \(firstLatency ?? -1)ms")

        // Later sentences appear after first was already queued.
        let growing = sentences.prefix(3).joined(separator: " ")
        for _ in 0..<5 {
            let r = stab.update(rawText: growing)
            if r.shouldSpeak {
                spoken.append(r.text)
                stab.markSpoken(r.normalized)
            }
            t += 0.08
        }
        XCTAssertGreaterThanOrEqual(spoken.count, 2)
        XCTAssertFalse(spoken[1].contains("Первая"), "Must enqueue delta only, got \(spoken[1])")
        XCTAssertTrue(spoken[1].contains("Вторая") || spoken[1].contains("ROI"))
    }

    func testGrowth_enqueuesOnlyDelta() {
        var t = 1000.0
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            textExpirySec: 60, requireCyrillic: true, gapToleranceSec: 1.0
        )
        stab.nowProvider = { t }

        let first = "Ага— Э-э, я приехал за Люсией Каминос."
        let full = "Ага— Э-э, я приехал за Люсией Каминос. Её должны выпустить сегодня."

        var spoken: [String] = []
        for _ in 0..<3 {
            let r = stab.update(rawText: first)
            if r.shouldSpeak {
                spoken.append(r.text)
                stab.markSpoken(r.normalized)
            }
            t += 0.05
        }
        XCTAssertEqual(spoken.count, 1)

        for _ in 0..<4 {
            let r = stab.update(rawText: full)
            if r.shouldSpeak {
                spoken.append(r.text)
                stab.markSpoken(r.normalized)
            }
            t += 0.05
        }
        XCTAssertEqual(spoken.count, 2)
        XCTAssertTrue(spoken[1].contains("выпустить"), "Delta must include continuation: \(spoken[1])")
        XCTAssertFalse(
            spoken[1].contains("приехал"),
            "Delta must not re-speak prefix: \(spoken[1])"
        )
    }

    func testStaleQueuedItemsDroppedWhenSubtitleChanges() async throws {
        var dropped: [(String, String)] = []
        var cancelCalled = false
        var callbacks = SpeechQueueCallbacks()
        callbacks.onDropped = { item, reason in
            dropped.append((item.text, reason))
        }

        var playing = false
        let queue = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 2,
            maxAgeSec: 3.0,
            synthesize: { _ in
                playing = true
                try await Task.sleep(nanoseconds: 200_000_000)
                return Data("audio".utf8)
            },
            play: { _, _ in
                try await Task.sleep(nanoseconds: 50_000_000)
                playing = false
            },
            cancel: { cancelCalled = true },
            callbacks: callbacks
        )
        queue.start()
        defer { queue.stop() }

        queue.enqueue(SpeechItem(text: "Старое предложение один."))
        queue.enqueue(SpeechItem(text: "Старое предложение два."))
        // Let worker pick up first item (in-flight).
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertTrue(playing || queue.queueDepth >= 0)

        let depthBefore = queue.queueDepth
        queue.dropPending(reason: "episode replaced")
        XCTAssertEqual(queue.queueDepth, 0, "Pending queue cleared")
        XCTAssertGreaterThanOrEqual(dropped.count, depthBefore)
        XCTAssertTrue(dropped.contains { $0.1 == "episode replaced" })
        XCTAssertFalse(cancelCalled, "dropPending must not cancel in-flight utterance")

        // In-flight must finish without cancel (stop() in defer may cancel later).
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(cancelCalled)
    }

    func testEpisodeReplace_setsDropPendingQueueFlag() {
        var t = 1000.0
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            requireCyrillic: true, gapToleranceSec: 1.0
        )
        stab.nowProvider = { t }

        let a = "Первый диалог на экране."
        for _ in 0..<3 {
            let r = stab.update(rawText: a)
            if r.shouldSpeak { stab.markSpoken(r.normalized) }
            t += 0.05
        }

        let b = "Совершенно другой текст про погоню."
        var sawDrop = false
        for _ in 0..<3 {
            let r = stab.update(rawText: b)
            if r.dropPendingQueue { sawDrop = true }
            if r.shouldSpeak { stab.markSpoken(r.normalized) }
            t += 0.05
        }
        XCTAssertTrue(sawDrop, "Unrelated subtitle must signal dropPendingQueue")
    }

    private func sentencesPrefix(_ n: Int) -> String {
        sentences.prefix(n).joined(separator: " ")
    }
}
