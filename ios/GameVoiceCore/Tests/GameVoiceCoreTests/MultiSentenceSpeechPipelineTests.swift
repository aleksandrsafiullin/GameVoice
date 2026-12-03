import XCTest
@testable import GameVoiceCore

/// Recognized multi-sentence OCR → stabilizer → speech queue.
/// A stable 5-sentence block with frame-to-frame OCR jitter must enqueue
/// every sentence once, in order (no silent tail, no duplicates).
final class MultiSentenceSpeechPipelineTests: XCTestCase {

    func testFiveSentenceBlock_jitteredFrames_queuesAllSentencesOnceInOrder() async throws {
        let sentences = [
            "Первая строка про исправление бага.",
            "Вторая строка подтверждает, что ROI режет кадр.",
            "Третья строка: их исправили, и CI сейчас перезапущен.",
            "Четвёртая строка про рамку на экране со списком диалогов.",
            "Пятая строка про поворот и смену языка.",
        ]
        let full = sentences.joined(separator: " ")

        // Minor OCR jitter variants of the same full block (punctuation / ё / spacing).
        let frames = [
            full,
            sentences.joined(separator: "  "),
            full.replacingOccurrences(of: "ё", with: "е"),
            full,
            full + " ",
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
        var callbacks = SpeechQueueCallbacks()
        callbacks.onSpeak = { item in
            enqueued.append(item)
        }

        let queue = SpeechQueueManager(
            dropPolicy: .natural,
            maxQueueSize: 8,
            maxAgeSec: 30,
            synthesize: { _ in Data("audio".utf8) },
            play: { _, _ in
                try? await Task.sleep(nanoseconds: 5_000_000)
            },
            callbacks: callbacks
        )
        queue.start()
        defer { queue.stop() }

        // Mirror AppViewModel.handleOCRResult: parse lines → stabilize → enqueue.
        for frame in frames {
            let lines = parseSubtitleLines(frame, requireCyrillic: true)
            XCTAssertFalse(lines.isEmpty, "Frame must parse to at least one block")
            for parsed in lines {
                let stab = stabilizer.update(rawText: parsed.text)
                guard stab.shouldSpeak else { continue }
                stabilizer.markSpoken(stab.normalized)
                queue.enqueue(
                    SpeechItem(
                        text: stab.text,
                        normalized: stab.normalized,
                        speaker: parsed.speaker
                    )
                )
            }
            t += 0.05
        }

        // Drain worker.
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, enqueued.isEmpty {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertFalse(enqueued.isEmpty, "Stable multi-sentence block must enqueue speech")
        // Exactly one utterance for the episode (not 5 duplicate partials).
        XCTAssertEqual(
            enqueued.count, 1,
            "Expected one queued utterance for a stable block, got \(enqueued.count): \(enqueued.map(\.text))"
        )

        let spoken = enqueued[0].text
        var searchFrom = spoken.startIndex
        for (i, sentence) in sentences.enumerated() {
            let key = sentence
                .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
                .split(separator: " ")
                .prefix(3)
                .joined(separator: " ")
            guard let range = spoken.range(of: key, options: .caseInsensitive, range: searchFrom..<spoken.endIndex) else {
                XCTFail("Sentence \(i + 1) missing or out of order in queued text: '\(spoken)'")
                return
            }
            searchFrom = range.upperBound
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
        for _ in 0..<3 {
            let r = stabilizer.update(rawText: partial)
            if r.shouldSpeak {
                texts.append(r.text)
                stabilizer.markSpoken(r.normalized)
            }
            t += 0.05
        }
        XCTAssertEqual(texts.count, 1, "Partial block should speak once")

        for _ in 0..<4 {
            let r = stabilizer.update(rawText: full)
            if r.shouldSpeak {
                texts.append(r.text)
                stabilizer.markSpoken(r.normalized)
            }
            t += 0.05
        }
        XCTAssertEqual(texts.count, 2, "Growth must enqueue the extended block")
        XCTAssertTrue(
            texts[1].contains("Пятая") || texts[1].contains("поворот"),
            "Continuation must be present in the re-queued utterance: \(texts[1])"
        )
    }

    private func sentencesPrefix(_ n: Int) -> String {
        let all = [
            "Первая строка про исправление бага.",
            "Вторая строка подтверждает, что ROI режет кадр.",
            "Третья строка: их исправили, и CI сейчас перезапущен.",
            "Четвёртая строка про рамку на экране со списком диалогов.",
            "Пятая строка про поворот и смену языка.",
        ]
        return all.prefix(n).joined(separator: " ")
    }
}
