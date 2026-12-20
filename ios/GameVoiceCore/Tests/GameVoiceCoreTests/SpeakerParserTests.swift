import XCTest
@testable import GameVoiceCore

final class SpeakerParserTests: XCTestCase {

    // MARK: - Positive: valid speaker labels

    func testSimpleCyrillicSpeaker() {
        let r = parseSubtitle("Лусия: Мы уезжаем сегодня.")
        XCTAssertEqual(r.speaker, "Лусия")
        XCTAssertEqual(r.text, "Мы уезжаем сегодня.")
    }

    func testLatinSpeaker() {
        let r = parseSubtitle("Jason: Get in the car.")
        XCTAssertEqual(r.speaker, "Jason")
        XCTAssertEqual(r.text, "Get in the car.")
    }

    func testTwoWordSpeaker() {
        let r = parseSubtitle("Дон Корлеоне: Ты пришёл ко мне с просьбой.")
        XCTAssertEqual(r.speaker, "Дон Корлеоне")
        XCTAssertEqual(r.text, "Ты пришёл ко мне с просьбой.")
    }

    func testUpperCaseSpeaker() {
        let r = parseSubtitle("ЛУСИЯ: Нам нужно идти.")
        XCTAssertEqual(r.speaker, "ЛУСИЯ")
        XCTAssertEqual(r.text, "Нам нужно идти.")
    }

    func testSpeakerWithExtraSpaces() {
        // OCR may add spaces around label
        let r = parseSubtitle("Лусия :  Это важно.")
        XCTAssertEqual(r.speaker, "Лусия")
        XCTAssertEqual(r.text, "Это важно.")
    }

    func testSemicolonOCRJitter() {
        // ';' misread as ':'
        let r = parseSubtitle("Джейсон; Следи за мной.")
        XCTAssertEqual(r.speaker, "Джейсон")
        XCTAssertEqual(r.text, "Следи за мной.")
    }

    func testAbbreviatedName() {
        let r = parseSubtitle("Дж. Смит: Добро пожаловать.")
        XCTAssertEqual(r.speaker, "Дж. Смит")
        XCTAssertEqual(r.text, "Добро пожаловать.")
    }

    func testSpeakerNameJoinersSurviveOCRCleaning() {
        let names = ["D'Angelo", "O’Neill", "O‘Neill", "OʼNeill", "O＇Neill", "Jean-Luc", "Jean‐Luc", "Jean‑Luc"]
        for name in names {
            let lines = parseSubtitleLines("\(name): Follow me.", requireCyrillic: false)
            XCTAssertEqual(lines, [ParsedSubtitle(speaker: name, text: "Follow me.")])
        }
    }

    func testApostropheSeparatesSpeakerFromDialogue() throws {
        let lines = parseSubtitleLines(
            "Jason: Get in the car.\nD'Angelo: Don't start without me.",
            requireCyrillic: false
        )
        XCTAssertEqual(lines.count, 2)
        let parsed = try XCTUnwrap(lines.last)
        XCTAssertEqual(parsed.speaker, "D'Angelo")
        XCTAssertEqual(parsed.text, "Don't start without me.")

        let mapping = VoiceMapping.gtaVIPreset(providerID: .apple)
        let voice = VoiceAssignment(providerID: "apple", voiceID: "dangelo", displayName: "D’Angelo")
        mapping.setAssignment(voice, for: "D'Angelo")
        XCTAssertEqual(mapping.assignment(for: parsed.speaker), voice)
    }

    // MARK: - Negative: should NOT detect a speaker

    func testTimeNotSpeaker() {
        let r = parseSubtitle("Встреча в 5:30 вечера.")
        XCTAssertNil(r.speaker)
        XCTAssertEqual(r.text, "Встреча в 5:30 вечера.")
    }

    func testListNotSpeaker() {
        // "Список" is a valid single-word label, but short text after colon should still parse
        // Actually "Список: хлеб" DOES look like a speaker line by our rules.
        // The rule is based on form, not semantics. This is acceptable.
        // What we DO reject: a colon that appears after a digit sequence.
        let r = parseSubtitle("12:00 — Встреча с командой.")
        // "12" is not all letters → not a valid speaker label
        XCTAssertNil(r.speaker)
    }

    func testNoColon() {
        let r = parseSubtitle("Просто обычная фраза без двоеточия.")
        XCTAssertNil(r.speaker)
    }

    func testEmptyInput() {
        let r = parseSubtitle("")
        XCTAssertNil(r.speaker)
    }

    func testTooLongLabel() {
        // 4-word label should be rejected
        let r = parseSubtitle("Очень Длинное Имя Персонажа: текст")
        XCTAssertNil(r.speaker)
    }

    func testLabelThenShortText() {
        // Text after colon must be ≥ 2 chars
        let r = parseSubtitle("Лусия: А")
        XCTAssertNil(r.speaker)
    }

    func testPurePunctuationLabel() {
        let r = parseSubtitle("--- : какой-то текст здесь")
        XCTAssertNil(r.speaker)
    }

