import XCTest
@testable import GameVoiceApp
import GameVoiceCore

#if DEBUG
final class ScreenshotModeTests: XCTestCase {
    func testVoicePresetUsesOriginalCharacters() {
        let mapping = ScreenshotMode.voicePreset(providerID: .apple)
        let names = Set(mapping.allMappedNames.map(\.normalizedName))
        XCTAssertTrue(names.contains("mira"))
        XCTAssertTrue(names.contains("kai"))
        // Must not seed real-game IP names for App Store captures.
        XCTAssertFalse(names.contains("lucia"))
        XCTAssertFalse(names.contains("jason"))
        XCTAssertEqual(mapping.activeProviderID, "apple")
    }

    func testApplyLaunchOverridesForcesAppleAndDisablesDebugOverlay() {
        var settings = AppSettings()
        settings.showDebugOverlay = true
        settings.selectedProviderID = .googleCloud
        ScreenshotMode.applyLaunchOverrides(to: &settings)
        XCTAssertFalse(settings.showDebugOverlay)
        XCTAssertEqual(settings.selectedProviderID, .apple)
    }

    func testBannerPolicyHiddenInScreenshotMode() {
        XCTAssertFalse(BannerAdVisibility.shouldShow(isAdFree: false, screenshotMode: true))
    }
}
#endif
