import XCTest
import GameVoiceCore
@testable import GameVoiceApp

final class VoicePickerPolicyTests: XCTestCase {

    /// 1. Character picker must respect the global Settings provider — no in-picker switch.
    func testPickerProviderLockedToGlobalSettings() {
        XCTAssertEqual(
            VoicePickerPolicy.pickerProvider(settingsProvider: .googleCloud),
            .googleCloud
        )
        XCTAssertEqual(
            VoicePickerPolicy.pickerProvider(settingsProvider: .azureNeural),
            .azureNeural
        )
        XCTAssertEqual(
            VoicePickerPolicy.pickerProvider(settingsProvider: .apple),
            .apple
        )
        // Character assignment provider must not override Settings.
        let characterHadApple = "apple"
        let settings = TTSProviderID.googleCloud
        XCTAssertEqual(
            VoicePickerPolicy.pickerProvider(settingsProvider: settings).rawValue,
            settings.rawValue
        )
        XCTAssertNotEqual(
            VoicePickerPolicy.pickerProvider(settingsProvider: settings).rawValue,
            characterHadApple
        )
    }

    /// 2. Gender filter uses short All / Male / Female labels (no "Voice gender:" prefix).
    func testGenderFilterTitlesAreShort() {
        XCTAssertEqual(VoicePickerPolicy.genderFilterTitles, ["All", "Male", "Female"])
        for title in VoicePickerPolicy.genderFilterTitles {
            XCTAssertFalse(title.contains(":"), "Filter title must not include a prefix label: \(title)")
            XCTAssertLessThanOrEqual(title.count, 8, "Filter title too long to fit a segment: \(title)")
        }
    }
}