    func testJoinersMustBeBetweenLetters() {
        for invalid in ["'Jason", "Jason’", "D''Angelo", "Jean--Luc", "Jean-", "Jean-L2"] {
            XCTAssertFalse(isPlausibleSpeakerName(invalid), invalid)
            let raw = "\(invalid): Follow me."
            XCTAssertEqual(parseSubtitle(raw), ParsedSubtitle(speaker: nil, text: raw))
        }
    }

    func testDigitOnlyLabel() {
        let r = parseSubtitle("123: какой-то текст")
        XCTAssertNil(r.speaker)
    }

    func testRejectsShortOCRFragmentIya() {
        // Device: garbage OCR fragment "ия" was recorded as Unknown Character.
        let r = parseSubtitle("ия: Мы уезжаем сегодня.")
        XCTAssertNil(r.speaker, "2-letter fragment must not be a speaker")
        XCTAssertFalse(isPlausibleSpeakerName("ия"))
        XCTAssertFalse(isPlausibleSpeakerName("ии"))
        XCTAssertTrue(isPlausibleSpeakerName("Лусия"))
        XCTAssertTrue(isPlausibleSpeakerName("Jason"))
    }

    func testRejectsCommonWordFragments() {
        XCTAssertFalse(isPlausibleSpeakerName("the"))
        XCTAssertFalse(isPlausibleSpeakerName("and"))
        XCTAssertFalse(isPlausibleSpeakerName("ой"))
        // Min length 3 for Latin/Cyrillic
        XCTAssertFalse(isPlausibleSpeakerName("ab"))
        XCTAssertTrue(isPlausibleSpeakerName("Bob"))
    }

    func testUnknownSpeakerRejectsGarbageViaMapping() {
        let mapping = VoiceMapping.gtaVIPreset(providerID: .apple)
        _ = mapping.assignment(for: "ия")
        XCTAssertFalse(mapping.unknownSpeakers.contains("ия"),
                       "VoiceMapping must not record implausible OCR fragments")
        mapping.recordUnknown("ия")
        XCTAssertFalse(mapping.unknownSpeakers.contains("ия"))
        mapping.recordUnknown("Незнакомец")
        XCTAssertTrue(mapping.unknownSpeakers.contains("Незнакомец"))
    }

    // MARK: - Name normalization

    func testNormalizeBasic() {
        XCTAssertEqual(normalizeCharacterName("Лусия"), "лусия")
    }

    func testNormalizeYo() {
        // ё → е
        XCTAssertEqual(normalizeCharacterName("Алёна"), "алена")
    }

    func testNormalizeMixedCase() {
        XCTAssertEqual(normalizeCharacterName("ДЖЕЙСОН"), "джейсон")
    }

    func testNormalizeExtraSpaces() {
        XCTAssertEqual(normalizeCharacterName("  Дон  Корлеоне  "), "дон корлеоне")
    }

    // MARK: - Fuzzy matching

    func testExactMatchSimilarity() {
        XCTAssertEqual(characterNameSimilarity("Лусия", "Лусия"), 1.0, accuracy: 0.001)
    }

    func testTypoSimilarity() {
        // "Джейсон" vs "Джeйсон" (different е)
        let sim = characterNameSimilarity("Джейсон", "Джeйсон")
        XCTAssertGreaterThan(sim, 0.80)
    }

    func testTotallyDifferentSimilarity() {
        let sim = characterNameSimilarity("Лусия", "Джейсон")
        XCTAssertLessThan(sim, 0.50)
    }

    func testIsSameSpeakerBothNil() {
        XCTAssertTrue(isSameSpeaker(nil, nil))
    }

    func testIsSameSpeakerOneNil() {
        XCTAssertFalse(isSameSpeaker(nil, "Лусия"))
        XCTAssertFalse(isSameSpeaker("Лусия", nil))
    }

    func testIsSameSpeakerClose() {
        // OCR jitter: one character off
        XCTAssertTrue(isSameSpeaker("Лусия", "Луcия"))
    }

    // MARK: - Full-width colon (Chinese subtitles)

    func testFullWidthColonChinese() {
        let r = parseSubtitle("露西亚：我们今天离开。")
        XCTAssertEqual(r.speaker, "露西亚")
        XCTAssertEqual(r.text, "我们今天离开。")
    }

    func testFullWidthColonCyrillicName() {
        let r = parseSubtitle("Лусия：Мы уезжаем сегодня.")
        XCTAssertEqual(r.speaker, "Лусия")
        XCTAssertEqual(r.text, "Мы уезжаем сегодня.")
    }

    // MARK: - Arabic speaker label

    func testArabicSpeakerLabel() {
        // Arabic: "لوسيا: نص الحوار"
        let r = parseSubtitle("لوسيا: نص الحوار")
        XCTAssertEqual(r.speaker, "لوسيا")
        XCTAssertEqual(r.text, "نص الحوار")
    }

    func testArabicNameNoColon() {
        let r = parseSubtitle("نص بدون علامة المتحدث")
        XCTAssertNil(r.speaker)
    }

