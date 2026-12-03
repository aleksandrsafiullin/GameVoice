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

        // Provider section is near the top (after tip jar). Prefer Form scroll views.
        let googleProvider = app.descendants(matching: .any)["tts-provider-google_cloud"].firstMatch
        let googleByLabel = app.buttons["Google Cloud TTS"].firstMatch
        scrollSettingsUntil {
            googleProvider.exists || googleByLabel.exists
        }
        if googleProvider.waitForExistence(timeout: 5) {
            googleProvider.tap()
        } else if googleByLabel.waitForExistence(timeout: 2) {
            googleByLabel.tap()
        } else {
            XCTFail("Google provider row missing")
            return
        }

        // Cost hint under Google option (caption sibling of the provider button).
        let googleCost = app.descendants(matching: .any)["provider-cost-google_cloud"].firstMatch
        scrollSettingsUntil { googleCost.exists }
        XCTAssertTrue(
            googleCost.waitForExistence(timeout: 5),
            "Google cost hint missing (provider-cost-google_cloud)"
        )

        let helpLink = app.descendants(matching: .any)["google-api-key-help-link"].firstMatch
        scrollSettingsUntil { helpLink.exists }
        XCTAssertTrue(helpLink.waitForExistence(timeout: 5), "google-api-key-help-link missing")
        helpLink.tap()

        let helpScreen = app.descendants(matching: .any)["google-api-key-help-screen"].firstMatch
        XCTAssertTrue(helpScreen.waitForExistence(timeout: 5), "Help screen did not open")

        let consoleLink = app.descendants(matching: .any)["google-console-link"].firstMatch
        let pricingLink = app.descendants(matching: .any)["google-pricing-link"].firstMatch
        XCTAssertTrue(consoleLink.waitForExistence(timeout: 3), "Console link missing")
        XCTAssertTrue(pricingLink.waitForExistence(timeout: 3), "Pricing link missing")
    }

    private func scrollSettingsUntil(_ predicate: () -> Bool) {
        for _ in 0..<10 {
            if predicate() { return }
            if app.tables.firstMatch.exists {
                app.tables.firstMatch.swipeUp()
            } else if app.collectionViews.firstMatch.exists {
                app.collectionViews.firstMatch.swipeUp()
            } else if app.scrollViews.firstMatch.exists {
                app.scrollViews.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }
    }
}
