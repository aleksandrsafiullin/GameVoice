import XCTest
@testable import GameVoiceCore

final class RecognitionSetupTests: XCTestCase {
    func testUpgradeRequiresConfirmationWithoutLosingPreferences() throws {
        let previous = Data(#"{"subtitleLanguage":"es","selectedProviderID":"google_cloud","subtitleRegion":{"x":0.1,"y":0.44,"width":0.8,"height":0.1}}"#.utf8)
        let settings = try JSONDecoder().decode(AppSettings.self, from: previous)
        XCTAssertEqual(settings.setupStep, .interfaceLanguage)
        XCTAssertEqual(settings.subtitleLanguage, .spanishSpain)
        XCTAssertEqual(settings.selectedProviderID, .googleCloud)
        XCTAssertEqual(settings.subtitleRegion.y, 0.44)
    }

    func testInterruptionResumesAtLastRequiredAction() throws {
        var settings = AppSettings()
        XCTAssertEqual(settings.setupStep, .interfaceLanguage)
        settings.subtitleLanguage = .english
        settings.subtitleRegion = .centered
        for step in RecognitionSetupStep.allCases {
            settings.setupStep = step
            let saved = try JSONEncoder().encode(settings)
            XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: saved), settings)
        }
        XCTAssertEqual(RecognitionSetupStep.allCases.filter { !$0.needsCamera }, [.interfaceLanguage, .subtitleLanguage])
    }

    func testVoiceSamplesAndDefaultFrame() {
        for language in SubtitleLanguage.allCases {
            XCTAssertFalse(language.sampleLine.isEmpty)
        }
        XCTAssertNotEqual(SubtitleLanguage.russian.sampleLine, SubtitleLanguage.english.sampleLine)
        let region = SubtitleRegion.centered
        XCTAssertEqual(region.x + region.width / 2, 0.5, accuracy: 0.001)
        XCTAssertEqual(region.y + region.height / 2, 0.5, accuracy: 0.001)
    }
}
