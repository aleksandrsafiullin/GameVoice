import XCTest

final class OpenAIKeyConsentUITests: XCTestCase {
    func testConnectShowsConsentBeforeSavingAnOpenAIKey() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES", "-AppUILanguage", "en"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
        app.launch()

        let settingsButton = app.buttons["settings-button"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 10))
        settingsButton.tap()

        let provider = app.buttons["tts-provider-openai"].firstMatch
        scroll(app, until: provider)
        XCTAssertTrue(provider.exists)
        provider.tap()

        let manageKey = app.buttons["openai-manage-api-key"].firstMatch
        scroll(app, until: manageKey)
        XCTAssertTrue(manageKey.isHittable)
        manageKey.tap()

        let keyField = app.secureTextFields["openai-api-key-field"].firstMatch
        XCTAssertTrue(keyField.waitForExistence(timeout: 5))
        keyField.tap()
        keyField.typeText("example-key-for-consent-ui")

        let connect = app.buttons["openai-connect"].firstMatch
        scroll(app, until: connect)
        XCTAssertTrue(connect.exists)
        connect.tap()

        let consent = app.alerts["Send subtitle text to OpenAI?"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertTrue(consent.buttons["Allow"].exists)
        consent.buttons["Cancel"].tap()
        XCTAssertFalse(consent.exists)
    }

    private func scroll(_ app: XCUIApplication, until element: XCUIElement) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
    }
}
