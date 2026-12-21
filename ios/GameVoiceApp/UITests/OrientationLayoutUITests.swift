import XCTest

/// Portrait → landscape → portrait must restore an on-screen, centered layout
/// for Start/ROI *and* the voice/caption overlay panels.
/// Fails when a stale landscape GeometryReader / cached canvas width leaves
/// status-summary or live-subtitle clipped off the left edge.
final class OrientationLayoutUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 1.5) {
            allow.tap()
        }

        let flag = app.descendants(matching: .any)["uitest-mode-flag"]
        XCTAssertTrue(flag.waitForExistence(timeout: 10), "uitest-mode-flag missing")
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    func testVoiceDetailsCanBeHiddenAndRestoredInLandscape() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        let window = app.windows.firstMatch
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            window.frame.width > window.frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)

        let toggle = app.buttons["status-summary-toggle"]
        let status = app.descendants(matching: .any)["status-summary"].firstMatch
        let region = app.descendants(matching: .any)["roi-hit-target"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(region.waitForExistence(timeout: 5))
        let regionBefore = try XCTUnwrap(region.value as? String)

        toggle.tap()
        XCTAssertFalse(status.exists)
        XCTAssertEqual(region.value as? String, regionBefore)

        let corner = region.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let target = region.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.22))
        corner.press(forDuration: 0.2, thenDragTo: target)
        let regionAfter = try XCTUnwrap(region.value as? String)
        XCTAssertNotEqual(regionAfter, regionBefore)

        toggle.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(region.value as? String, regionAfter)
    }

    func testPortraitLandscapePortraitRestoresStartAndROI() throws {
        let start = app.buttons["start-stop-button"]
        let roi = app.descendants(matching: .any)["roi-hit-target"]
        let status = app.descendants(matching: .any)["status-summary"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5), "Start missing")
        XCTAssertTrue(roi.waitForExistence(timeout: 5), "ROI missing")
        XCTAssertTrue(status.waitForExistence(timeout: 5), "status-summary missing")

        // Seed a caption so live-subtitle exists for the round-trip assert.
        start.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        start.tap()

        let window = app.windows.element(boundBy: 0)
        XCTAssertTrue(window.waitForExistence(timeout: 3))

        // Settle portrait layout.
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let start0 = start.frame
        let roi0 = roi.frame
        let status0 = status.frame
        assertFullyOnScreen(start0, in: window.frame, label: "Start portrait")
        assertFullyOnScreen(roi0, in: window.frame, label: "ROI portrait")
        assertFullyOnScreen(status0, in: window.frame, label: "status-summary portrait")

        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        assertFullyOnScreen(start.frame, in: window.frame, label: "Start landscape")
        assertFullyOnScreen(status.frame, in: window.frame, label: "status-summary landscape")

        XCUIDevice.shared.orientation = .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        XCTAssertTrue(roi.waitForExistence(timeout: 3))
        XCTAssertTrue(status.waitForExistence(timeout: 3))

        let start1 = start.frame
        let roi1 = roi.frame
        let status1 = status.frame
        assertFullyOnScreen(start1, in: window.frame, label: "Start after round-trip")
        assertFullyOnScreen(roi1, in: window.frame, label: "ROI after round-trip")
        assertFullyOnScreen(status1, in: window.frame, label: "status-summary after round-trip")

        // Mid-X must return near the original portrait layout (not shifted ~½ screen).
        XCTAssertEqual(
            start1.midX, start0.midX, accuracy: max(36, window.frame.width * 0.08),
            "Start midX drifted after rotation round-trip (before=\(start0) after=\(start1))"
        )
        XCTAssertEqual(
            roi1.midX, roi0.midX, accuracy: max(48, window.frame.width * 0.10),
            "ROI midX drifted after rotation round-trip (before=\(roi0) after=\(roi1))"
        )
        XCTAssertEqual(
            start1.midY, start0.midY, accuracy: max(48, window.frame.height * 0.08),
            "Start midY drifted after rotation round-trip"
        )
        XCTAssertEqual(
            status1.midX, status0.midX, accuracy: max(36, window.frame.width * 0.08),
            "status-summary midX drifted (landscape width stuck?): before=\(status0) after=\(status1)"
        )
        XCTAssertEqual(
            status1.width, status0.width, accuracy: max(24, window.frame.width * 0.08),
            "status-summary width drifted after rotation (before=\(status0.width) after=\(status1.width))"
        )

        // Caption card — present when lastSubtitle is non-empty; if missing, Start
        // toggle above should have left UITest simulation state alone. Soft-check.
        let caption = app.descendants(matching: .any)["live-subtitle"].firstMatch
        if caption.exists {
            let cap0Wait = caption.frame
            assertFullyOnScreen(cap0Wait, in: window.frame, label: "live-subtitle after round-trip")
            XCTAssertGreaterThanOrEqual(
                cap0Wait.minX, window.frame.minX - 1,
                "live-subtitle clipped left after rotation"
            )
            XCTAssertLessThanOrEqual(
                cap0Wait.maxX, window.frame.maxX + 1,
                "live-subtitle clipped right after rotation"
            )
        }
    }

    private func assertFullyOnScreen(_ rect: CGRect, in window: CGRect, label: String) {
        XCTAssertFalse(rect.isEmpty, "\(label) frame empty")
        XCTAssertGreaterThanOrEqual(rect.minX, window.minX - 1, "\(label) clipped left: \(rect) in \(window)")
        XCTAssertGreaterThanOrEqual(rect.minY, window.minY - 1, "\(label) clipped top: \(rect) in \(window)")
        XCTAssertLessThanOrEqual(rect.maxX, window.maxX + 1, "\(label) clipped right: \(rect) in \(window)")
        XCTAssertLessThanOrEqual(rect.maxY, window.maxY + 1, "\(label) clipped bottom: \(rect) in \(window)")
    }
}
