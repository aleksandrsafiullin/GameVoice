import XCTest

/// Proves the main screen below the nav bar accepts touches.
/// Launch: `-UITestMode YES` (demo camera, mock lenses, mid-screen ROI, idle).
/// Must FAIL when a full-screen hosting/passthrough layer swallows hits (82df893)
/// and PASS when Start / lens / ROI receive gestures.
final class MainHitTestingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES"]
        app.launch()

        let hud = app.descendants(matching: .any)["main-hud"]
        XCTAssertTrue(hud.waitForExistence(timeout: 8), "Main HUD missing")
    }

    func testStartButtonTogglesRunningState() throws {
        let button = app.buttons["start-stop-button"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Start button missing")
        XCTAssertEqual(button.value as? String, "stopped")

        button.tap()

        XCTAssertTrue(
            button.waitForAccessibilityValue("running", timeout: 3),
            "Start tap did not flip accessibilityValue to running — hits likely swallowed"
        )
        XCTAssertTrue(button.label.lowercased().contains("stop")
                      || (button.value as? String) == "running")

        button.tap()
        XCTAssertTrue(
            button.waitForAccessibilityValue("stopped", timeout: 3),
            "Stop tap did not return to stopped"
        )
    }

    func testLensButtonsChangeSelection() throws {
        let ultra = app.buttons["lens-ultraWide"]
        let wide = app.buttons["lens-wide"]
        let tele = app.buttons["lens-telephoto"]
        XCTAssertTrue(wide.waitForExistence(timeout: 5), "1× lens missing — mock lenses not injected?")
        XCTAssertTrue(ultra.exists)
        XCTAssertTrue(tele.exists)

        // Default UITestMode lens is wide.
        XCTAssertEqual(wide.value as? String, "selected")

        ultra.tap()
        XCTAssertTrue(
            ultra.waitForAccessibilityValue("selected", timeout: 3),
            "0.5× lens tap did not select — hits swallowed"
        )
        XCTAssertEqual(wide.value as? String, "unselected")

        tele.tap()
        XCTAssertTrue(
            tele.waitForAccessibilityValue("selected", timeout: 3),
            "3× lens tap did not select — hits swallowed"
        )
        XCTAssertEqual(ultra.value as? String, "unselected")

        wide.tap()
        XCTAssertTrue(
            wide.waitForAccessibilityValue("selected", timeout: 3),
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
        start.press(forDuration: 0.15, thenDragTo: end)

        // Wait for gesture-end commit to refresh accessibilityValue.
        var after = before
        let deadline = Date().addingTimeInterval(3)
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
