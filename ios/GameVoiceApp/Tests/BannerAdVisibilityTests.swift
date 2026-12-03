import XCTest
import GameVoiceCore
@testable import GameVoiceApp

@MainActor
final class BannerAdVisibilityTests: XCTestCase {

    /// 5. Banner is shown when no tip entitlement exists (not gated on isRunning).
    func testBannerShownWhenNotAdFree() {
        XCTAssertTrue(BannerAdVisibility.shouldShow(isAdFree: false))
    }

    func testBannerHiddenWhenAdFree() {
        XCTAssertFalse(BannerAdVisibility.shouldShow(isAdFree: true))
    }

    func testBannerHiddenInScreenshotMode() {
        XCTAssertFalse(BannerAdVisibility.shouldShow(isAdFree: false, screenshotMode: true))
        XCTAssertFalse(BannerAdVisibility.shouldShow(isAdFree: true, screenshotMode: true))
    }

    func testAdProviderEnabledWhenNoEntitlement() throws {
        AdFreeEntitlement.shared._resetForTesting()
        XCTAssertFalse(AdFreeEntitlement.shared.readAny())
        XCTAssertTrue(
            BannerAdVisibility.shouldShow(isAdFree: false),
            "Banner policy must show ads when entitlement is clear"
        )

        let vm = AppViewModel()
        // adProvider is chosen synchronously from readAny() at init (before async restore).
        XCTAssertTrue(
            vm.adProvider.isEnabled,
            "adProvider must be enabled (AdMob) when no tip entitlement at init"
        )
    }
}
