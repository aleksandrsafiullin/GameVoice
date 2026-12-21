import XCTest

/// ScreenshotMode must expose the ROI overlay a11y tree used by capture-screenshots.sh.
/// Runs in regular CI (GameVoiceUITests) because the full capture script needs a local Mac.
final class ScreenshotROIAccessibilityUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "-ScreenshotMode", "YES",
            "-AppUILanguage", "en",
        ]
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 1.5) {
            allow.tap()
        }
    }

    func testScreenshotModeExposesROIOverlayAndHitTarget() throws {
        let hud = app.descendants(matching: .any)["status-summary"]
        XCTAssertTrue(hud.waitForExistence(timeout: 10), "ScreenshotMode HUD missing")

        // Same identifier ScreenshotCaptureTests queries — must not be collapsed.
        let overlay = app.descendants(matching: .any)["subtitle-region-overlay"]
        XCTAssertTrue(
            overlay.waitForExistence(timeout: 5),
            "subtitle-region-overlay missing in ScreenshotMode"
        )

        // Hit-testing id must remain independently queryable.
        let hit = app.descendants(matching: .any)["roi-hit-target"]
        XCTAssertTrue(
            hit.waitForExistence(timeout: 5),
            "roi-hit-target missing alongside subtitle-region-overlay"
        )

        // Demo scene still image (no camera on simulator).
        let scene = app.descendants(matching: .any)["screenshot-scene"]
        XCTAssertTrue(
            scene.waitForExistence(timeout: 5),
            "ScreenshotScene demo image missing — overlay has no camera backdrop"
        )
    }
}
