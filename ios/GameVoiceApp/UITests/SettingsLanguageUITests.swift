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

        let picker = app.descendants(matching: .any)["interface-language-picker"].firstMatch
        for _ in 0..<12 {
            if picker.exists { break }
            if app.tables.firstMatch.exists {
                app.tables.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "interface-language-picker missing")
        if picker.isHittable {
            picker.tap()
        } else {
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        }

        let list = app.descendants(matching: .any)["interface-language-list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5), "interface-language-list missing")

        // Prefer ui-lang-* rows (no Subtitle Language collision on this pushed list).
        let ruOption = app.descendants(matching: .any)["ui-lang-ru"].firstMatch
        let frOption = app.descendants(matching: .any)["ui-lang-fr"].firstMatch
        if ruOption.waitForExistence(timeout: 3) {
            ruOption.tap()
        } else if frOption.waitForExistence(timeout: 3) {
            frOption.tap()
        } else {
            XCTFail("ui-lang-ru / ui-lang-fr missing on interface-language-list")
            return
        }

        XCTAssertTrue(
            screen.waitForExistence(timeout: 5),
            "Settings dismissed after UI language change — root .id(locale) remount?"
        )
        XCTAssertTrue(done.waitForExistence(timeout: 3), "Done missing after language change")

        let deadline = Date().addingTimeInterval(5)
        var changed = false
        while Date() < deadline {
            let label = app.buttons["settings-done-button"].firstMatch.label
            if label != doneLabelBefore {
                changed = true
                break
            }
            if app.buttons["Готово"].firstMatch.exists || app.buttons["Terminé"].firstMatch.exists {
                changed = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        XCTAssertTrue(
            changed,
            "Settings labels did not refresh after language change (still '\(done.label)')"
        )
    }
}
