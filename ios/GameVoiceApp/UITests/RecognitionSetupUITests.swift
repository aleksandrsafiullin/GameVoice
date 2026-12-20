import XCTest

final class RecognitionSetupUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchEnvironment["UITEST_MODE"] = "YES"
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ scenario: String) {
        app.launchEnvironment["UITEST_SETUP"] = scenario
        app.launchArguments = scenario == "resume" ? [] : ["-AppUILanguage", "ru"]
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(id) missing", file: file, line: line)
        button.tap()
    }

    private func save(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func assertRunning(_ running: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["start-stop-button"]
        let expected = running ? "running" : "stopped"
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expected), object: button
        )
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed, file: file, line: line)
    }

    func testRequiresBothLanguagesAndCameraPermission() {
        launch("denied")
        XCTAssertTrue(app.buttons["setup-ui-ru"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["setup-allow-camera"].exists)
        XCTAssertFalse(app.buttons["settings-button"].exists)
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        save("01-interface")
        tap("setup-ui-ru")
        XCTAssertTrue(app.buttons["setup-ocr-ru"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup-start"].exists)
        save("02-subtitles")
        tap("setup-ocr-ru")
        XCTAssertTrue(app.buttons["setup-allow-camera"].waitForExistence(timeout: 5))
        save("03-camera")
        tap("setup-allow-camera")
        XCTAssertTrue(app.buttons["setup-camera-settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setup-confirm-region"].exists)
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        save("03-denied")
        // iOS can relaunch the app after granting access in Settings.
        app.terminate()
        launch("resume")
        XCTAssertTrue(app.buttons["setup-confirm-region"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        tap("setup-back")
        XCTAssertTrue(app.buttons["setup-ocr-ru"].waitForExistence(timeout: 5))
        tap("setup-back")
        XCTAssertTrue(app.buttons["setup-ui-ru"].waitForExistence(timeout: 5))
    }

    func testFirstStartReadsOnlyInsideRegionThenRestartsOnNextLaunch() throws {
        launch("fresh")
        tap("setup-ui-ru")
        tap("setup-ocr-ru")
        tap("setup-allow-camera")
        let region = app.descendants(matching: .any)["roi-hit-target"].firstMatch
        XCTAssertTrue(region.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        XCTAssertTrue(app.staticTexts["Камера по умолчанию"].exists)
        XCTAssertFalse(app.scrollViews["setup-region-help-scroll"].exists)
        XCTAssertTrue(app.buttons["lens-wide"].isSelected)
        let before = try XCTUnwrap(region.value as? String)
        tap("lens-ultraWide")
        XCTAssertTrue(app.buttons["lens-ultraWide"].isSelected)
        tap("lens-telephoto")
        XCTAssertTrue(app.buttons["lens-telephoto"].isSelected)
        XCTAssertEqual(before, region.value as? String)
        save("04-region")
        let corner = region.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        corner.press(forDuration: 0.25, thenDragTo: region.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.1)))
        let after = try XCTUnwrap(region.value as? String)
        XCTAssertNotEqual(before.split(separator: "#").first, after.split(separator: "#").first)
        tap("setup-confirm-region")
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        let preview = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'setup-preview-'")).firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let chosen = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'setup-voice-'")).firstMatch.label
        preview.tap()
        save("05-voice")
        // Interrupting on the final page is not equivalent to pressing Start.
        app.terminate()
        launch("resume")
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["setup-start"].label, "Начать озвучку")
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        tap("setup-start")
        assertRunning(true)
        XCTAssertTrue(app.buttons["lens-telephoto"].isSelected)
        XCTAssertEqual((region.value as? String)?.split(separator: "#").first, after.split(separator: "#").first)
        let caption = app.descendants(matching: .any)["live-subtitle"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 12))
        XCTAssertTrue(caption.label.localizedCaseInsensitiveContains("месте"), caption.label)
        XCTAssertFalse(caption.label.contains("Outside"))
        save("06-reading")
        tap("start-stop-button")
        assertRunning(false)
        XCUIDevice.shared.press(.home)
        app.activate()
        assertRunning(false)
        app.terminate()
        launch("resume")
        assertRunning(true)
        XCTAssertTrue(app.buttons["lens-telephoto"].isSelected)
        XCTAssertFalse(app.buttons["setup-start"].exists)
        XCTAssertTrue(caption.waitForExistence(timeout: 12))
        XCTAssertTrue(caption.label.localizedCaseInsensitiveContains("месте"))
        tap("status-summary-toggle")
        XCTAssertTrue(app.staticTexts[chosen].firstMatch.waitForExistence(timeout: 5), chosen)
        tap("start-stop-button")
        assertRunning(false)
    }

    func testSettingsRestartsAllFiveStepsAndKeepsPreviousFraming() throws {
        launch("fresh")
        tap("setup-ui-ru")
        tap("setup-ocr-ru")
        tap("setup-allow-camera")
        tap("lens-telephoto")
        let region = app.descendants(matching: .any)["roi-hit-target"].firstMatch
        let frame = try XCTUnwrap(region.value as? String).split(separator: "#").first
        tap("setup-confirm-region")
        tap("setup-start")
        assertRunning(true)

        tap("settings-button")
        let replay = app.buttons["restart-setup"]
        XCTAssertTrue(replay.waitForExistence(timeout: 6))
        XCTAssertTrue(replay.isHittable)
        XCTAssertEqual(replay.label, "Пройти обучение заново")
        save("07-settings")
        replay.tap()
        XCTAssertTrue(app.buttons["setup-ui-ru"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["settings-done-button"].exists)
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        save("08-restart")
        tap("setup-ui-ru")
        tap("setup-ocr-en")
        XCTAssertTrue(app.buttons["setup-open-camera"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["setup-allow-camera"].exists)
        save("09-granted")
        tap("setup-open-camera")
        XCTAssertTrue(app.buttons["setup-confirm-region"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["lens-telephoto"].isSelected)
        XCTAssertEqual((region.value as? String)?.split(separator: "#").first, frame)
        tap("lens-ultraWide")
        save("10-camera")
        tap("setup-confirm-region")
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["English"].exists)
        app.terminate()
        launch("resume")
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
        tap("setup-start")
        assertRunning(true)
        XCTAssertTrue(app.buttons["lens-ultraWide"].isSelected)
        let line = app.descendants(matching: .any)["live-subtitle"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 12))
        XCTAssertTrue(line.label.contains("Ready"), line.label)
        tap("start-stop-button")
        assertRunning(false)
        tap("settings-button")
        tap("restart-setup")
        XCTAssertTrue(app.buttons["setup-ui-ru"].waitForExistence(timeout: 6))
        app.terminate()
        launch("resume")
        XCTAssertTrue(app.buttons["setup-ui-ru"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["start-stop-button"].exists)
    }

    func testDifferentMenuAndSubtitleLanguagesInLandscape() {
        launch("fresh")
        tap("setup-ui-ru")
        tap("setup-ocr-en")
        tap("setup-allow-camera")
        XCTAssertTrue(app.buttons["setup-confirm-region"].waitForExistence(timeout: 6))
        XCUIDevice.shared.orientation = .landscapeLeft
        let wide = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.app.frame.width > self.app.frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [wide], timeout: 5), .completed)
        tap("lens-ultraWide")
        XCTAssertTrue(app.buttons["lens-ultraWide"].isSelected)
        XCTAssertFalse(app.scrollViews["setup-region-help-scroll"].exists)
        save("04-landscape")
        tap("setup-confirm-region")
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 8))
        tap("setup-back")
        XCTAssertTrue(app.buttons["lens-ultraWide"].isSelected)
        tap("setup-confirm-region")
        XCTAssertTrue(app.buttons["setup-start"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["setup-start"].label, "Начать озвучку")
        XCTAssertTrue(app.staticTexts["English"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'setup-preview-'")).firstMatch.isHittable)
        save("05-landscape")
        tap("setup-start")
        assertRunning(true)
        XCTAssertTrue(app.buttons["lens-ultraWide"].isSelected)
        let caption = app.descendants(matching: .any)["live-subtitle"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 12))
        XCTAssertTrue(caption.label.contains("Ready"), caption.label)
        tap("start-stop-button")
        assertRunning(false)
    }
}
