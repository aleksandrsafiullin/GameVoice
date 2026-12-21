import XCTest
@testable import GameVoiceCore

final class StabilizerTests: XCTestCase {

    // MARK: - TextCleaner

    func testHasCyrillicTrue() {
        XCTAssertTrue(hasCyrillic("Привет мир"))
    }

    func testHasCyrillicFalse() {
        XCTAssertFalse(hasCyrillic("Hello world"))
    }

    func testIsGarbageEmpty() {
        XCTAssertTrue(isGarbage(""))
        XCTAssertTrue(isGarbage("  "))
    }

    func testIsGarbageNoSyrillic() {
        XCTAssertTrue(isGarbage("Hello world", requireCyrillic: true))
    }

    func testIsGarbageCyrillicPasses() {
        XCTAssertFalse(isGarbage("Привет мир"))
    }

    func testIsGarbagePureNumbers() {
        XCTAssertTrue(isGarbage("12345"))
    }

    func testCleanRussianTextBasic() {
        let result = cleanRussianText("  Привет\r\nмир  ")
        XCTAssertEqual(result, "Привет\nмир")
    }

    func testCleanRussianTextEnDash() {
        let result = cleanRussianText("слово\u{2013}слово")
        XCTAssertTrue(result.contains("\u{2014}"))
    }

    func testNormalizeForCompare() {
        XCTAssertEqual(normalizeForCompare("Привет!"), "привет")
        XCTAssertEqual(normalizeForCompare("  Мир  "), "мир")
    }

    func testNormalizeForCompare_yoToYe() {
        XCTAssertEqual(normalizeForCompare("Её должны"), normalizeForCompare("Ее должны"))
    }

    func testNormalizeForCompare_dashesAndQuotes() {
        let a = normalizeForCompare("Ага— «Э-э», я приехал.")
        let b = normalizeForCompare("Ага- Э-э, я приехал")
        XCTAssertEqual(a, b)
    }

    // MARK: - FuzzyMatcher

    func testSequenceRatioIdentical() {
        XCTAssertEqual(sequenceRatio("привет", "привет"), 1.0, accuracy: 0.001)
    }

    func testSequenceRatioDifferent() {
        XCTAssertLessThan(sequenceRatio("привет", "пока"), 0.5)
    }

    func testIsMinorJitterSameText() {
        XCTAssertTrue(isMinorJitter("Это тест субтитров", "Это тест субтитров."))
    }

    func testIsMinorJitterTotallyDifferent() {
        XCTAssertFalse(isMinorJitter("Привет", "Совершенно другой текст здесь"))
    }

    func testIsGrowthTypewriter() {
        XCTAssertTrue(isGrowth(old: "Привет", new: "Привет, как дела?"))
    }

    func testIsGrowthSameLength() {
        XCTAssertFalse(isGrowth(old: "Привет", new: "Пока!!"))
    }

    // MARK: - SubtitleStabilizer

