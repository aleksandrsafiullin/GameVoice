import StoreKitTest
import XCTest

final class TipArtworkUITests: XCTestCase {
    @MainActor
    func testShowsFourLocalTips() throws {
        continueAfterFailure = false
        let configuration = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "Configuration", withExtension: "storekit")
        )
        let session = try SKTestSession(contentsOf: configuration)
        defer { withExtendedLifetime(session) {} }

        let app = XCUIApplication()
        app.launchArguments += ["-UITestMode", "YES"]
        app.launchEnvironment["UITEST_MODE"] = "YES"
        app.launch()

        let denyCamera = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            .alerts.buttons["Don’t Allow"].firstMatch
        if denyCamera.waitForExistence(timeout: 1.5) {
            denyCamera.tap()
        }

        let settings = app.buttons["settings-button"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()

        let tipJar = app.buttons["tip-jar-link"]
        XCTAssertTrue(tipJar.waitForExistence(timeout: 10))
        tipJar.tap()

        for tier in ["small", "medium", "large", "huge"] {
            let productID = "com.gamevoice.support.\(tier)"
            let price = app.buttons["tip-price-\(productID)"]
            XCTAssertTrue(price.waitForExistence(timeout: 15), "Missing product \(productID)")
            XCTAssertTrue(price.isHittable, "Product row is offscreen: \(productID)")
        }

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "TipJar"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
