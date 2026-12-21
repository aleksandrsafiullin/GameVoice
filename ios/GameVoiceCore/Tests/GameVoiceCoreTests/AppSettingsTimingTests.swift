import XCTest
@testable import GameVoiceCore

final class AppSettingsTimingTests: XCTestCase {
    func testFreshAndLegacyDefaultsMatch() throws {
        let decoder = JSONDecoder()
        let legacy = Data(#"{"ocrFPS":4,"cooldownMs":200,"textExpirySec":4,"demoModeEnabled":true}"#.utf8)
        let emptySettings = try decoder.decode(AppSettings.self, from: Data("{}".utf8))
        let migratedSettings = try decoder.decode(AppSettings.self, from: legacy)
        let freshSettings = AppSettings()

        XCTAssertEqual(freshSettings.ocrFPS, 5)
        XCTAssertEqual(freshSettings.cooldownMs, 400)
        XCTAssertEqual(freshSettings.textExpirySec, 10)
        XCTAssertEqual(migratedSettings, freshSettings)
        XCTAssertEqual(emptySettings, freshSettings)
    }

    func testMigrationPreservesCustomValuesAndAllowsChoosingOldDefaultsAgain() throws {
        let decoder = JSONDecoder()
        let legacy = Data(#"{"ocrFPS":8,"cooldownMs":650,"textExpirySec":5}"#.utf8)
        var settings = try decoder.decode(AppSettings.self, from: legacy)
        XCTAssertEqual(settings.ocrFPS, 8)
        XCTAssertEqual(settings.cooldownMs, 650)
        XCTAssertEqual(settings.textExpirySec, 5)

        settings.ocrFPS = 4
        settings.cooldownMs = 200
        settings.textExpirySec = 4
        XCTAssertEqual(try decoder.decode(AppSettings.self, from: JSONEncoder().encode(settings)), settings)
    }
}
