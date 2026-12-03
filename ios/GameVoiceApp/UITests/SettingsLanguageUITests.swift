import XCTest

/// Changing interface language must NOT dismiss the Settings sheet.
final class SettingsLanguageUITests: XCTestCase {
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

    func testChangingInterfaceLanguageKeepsSettingsPresented() throws {
        let settingsButton = app.buttons["settings-button"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        let screen = app.descendants(matching: .any)["settings-screen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "Settings did not present")

        let done = app.buttons["settings-done-button"]
        XCTAssertTrue(done.waitForExistence(timeout: 3), "Done button missing")
        let doneLabelBefore = done.label

        // Language section sits below tip-jar + provider — scroll the form, not the
        // section itself (a11y can duplicate ids → ambiguous swipe target).
        let languageSection = app.descendants(matching: .any)["language-settings-section"].firstMatch
        for _ in 0..<6 {
            if languageSection.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(languageSection.waitForExistence(timeout: 3), "language-settings-section missing")
        if languageSection.exists, !languageSection.isHittable {
            app.swipeUp()
        }

        let picker = app.descendants(matching: .any)["interface-language-picker"].firstMatch
        for _ in 0..<4 where !picker.exists {
            app.swipeUp()
        }
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "interface-language-picker missing")
        // Prefer tapping the menu control; fall back to the current endonym button.
        if picker.isHittable {
            picker.tap()
        } else if app.buttons["English"].firstMatch.exists {
            app.buttons["English"].firstMatch.tap()
        } else {
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        }

        // Prefer Russian endonym — distinct from English "Settings"/"Done".
        let russian = app.buttons["Русский"].firstMatch
        let french = app.buttons["Français"].firstMatch
        if russian.waitForExistence(timeout: 2) {
            russian.tap()
        } else if french.waitForExistence(timeout: 2) {
            french.tap()
        } else {
            XCTFail("Could not find Русский/Français menu action to change UI language")
            return
        }

        // Sheet must still be up.
        XCTAssertTrue(
            screen.waitForExistence(timeout: 3),
            "Settings dismissed after UI language change — root .id(locale) remount?"
        )
        XCTAssertTrue(done.waitForExistence(timeout: 2), "Done missing after language change")

        // Labels should refresh to the new language (Done text changes for ru/fr).
        let deadline = Date().addingTimeInterval(3)
        var changed = false
        while Date() < deadline {
            if done.label != doneLabelBefore {
                changed = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(
            changed || done.label != doneLabelBefore,
            "Settings labels did not refresh after language change (still '\(done.label)')"
        )
    }
}
