import XCTest

/// UI tests that produce App Store screenshots for each language.
/// Driven by `ios/scripts/capture-screenshots.sh` with env:
///   SCREENSHOT_UI_LANG / SCREENSHOT_APPLE_LANG / SCREENSHOT_APPLE_LOCALE
final class ScreenshotCaptureTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "-ScreenshotMode", "YES",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryLarge",
        ]
        if let uiLang = ProcessInfo.processInfo.environment["SCREENSHOT_UI_LANG"], !uiLang.isEmpty {
            app.launchArguments += ["-AppUILanguage", uiLang]
        }
        if let appleLang = ProcessInfo.processInfo.environment["SCREENSHOT_APPLE_LANG"], !appleLang.isEmpty {
            app.launchArguments += ["-AppleLanguages", "(\(appleLang))"]
        }
        if let appleLocale = ProcessInfo.processInfo.environment["SCREENSHOT_APPLE_LOCALE"], !appleLocale.isEmpty {
            app.launchArguments += ["-AppleLocale", appleLocale]
        }
        app.launch()
        let hud = app.descendants(matching: .any)["status-summary"]
        XCTAssertTrue(hud.waitForExistence(timeout: 8), "Main HUD did not appear")
        _ = app.descendants(matching: .any)["live-subtitle"].waitForExistence(timeout: 4)
    }

    func testCaptureAllScreens() throws {
        // 1) Main camera view with subtitle being read
        try attachScreenshot(named: "1-main-live")

        // 2) Subtitle area selection (ROI overlay on main)
        let roi = app.descendants(matching: .any)["subtitle-region-overlay"]
        XCTAssertTrue(roi.waitForExistence(timeout: 3), "Subtitle ROI overlay missing")
        try attachScreenshot(named: "2-subtitle-region")

        let settingsButton = app.buttons["settings-button"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        // 3) Character voices list (Apple-seeded Mira / Kai)
        let voices = app.descendants(matching: .any)["character-voices-link"]
        XCTAssertTrue(voices.waitForExistence(timeout: 5), "Character Voices link missing")
        voices.tap()
        sleep(1)
        try attachScreenshot(named: "3-character-voices")
        // Pop back to Settings
        if app.navigationBars.buttons.element(boundBy: 0).exists {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }

        // 4) Voice provider settings with the Google key management button
        let googleProvider = app.descendants(matching: .any)["tts-provider-google_cloud"]
        if googleProvider.waitForExistence(timeout: 4) {
            googleProvider.tap()
            let manageKey = app.buttons["google-manage-api-key"].firstMatch
            XCTAssertTrue(manageKey.waitForExistence(timeout: 5), "Google API key management button missing")
        }
        try attachScreenshot(named: "4-provider-settings")

        // 5) Subtitle / interface language settings
        // Marker lives on the section header only (one element). firstMatch
        // guards against stale multi-match if a build still has Section-level id.
        let languageSection = app.descendants(matching: .any)["language-settings-section"].firstMatch
        if languageSection.waitForExistence(timeout: 3) {
            languageSection.swipeUp()
        } else {
            // Fallback: scroll the settings form itself.
            if app.tables.firstMatch.exists {
                app.tables.firstMatch.swipeUp()
            } else if app.collectionViews.firstMatch.exists {
                app.collectionViews.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        try attachScreenshot(named: "5-language-settings")
    }

    private func attachScreenshot(named name: String) throws {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
