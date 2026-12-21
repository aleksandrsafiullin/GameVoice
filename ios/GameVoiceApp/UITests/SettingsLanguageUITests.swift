import XCTest

/// Changing interface language must NOT dismiss the Settings sheet.
final class SettingsLanguageUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
    }

    private func launchApp() {
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let denyCamera = springboard.alerts.buttons["Don’t Allow"].firstMatch
        if denyCamera.waitForExistence(timeout: 1.5) {
            denyCamera.tap()
        }

        let flag = app.descendants(matching: .any)["uitest-mode-flag"]
        XCTAssertTrue(flag.waitForExistence(timeout: 10), "uitest-mode-flag missing")
    }

    func testChangingInterfaceLanguageKeepsSettingsPresented() throws {
        launchApp()
        let settingsButton = app.buttons["settings-button"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        let screen = app.descendants(matching: .any)["settings-screen"].firstMatch
        XCTAssertTrue(screen.waitForExistence(timeout: 5), "Settings did not present")

        let done = app.buttons["settings-done-button"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 3), "Done button missing")
        let doneLabelBefore = done.label

        let picker = app.descendants(matching: .any)["interface-language-picker"].firstMatch
        // Menu picker may surface the selected endonym as a Button ("System"/"English").
        let systemMenu = app.buttons["System"].firstMatch
        let englishMenu = app.buttons["English"].firstMatch
        for _ in 0..<12 {
            if picker.exists || systemMenu.exists || englishMenu.exists { break }
            if app.tables.firstMatch.exists {
                app.tables.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
        }

        if picker.waitForExistence(timeout: 2) {
            if picker.isHittable {
                picker.tap()
            } else {
                picker.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
            }
        } else if systemMenu.waitForExistence(timeout: 2) {
            systemMenu.tap()
        } else if englishMenu.waitForExistence(timeout: 2) {
            englishMenu.tap()
        } else {
            XCTFail("interface-language-picker / System / English not found after scrolling")
            return
        }

        // Prefer options unique to the UI picker / stable a11y ids.
        // "中文" ≠ subtitle "中文（简体）". Avoid bare "Русский" (subtitle default).
        let byId = app.descendants(matching: .any)["ui-lang-zh-Hans"].firstMatch
        let chinese = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR identifier == %@", "中文", "ui-lang-zh-Hans"))
            .firstMatch
        let frenchId = app.descendants(matching: .any)["ui-lang-fr"].firstMatch
        let menuFrench = app.menuItems["Français"].firstMatch

        if byId.waitForExistence(timeout: 2) {
            byId.tap()
        } else if chinese.waitForExistence(timeout: 2) {
            chinese.tap()
        } else if frenchId.waitForExistence(timeout: 2) {
            frenchId.tap()
        } else if menuFrench.waitForExistence(timeout: 2) {
            menuFrench.tap()
        } else {
            XCTFail("No UI language menu option found (ui-lang-zh-Hans / 中文 / ui-lang-fr / menu Français)")
            return
        }

        XCTAssertTrue(
            screen.waitForExistence(timeout: 3),
            "Settings dismissed after UI language change — root .id(locale) remount?"
        )
        XCTAssertTrue(done.waitForExistence(timeout: 2), "Done missing after language change")

        let deadline = Date().addingTimeInterval(5)
        var changed = false
        while Date() < deadline {
            let label = app.buttons["settings-done-button"].firstMatch.label
            if label != doneLabelBefore {
                changed = true
                break
            }
            if app.buttons["完成"].firstMatch.exists
                || app.buttons["Готово"].firstMatch.exists
                || app.buttons["Terminé"].firstMatch.exists
                || app.navigationBars["设置"].firstMatch.exists
                || app.navigationBars["Настройки"].firstMatch.exists
                || app.navigationBars["Paramètres"].firstMatch.exists {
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

    func testArabicToEnglishMirrorsSettingsWithoutDismissing() {
        app.launchArguments += ["-AppUILanguage", "ar"]
        launchApp()

        let settings = app.buttons["settings-button"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()

        let done = app.buttons["settings-done-button"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertLessThan(done.frame.midX, app.frame.midX, "Arabic Done should be on the left")

        let picker = app.descendants(matching: .any)["interface-language-picker"].firstMatch
        for _ in 0..<8 where !picker.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(picker.isHittable)
        XCTAssertLessThan(picker.frame.midX, app.frame.midX, "Arabic picker should be on the left")
        picker.tap()

        let english = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", "ui-lang-en", "English"))
            .firstMatch
        XCTAssertTrue(english.waitForExistence(timeout: 5))
        english.tap()

        let mirrored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            done.exists && done.label == "Done" && done.frame.midX > self.app.frame.midX
        }, object: nil)
        wait(for: [mirrored], timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any)["settings-screen"].firstMatch.exists)

        // The rebuilt form may scroll to the start. Revisit the same row to check
        // that the form itself flipped as well as the navigation bar.
        for _ in 0..<8 where !picker.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(picker.isHittable)
        XCTAssertGreaterThan(picker.frame.midX, app.frame.midX, "English picker should be on the right")
    }
}
