import XCTest
import AVFoundation
import GameVoiceCore

// MARK: - Apple TTS provider tests (run in iOS Simulator)
// Tests that AVSpeechSynthesizer.write() produces non-empty, playable audio data
// via the fixed AVAudioFile-based encoding path.

final class AppleTTSProviderTests: XCTestCase {

    // MARK: - Helpers

    private func makeProvider(language: String = "en") -> AppleTTSProvider {
        let p = AppleTTSProvider()
        p.selectedVoice = p.bestVoice(language: language)
        return p
    }

    // MARK: - Synthesis produces data

    func testSynthesizeEnglishProducesData() async throws {
        let p = makeProvider(language: "en")
        guard p.selectedVoice != nil else {
            throw XCTSkip("No English voice installed on this simulator")
        }
        let data = try await p.synthesize(text: "Hello world")
        XCTAssertFalse(data.isEmpty, "synthesize must return non-empty data")
        XCTAssertGreaterThan(data.count, 100, "data must be more than a header")
    }

    func testSynthesizeRussianProducesData() async throws {
        let p = makeProvider(language: "ru")
        guard p.selectedVoice != nil else {
            throw XCTSkip("No Russian voice installed on this simulator")
        }
        let data = try await p.synthesize(text: "Привет мир")
        XCTAssertFalse(data.isEmpty, "Russian synthesis must return non-empty data")
    }

    // MARK: - Produced data is playable

    func testSynthesizedDataIsPlayable() async throws {
        let p = makeProvider(language: "en")
        guard p.selectedVoice != nil else {
            throw XCTSkip("No English voice installed on this simulator")
        }
        let data = try await p.synthesize(text: "Test audio playback")
        XCTAssertFalse(data.isEmpty)

        // AVAudioPlayer must be able to initialize with the data (CAF float32 PCM)
        do {
            let player = try AVAudioPlayer(data: data)
            XCTAssertGreaterThan(player.duration, 0.0,
                                 "Playable audio must have non-zero duration, got \(player.duration)")
        } catch {
            XCTFail("AVAudioPlayer failed to init from synthesized data: \(error)")
        }
    }

    // MARK: - Short phrase round-trip

    func testShortPhraseDoesNotReturnEOF() async throws {
        // This directly guards against the original bug: empty WAV from int16 misread
        // producing eofErr (-39) when AVAudioPlayer tries to read the file.
        let p = makeProvider(language: "en")
        guard p.selectedVoice != nil else {
            throw XCTSkip("No English voice installed on this simulator")
        }
        let data = try await p.synthesize(text: "Hi")
        XCTAssertGreaterThan(data.count, 44,
                             "Data must be larger than a WAV/CAF header; likely eofErr if ≤44 bytes")
        do {
            let player = try AVAudioPlayer(data: data)
            player.prepareToPlay()
            XCTAssertGreaterThan(player.duration, 0, "Duration must be > 0 (eofErr produces 0)")
        } catch {
            XCTFail("eofErr or other playback error: \(error)")
        }
    }

    // MARK: - Voice language follows subtitle language

    func testVoiceLanguageFollowsSubtitleLanguage() throws {
        // Apple TTS narrator voice must use the subtitle language, not hardcoded Russian.
        let provider = AppleTTSProvider()

        // Set English voice
        provider.selectedVoice = provider.bestVoice(language: "en")
        guard let enVoice = provider.selectedVoice else {
            throw XCTSkip("No English voice installed on this simulator")
        }
        XCTAssertTrue(enVoice.language.hasPrefix("en"),
                      "English subtitle language → English voice, got: \(enVoice.language)")

        // Set Russian voice
        provider.selectedVoice = provider.bestVoice(language: "ru")
        if let voice = provider.selectedVoice {
            XCTAssertTrue(voice.language.hasPrefix("ru"),
                          "Russian subtitle language → Russian voice, got: \(voice.language)")
        }
        // (ru might be nil if not installed — that's OK)
    }

    // MARK: - Sequential calls don't interfere

    func testSequentialSynthesisCalls() async throws {
        let p = makeProvider(language: "en")
        guard p.selectedVoice != nil else {
            throw XCTSkip("No English voice installed on this simulator")
        }
        let d1 = try await p.synthesize(text: "First")
        let d2 = try await p.synthesize(text: "Second")
        XCTAssertFalse(d1.isEmpty)
        XCTAssertFalse(d2.isEmpty)
        // Different text may produce different-sized audio
        // (not asserting equality since TTS is non-deterministic)
    }
}