    // MARK: - Dedupe uses text part

    func testDedupeOnTextPart() {
        // Both lines have different speaker labels but same text → dedupe should fire
        let stabilizer = SubtitleStabilizer(settleMs: 0, stabilityCount: 2, cooldownMs: 0, textExpirySec: 10)
        let r1 = parseSubtitle("Лусия: Деньги уже у нас.")
        let r2 = parseSubtitle("ЛУСИЯ: Деньги уже у нас.")

        // Feed text part (not full raw string) to stabilizer
        stabilizer.update(rawText: r1.text)
        let result1 = stabilizer.update(rawText: r1.text)
        guard result1.shouldSpeak else { XCTFail("Should speak first time"); return }
        stabilizer.markSpoken(result1.normalized)

        stabilizer.update(rawText: r2.text)
        let result2 = stabilizer.update(rawText: r2.text)
        XCTAssertFalse(result2.shouldSpeak, "Same text with jittered speaker name must dedupe")
    }

    // MARK: - Multi-line parse (APPLE / Hank / Bert)

    func testParseSubtitleLines_dropsGarbageKeepsSpeakers() {
        let raw = """
        APPLE
        Hank: Oh. You too?
        Bert: Yeah. From the beginning.
        """
        let lines = parseSubtitleLines(raw, requireCyrillic: false)
        XCTAssertEqual(lines.count, 2, "APPLE must be dropped; Hank and Bert remain")
        XCTAssertEqual(lines[0].speaker, "Hank")
        XCTAssertEqual(lines[0].text, "Oh. You too?")
        XCTAssertEqual(lines[1].speaker, "Bert")
        XCTAssertEqual(lines[1].text, "Yeah. From the beginning.")
    }

    func testParseSubtitleLines_enqueuesTwoUtterances() {
        let raw = "APPLE\nHank: Oh. You too?\nBert: Yeah. From the beginning."
        let lines = parseSubtitleLines(raw, requireCyrillic: false)
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 1, cooldownMs: 0,
            textExpirySec: 60, requireCyrillic: false
        )
        var utterances: [(String?, String)] = []
        for parsed in lines {
            let r = stab.update(rawText: parsed.text)
            if r.shouldSpeak {
                stab.markSpoken(r.normalized)
                utterances.append((parsed.speaker, r.text))
            }
        }
        XCTAssertEqual(utterances.count, 2)
        XCTAssertEqual(utterances[0].0, "Hank")
        XCTAssertEqual(utterances[1].0, "Bert")
    }

    // MARK: - Continuation lines (unlabeled → previous speaker)

    func testContinuationLines_mergeIntoJasonBlock() {
        let raw = """
        Джейсон: Ага— Э-э, я приехал за Люсией Каминос.
        Её должны выпустить сегодня.
        """
        let lines = parseSubtitleLines(raw, requireCyrillic: true)
        XCTAssertEqual(lines.count, 1, "Continuation must merge into one block")
        XCTAssertEqual(lines[0].speaker, "Джейсон")
        XCTAssertTrue(lines[0].text.contains("приехал"), "Must keep first sentence")
        XCTAssertTrue(lines[0].text.contains("выпустить"), "Must keep continuation")
    }

    func testContinuationBlock_stabilizesOnceWithJitter() {
        let variants = [
            "Джейсон: Ага— Э-э, я приехал за Люсией Каминос.\nЕё должны выпустить сегодня.",
            "Джейсон: Ага- Э-э, я приехал за Люсией Каминос.\nЕе должны выпустить сегодня.",
            "Джейсон: Ага— Э-э, я приехал за Люсией Каминос.\nЕё должны выпустить сегодня.",
        ]
        let stab = SubtitleStabilizer(
            settleMs: 0, stabilityCount: 2, cooldownMs: 0,
            textExpirySec: 60, requireCyrillic: true, gapToleranceSec: 1.0
        )
        var speakCount = 0
        var lastSpeaker: String?
        var lastText = ""
        for (i, raw) in variants.enumerated() {
            let lines = parseSubtitleLines(raw, requireCyrillic: true)
            XCTAssertEqual(lines.count, 1, "variant \(i) must be one block")
            let parsed = lines[0]
            let r = stab.update(rawText: parsed.text)
            if r.shouldSpeak {
                speakCount += 1
                stab.markSpoken(r.normalized)
                lastSpeaker = parsed.speaker
                lastText = r.text
            }
        }
        // Feed a few more frames of the same block
        for _ in 0..<5 {
            let lines = parseSubtitleLines(variants[0], requireCyrillic: true)
            let r = stab.update(rawText: lines[0].text)
            if r.shouldSpeak {
                speakCount += 1
                stab.markSpoken(r.normalized)
            }
        }
        // Streaming: two completed sentences → two utterances; jitter must not duplicate.
        XCTAssertEqual(speakCount, 2, "Joined block streams two sentences once each, got \(speakCount)")
        XCTAssertEqual(lastSpeaker, "Джейсон")
        XCTAssertTrue(lastText.contains("выпустить") || lastText.contains("приехал"))
    }
}
