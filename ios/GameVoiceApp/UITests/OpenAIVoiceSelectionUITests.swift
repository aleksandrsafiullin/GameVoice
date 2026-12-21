import XCTest

final class OpenAIVoiceSelectionUITests: XCTestCase {
    func testNarratorAndCharacterVoiceChangesAreShownAndPersisted() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES", "-AppUILanguage", "en"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
        app.launch()
        openVoiceAssignments(in: app)

        let narrator = changeVoice("narrator", in: app)
        let character = changeVoice("jason", in: app)

        app.terminate()
        app.launch()
        openVoiceAssignments(in: app)
        XCTAssertEqual(assignment("narrator", in: app).value as? String, narrator)
        XCTAssertEqual(assignment("jason", in: app).value as? String, character)
    }

    private func openVoiceAssignments(in app: XCUIApplication) {
        let settings = app.buttons["settings-button"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        tap(app.buttons["tts-provider-openai"].firstMatch, in: app)
        tap(app.descendants(matching: .any)["character-voices-link"].firstMatch, in: app)
        XCTAssertTrue(app.navigationBars["Character Voices"].waitForExistence(timeout: 5))
    }

    private func changeVoice(_ key: String, in app: XCUIApplication) -> String {
        let row = assignment(key, in: app)
        XCTAssertTrue(row.exists)
        let selectedName = (row.value as? String) == "Marin" ? "Cedar" : "Marin"
        tap(row, in: app)
        let select = app.buttons["voice-option-\(selectedName.lowercased())"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        tap(select, in: app)

        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", selectedName), object: row
        )
        wait(for: [changed], timeout: 5)
        return selectedName
    }

    private func assignment(_ key: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["character-voice-\(key)"].firstMatch
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
        element.tap()
    }
}
