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

        let screen = app.descendants(matching: .any)["settings-screen"].firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "Settings did not present")

        let done = app.buttons["settings-done-button"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 3), "Done button missing")
        let doneLabelBefore = done.label

        // Tip jar + provider sit above Language — scroll the form until a control appears.
        let picker = app.descendants(matching: .any)["interface-language-picker"].firstMatch
        let englishMenu = app.buttons["English"].firstMatch
        for _ in 0..<10 {
            if picker.exists || englishMenu.exists { break }
            app.tables.firstMatch.swipeUp()
            if !app.tables.firstMatch.exists {
                app.swipeUp()
            }
        }

        // Menu-style Picker may omit the a11y id; the selected endonym is always a Button.
        if picker.waitForExistence(timeout: 2), picker.isHittable {
            picker.tap()
        } else if englishMenu.waitForExistence(timeout: 3) {
            englishMenu.tap()
        } else {
            XCTFail("Neither interface-language-picker nor English menu button found after scrolling")
            return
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

        // Labels should refresh to the new language (Done → Готово / Terminé).
        let deadline = Date().addingTimeInterval(4)
        var changed = false
        while Date() < deadline {
            let label = done.label
            if label != doneLabelBefore || label == "Готово" || label == "Terminé" {
                changed = label != doneLabelBefore
                if changed { break }
            }
            // Also accept localized accessibility label if title lags.
            if app.buttons["Готово"].firstMatch.exists || app.buttons["Terminé"].firstMatch.exists {
                changed = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(
            changed,
            "Settings labels did not refresh after language change (still '\(done.label)')"
        )
    }
}
