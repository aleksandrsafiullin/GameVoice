import XCTest
import AVFoundation
import GameVoiceCore
@testable import GameVoiceApp

// MARK: - Concrete Apple voice identifier selection

final class AppleVoiceIdentifierTests: XCTestCase {

    private func englishVoices() -> [AVSpeechSynthesisVoice] {
        AppleTTSProvider.installedVoices(languagePrefix: "en")
    }

    func testSetupPrefersAnOrdinaryReadingVoiceWithoutRemovingOtherChoices() async throws {
        let catalog = try await AppleVoiceCatalog().voices(languageCode: "en-US")
        let ordered = SetupVoiceOrder.ranked(catalog, language: "en-US")
        XCTAssertEqual(Set(ordered), Set(catalog))
        let first = try XCTUnwrap(ordered.first)
        let installed = try XCTUnwrap(AVSpeechSynthesisVoice(identifier: first.identifier))
        XCTAssertFalse(installed.voiceTraits.contains(.isNoveltyVoice))
        XCTAssertTrue(installed.language.hasPrefix("en"))
    }

    func testSelectVoice_honorsConcreteIdentifier() throws {
        let voices = englishVoices()
        XCTAssertFalse(voices.isEmpty, "en voices must be installed on CI simulator")
        let target = voices[0]
        let provider = AppleTTSProvider()
        XCTAssertTrue(provider.selectVoice(identifier: target.identifier))
        XCTAssertEqual(provider.selectedVoiceIdentifier, target.identifier)
        XCTAssertEqual(provider.selectedVoice?.identifier, target.identifier)
    }

    func testSelectVoice_missingIdentifier_returnsFalse() {
        let provider = AppleTTSProvider()
        let before = provider.selectedVoiceIdentifier
        XCTAssertFalse(provider.selectVoice(identifier: "com.gamevoice.nonexistent.voice.id"))
        // selectedVoice unchanged on failure
        XCTAssertEqual(provider.selectedVoiceIdentifier, before)
    }

    func testRoundRobin_threeNames_whenEnoughVoices() throws {
        let installed = englishVoices().map { AppleTTSProvider.voiceInfo(from: $0) }
        XCTAssertGreaterThanOrEqual(installed.count, 3,
                                    "Need ≥3 en voices for round-robin distinctness test")
        let names = ["bert", "hank", "mandy"]
        let assigned = AppleVoiceAssigner.assign(names: names, voices: installed)
        XCTAssertEqual(Set(assigned.values).count, 3,
                       "3 characters must get 3 distinct voice identifiers")
    }

    func testConfiguredProvider_fallsBackWhenIdentifierMissing() {
        // Simulate rebuild path: concrete ID not installed → language fallback
        let provider = AppleTTSProvider()
        let lang = "en"
        let ok = provider.selectVoice(identifier: "com.gamevoice.missing.voice")
        XCTAssertFalse(ok)
        provider.selectedVoice = provider.bestVoice(language: lang)
        XCTAssertNotNil(provider.selectedVoice)
        XCTAssertTrue(provider.selectedVoice!.language.hasPrefix(lang))
    }
}
