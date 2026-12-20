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

}
