import XCTest
import AVFoundation
import GameVoiceCore

// MARK: - Apple TTS provider tests (run in iOS Simulator)
// Hard-fail if voices are missing — no XCTSkip / soft-pass.

final class AppleTTSProviderTests: XCTestCase {

    private func makeProvider(language: String = "en") -> AppleTTSProvider {
        let p = AppleTTSProvider()
        p.selectedVoice = p.bestVoice(language: language)
        return p
    }

    func testSynthesizeEnglishProducesData() async throws {
        let p = makeProvider(language: "en")
        XCTAssertNotNil(p.selectedVoice, "en voice must be installed")
        let data = try await p.synthesize(text: "Hello world")
        XCTAssertFalse(data.isEmpty, "synthesize must return non-empty data")
        XCTAssertGreaterThan(data.count, 100, "data must be more than a header")
    }

    func testSynthesizeRussianProducesData() async throws {
        let p = makeProvider(language: "ru")
        XCTAssertNotNil(p.selectedVoice, "ru voice must be installed")
        let data = try await p.synthesize(text: "Привет мир")
        XCTAssertFalse(data.isEmpty, "Russian synthesis must return non-empty data")
    }

    func testSynthesizedDataIsPlayable() async throws {
        let p = makeProvider(language: "en")
        XCTAssertNotNil(p.selectedVoice, "en voice must be installed")
        let data = try await p.synthesize(text: "Test audio playback")
        XCTAssertFalse(data.isEmpty)
        let player = try AVAudioPlayer(data: data)
        XCTAssertGreaterThan(player.duration, 0.0,
                             "Playable audio must have non-zero duration, got \(player.duration)")
    }

    func testShortPhraseDoesNotReturnEOF() async throws {
        let p = makeProvider(language: "en")
        XCTAssertNotNil(p.selectedVoice, "en voice must be installed")
        let data = try await p.synthesize(text: "Hi")
        XCTAssertGreaterThan(data.count, 44,
                             "Data must be larger than a WAV/CAF header; likely eofErr if ≤44 bytes")
        let player = try AVAudioPlayer(data: data)
        player.prepareToPlay()
        XCTAssertGreaterThan(player.duration, 0, "Duration must be > 0 (eofErr produces 0)")
    }

    func testVoiceLanguageFollowsSubtitleLanguage() throws {
        let provider = AppleTTSProvider()
        provider.selectedVoice = provider.bestVoice(language: "en")
        let enVoice = try XCTUnwrap(provider.selectedVoice, "en voice must be installed")
        XCTAssertTrue(enVoice.language.hasPrefix("en"),
                      "English subtitle language → English voice, got: \(enVoice.language)")

        provider.selectedVoice = provider.bestVoice(language: "ru")
        let ruVoice = try XCTUnwrap(provider.selectedVoice, "ru voice must be installed")
        XCTAssertTrue(ruVoice.language.hasPrefix("ru"),
                      "Russian subtitle language → Russian voice, got: \(ruVoice.language)")
    }

    func testSequentialSynthesisCalls() async throws {
        let p = makeProvider(language: "en")
        XCTAssertNotNil(p.selectedVoice, "en voice must be installed")
        let d1 = try await p.synthesize(text: "First")
        let d2 = try await p.synthesize(text: "Second")
        XCTAssertFalse(d1.isEmpty)
        XCTAssertFalse(d2.isEmpty)
    }

    func testSelectByIdentifier_usedInUtterance() async throws {
        let voices = AppleTTSProvider.installedVoices(languagePrefix: "en")
        XCTAssertFalse(voices.isEmpty)
        let p = AppleTTSProvider()
        XCTAssertTrue(p.selectVoice(identifier: voices[0].identifier))
        XCTAssertEqual(p.selectedVoiceIdentifier, voices[0].identifier)
        let data = try await p.synthesize(text: "Identifier path")
        XCTAssertFalse(data.isEmpty)
    }
}
