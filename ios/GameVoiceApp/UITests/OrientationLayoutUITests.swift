import XCTest

/// Portrait → landscape → portrait must restore an on-screen, centered layout.
/// Fails when a stale landscape GeometryReader / preview frame shifts portrait
/// UI ~half a screen to the right (left half black).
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

    func testPortraitLandscapePortraitRestoresStartAndROI() throws {
        let start = app.buttons["start-stop-button"]
        let roi = app.descendants(matching: .any)["roi-hit-target"]
        XCTAssertTrue(start.waitForExistence(timeout: 5), "Start missing")
        XCTAssertTrue(roi.waitForExistence(timeout: 5), "ROI missing")

        let window = app.windows.element(boundBy: 0)
        XCTAssertTrue(window.waitForExistence(timeout: 3))

        // Settle portrait layout.
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let start0 = start.frame
        let roi0 = roi.frame
        assertFullyOnScreen(start0, in: window.frame, label: "Start portrait")
        assertFullyOnScreen(roi0, in: window.frame, label: "ROI portrait")

        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        assertFullyOnScreen(start.frame, in: window.frame, label: "Start landscape")

        XCUIDevice.shared.orientation = .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        XCTAssertTrue(roi.waitForExistence(timeout: 3))

        let start1 = start.frame
        let roi1 = roi.frame
        assertFullyOnScreen(start1, in: window.frame, label: "Start after round-trip")
        assertFullyOnScreen(roi1, in: window.frame, label: "ROI after round-trip")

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
    }

    private func assertFullyOnScreen(_ rect: CGRect, in window: CGRect, label: String) {
        XCTAssertFalse(rect.isEmpty, "\(label) frame empty")
        XCTAssertGreaterThanOrEqual(rect.minX, window.minX - 1, "\(label) clipped left: \(rect) in \(window)")
        XCTAssertGreaterThanOrEqual(rect.minY, window.minY - 1, "\(label) clipped top: \(rect) in \(window)")
        XCTAssertLessThanOrEqual(rect.maxX, window.maxX + 1, "\(label) clipped right: \(rect) in \(window)")
        XCTAssertLessThanOrEqual(rect.maxY, window.maxY + 1, "\(label) clipped bottom: \(rect) in \(window)")
    }
}