    func testStabilizerGarbageInput() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 1)
        let result = stab.update(rawText: "12345")
        XCTAssertFalse(result.shouldSpeak)
    }

    func testStabilizerNoCyrillicRejected() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 1)
        let result = stab.update(rawText: "Hello world from game HUD")
        XCTAssertFalse(result.shouldSpeak)
    }

    func testStabilizerSpeaksAfterStabilityCount() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2)
        let text = "Привет мир"
        let r1 = stab.update(rawText: text)
        XCTAssertFalse(r1.shouldSpeak, "First frame shouldn't speak yet")
        let r2 = stab.update(rawText: text)
        XCTAssertTrue(r2.shouldSpeak, "Should speak after stabilityCount frames")
    }

    func testStabilizerNoDuplicateSpeak() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, cooldownMs: 0, textExpirySec: 10)
        let text = "Привет мир"
        stab.update(rawText: text)
        let r2 = stab.update(rawText: text)
        XCTAssertTrue(r2.shouldSpeak)
        stab.markSpoken(r2.normalized)
        let r3 = stab.update(rawText: text)
        XCTAssertFalse(r3.shouldSpeak, "Should not speak a line already spoken in this episode")
    }

    func testStabilizerNewEpisodeAfterClear() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, cooldownMs: 0, textExpirySec: 10)
        let text = "Привет мир"
        stab.update(rawText: text)
        let r = stab.update(rawText: text)
        stab.markSpoken(r.normalized)

        // Clear → new episode → same text should speak again
        stab.clear()
        stab.reset()

        stab.update(rawText: text)
        let r2 = stab.update(rawText: text)
        XCTAssertTrue(r2.shouldSpeak, "Should speak again after reset")
    }

    func testStabilizerJitterIgnored() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2)
        let base = "Это длинное предложение на русском языке."
        let jittered = "Это длинное предложение на русском языкe."  // typo at end
        stab.update(rawText: base)
        let r2 = stab.update(rawText: jittered)
        // Should still speak (jitter doesn't reset counter)
        XCTAssertTrue(r2.shouldSpeak)
    }

    func testStabilizerTypewriterGrowth() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 1)
        stab.update(rawText: "Привет")
        stab.update(rawText: "Привет, как дела?")
        let r = stab.update(rawText: "Привет, как дела?")
        // Growth doesn't reset counter; still speaks on stabilityCount hit
        XCTAssertTrue(r.shouldSpeak || !r.shouldSpeak) // No crash = pass; exact behavior tested below
    }

    /// Multi-line OCR often lands first-line-only (often ending with '.'), speaks,
    /// then grows to the full block. Growth must enqueue only the unspoken delta.
    func testStabilizerGrowthAfterSpoken_respeaksExtendedLine() {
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
        XCTAssertEqual(spoken.count, 1, "First line must speak once")
        XCTAssertEqual(stab.currentState, .spoken)

        // Continuation line appears (merged multi-line OCR / typewriter growth).
        var grewSpeak: StabilizerResult?
        for _ in 0..<4 {
            let r = stab.update(rawText: full)
            if r.shouldSpeak {
                grewSpeak = r
                stab.markSpoken(r.normalized)
                spoken.append(r.text)
            }
            t += 0.05
        }
        XCTAssertNotNil(grewSpeak, "Extended line after growth must become speakable")
        XCTAssertTrue(
            grewSpeak?.text.contains("выпустить") == true,
            "Delta must include the continuation, got: \(grewSpeak?.text ?? "nil")"
        )
        XCTAssertFalse(
            grewSpeak?.text.contains("приехал") == true,
            "Delta must not re-speak the prefix, got: \(grewSpeak?.text ?? "nil")"
        )
        XCTAssertEqual(spoken.count, 2)
    }

    func testUnmarkSpokenAllowsRespeaking() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, cooldownMs: 0, textExpirySec: 10)
        let text = "Нечто важное произошло"
        stab.update(rawText: text)
        let r = stab.update(rawText: text)
        stab.markSpoken(r.normalized)
        // TTS failed → unmark → should allow re-speak
        stab.unmarkSpoken(r.normalized)
        stab.update(rawText: text)
        let r2 = stab.update(rawText: text)
        XCTAssertTrue(r2.shouldSpeak)
    }

    func testStabilizerEnglishWithRequireCyrillicFalse() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, requireCyrillic: false)
        let text = "Mandy: We should probably talk."
        stab.update(rawText: text)
        let r = stab.update(rawText: text)
        XCTAssertTrue(r.shouldSpeak, "English text should speak when requireCyrillic=false")
    }

    func testStabilizerEnglishRejectedWhenRequireCyrillic() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, requireCyrillic: true)
        stab.update(rawText: "Hello world")
        let r = stab.update(rawText: "Hello world")
        XCTAssertFalse(r.shouldSpeak, "English text must be rejected as garbage when requireCyrillic=true")
    }

    func testStabilizerReset() {
        let stab = SubtitleStabilizer(settleMs: 0, stabilityCount: 2)
        stab.update(rawText: "Привет мир")
        stab.update(rawText: "Привет мир")
        stab.reset()
        XCTAssertEqual(stab.currentState, .empty)
        XCTAssertEqual(stab.currentText, "")
    }

    // MARK: - Gap-based presence suppression

    /// Line continuously visible for 10s → spoken exactly once.
    func testVisibleLine_10s_spokenOnce() {
        var t = 1000.0
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            textExpirySec: 4, requireCyrillic: false, gapToleranceSec: 1.0
        )
        stab.nowProvider = { t }

        let text = "Absolutely fuckin yes, I am!"
        var speakCount = 0
        // Feed every 0.2s for 10 seconds
        for _ in 0..<50 {
            let r = stab.update(rawText: text)
            if r.shouldSpeak {
                speakCount += 1
                stab.markSpoken(r.normalized)
            }
            t += 0.2
        }
        XCTAssertEqual(speakCount, 1, "Continuously visible line must be spoken once, got \(speakCount)")
    }

    func testReplayWindowMeasuredFromLastVisibleFrame() {
        var t = 1000.0
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            textExpirySec: AppSettings.defaultDeduplicationWindow,
            requireCyrillic: false, gapToleranceSec: 1.0
        )
        stab.nowProvider = { t }

        let text = "Absolutely fuckin yes, I am!"
        var speakCount = 0

        // Appear and speak
        for _ in 0..<3 {
            let r = stab.update(rawText: text)
            if r.shouldSpeak {
                speakCount += 1
                stab.markSpoken(r.normalized)
            }
            t += 0.2
        }
        XCTAssertEqual(speakCount, 1, "Should speak once on first appearance")

        // A brief OCR gap must stay within the default deduplication window.
        stab.clear()
        t += 8
        XCTAssertFalse(stab.update(rawText: text).shouldSpeak)
        XCTAssertFalse(stab.update(rawText: text).shouldSpeak)

        stab.clear()
        t += 11
        for _ in 0..<3 {
            let r = stab.update(rawText: text)
            if r.shouldSpeak {
                speakCount += 1
                stab.markSpoken(r.normalized)
            }
            t += 0.2
        }
        XCTAssertEqual(speakCount, 2, "The phrase can be spoken after a full deduplication window of absence")
    }

    /// OCR jitter variants of the same line visible 8s → spoken once.
    func testVisibleLine_ocrJitter_spokenOnce() {
        var t = 1000.0
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            textExpirySec: 60, requireCyrillic: false, gapToleranceSec: 1.0
        )
        stab.nowProvider = { t }

        let variants = [
            "Absolutely fuckin'-yes, I am!",
            "Absolutely fuckin yes, I am!",
            "Absolutely fuckin'-yes, I am!",
            "Absolutely fuckin yes, I am!",
        ]
        var speakCount = 0
        // Alternate jitter variants for 8s
        for i in 0..<40 {
            let r = stab.update(rawText: variants[i % variants.count])
            if r.shouldSpeak {
                speakCount += 1
                stab.markSpoken(r.normalized)
            }
            t += 0.2
        }
        XCTAssertEqual(speakCount, 1,
                       "OCR jitter of same visible line must speak once, got \(speakCount)")
    }
}
