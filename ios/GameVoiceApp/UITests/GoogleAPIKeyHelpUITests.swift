import XCTest

/// Google provider settings must expose the API-key help screen.
final class GoogleAPIKeyHelpUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 1.5) {
            allow.tap()
        }

        let flag = app.descendants(matching: .any)["uitest-mode-flag"]
        XCTAssertTrue(flag.waitForExistence(timeout: 10), "uitest-mode-flag missing")
    }

    func testGoogleAPIKeyHelpScreenIsReachable() throws {
        let settingsButton = app.buttons["settings-button"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        let screen = app.descendants(matching: .any)["settings-screen"].firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "Settings did not present")

        let googleProvider = app.descendants(matching: .any)["tts-provider-google_cloud"].firstMatch
        for _ in 0..<8 {
            if googleProvider.exists { break }
            if app.tables.firstMatch.exists {
                app.tables.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(googleProvider.waitForExistence(timeout: 5), "Google provider row missing")
        googleProvider.tap()

        // Cost hint under Google option.
        let googleCost = app.descendants(matching: .any)["provider-cost-google_cloud"].firstMatch
        XCTAssertTrue(googleCost.waitForExistence(timeout: 3), "Google cost hint missing")

        let helpLink = app.descendants(matching: .any)["google-api-key-help-link"].firstMatch
        for _ in 0..<6 {
            if helpLink.exists { break }
            if app.tables.firstMatch.exists {
                app.tables.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(helpLink.waitForExistence(timeout: 5), "google-api-key-help-link missing")
        helpLink.tap()

        let helpScreen = app.descendants(matching: .any)["google-api-key-help-screen"].firstMatch
        XCTAssertTrue(helpScreen.waitForExistence(timeout: 5), "Help screen did not open")

        let consoleLink = app.descendants(matching: .any)["google-console-link"].firstMatch
        let pricingLink = app.descendants(matching: .any)["google-pricing-link"].firstMatch
        XCTAssertTrue(consoleLink.waitForExistence(timeout: 3), "Console link missing")
        XCTAssertTrue(pricingLink.waitForExistence(timeout: 3), "Pricing link missing")
    }
}
