import XCTest

/// Proves the main screen below the nav bar accepts touches.
/// Launch: UITEST_MODE=YES / `-UITestMode YES` (demo camera, mock lenses, mid-screen ROI, idle).
/// Must FAIL when a full-screen hosting/passthrough layer swallows hits (82df893)
/// and PASS when Start / lens / ROI receive gestures.
final class MainHitTestingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
        app.launch()

        // Dismiss residual system alerts (camera / mic) if any leak through.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 1.5) {
            allow.tap()
        }

        let hud = app.descendants(matching: .any)["main-hud"]
        XCTAssertTrue(hud.waitForExistence(timeout: 10), "Main HUD missing")
        XCTAssertEqual(
            hud.value as? String, "uitest",
            "main-hud accessibilityValue=\(hud.value ?? "nil") — UITestMode not active in app process"
        )

        // Prove harness engaged — lens strip only appears with mock multi-lens list.
        let lenses = app.descendants(matching: .any)["lens-picker"]
        XCTAssertTrue(
            lenses.waitForExistence(timeout: 5),
            "lens-picker missing — UITestMode did not inject mock lenses"
        )
    }

    func testStartButtonTogglesRunningState() throws {
        let button = app.descendants(matching: .any)["start-stop-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Start button missing")
        XCTAssertEqual(button.value as? String, "stopped")

        button.tap()

        XCTAssertTrue(
            button.waitForAccessibilityValue("running", timeout: 4),
            "Start tap did not flip accessibilityValue to running — hits likely swallowed"
        )

        button.tap()
        XCTAssertTrue(
            button.waitForAccessibilityValue("stopped", timeout: 4),
            "Stop tap did not return to stopped"
        )
    }

    func testLensButtonsChangeSelection() throws {
        let ultra = app.descendants(matching: .any)["lens-ultraWide"]
        let wide = app.descendants(matching: .any)["lens-wide"]
        let tele = app.descendants(matching: .any)["lens-telephoto"]
        XCTAssertTrue(wide.waitForExistence(timeout: 5), "1× lens missing")
        XCTAssertTrue(ultra.exists)
        XCTAssertTrue(tele.exists)

        XCTAssertEqual(wide.value as? String, "selected")

        ultra.tap()
        XCTAssertTrue(
            ultra.waitForAccessibilityValue("selected", timeout: 4),
            "0.5× lens tap did not select — hits swallowed"
        )
        XCTAssertEqual(wide.value as? String, "unselected")

        tele.tap()
        XCTAssertTrue(
            tele.waitForAccessibilityValue("selected", timeout: 4),
            "3× lens tap did not select — hits swallowed"
        )
        XCTAssertEqual(ultra.value as? String, "unselected")

        wide.tap()
        XCTAssertTrue(
            wide.waitForAccessibilityValue("selected", timeout: 4),
            "1× lens tap did not select"
        )
    }

    func testROICornerDragChangesFrame() throws {
        let roi = app.descendants(matching: .any)["roi-hit-target"]
        XCTAssertTrue(roi.waitForExistence(timeout: 5), "ROI hit target missing")

        let before = roi.value as? String ?? ""
        XCTAssertFalse(before.isEmpty, "ROI accessibilityValue empty")

        // UITestMode ROI: (0.25, 0.32, 0.50, 0.22) — drag top-left corner inward.
        let window = app.windows.element(boundBy: 0)
        XCTAssertTrue(window.waitForExistence(timeout: 3))
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.32))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.40))
        start.press(forDuration: 0.2, thenDragTo: end)

        var after = before
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            after = roi.value as? String ?? before
            if after != before { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertNotEqual(
            after, before,
            "ROI frame accessibilityValue unchanged after corner drag — ROI hits swallowed (before=\(before))"
        )
    }
}

private extension XCUIElement {
    func waitForAccessibilityValue(_ expected: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if (self.value as? String) == expected { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return (self.value as? String) == expected
    }
}
