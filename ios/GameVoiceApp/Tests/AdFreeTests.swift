import StoreKit
import StoreKitTest
import XCTest
@testable import GameVoiceApp

@MainActor
final class AdFreeTests: XCTestCase {
    private var session: SKTestSession?

    override func setUpWithError() throws {
        try super.setUpWithError()
        let configuration = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/Configuration.storekit")
        let session = try SKTestSession(contentsOf: configuration)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        self.session = session
    }

    override func tearDown() {
        session?.clearTransactions()
        session = nil
        super.tearDown()
    }

    func testEveryLevelDisablesBothAdsAndRestoresOnFreshState() async throws {
        let session = try XCTUnwrap(session)
        for level in TipProductID.allCases {
            session.clearTransactions()
            let entitlement = AdFreeEntitlement()
            XCTAssertFalse(entitlement.isLoaded)
            await entitlement.refresh()
            XCTAssertTrue(entitlement.isLoaded)
            XCTAssertFalse(entitlement.isAdFree)
            XCTAssertTrue(BannerAdVisibility.shouldShow(isAdFree: entitlement.isAdFree))
            XCTAssertTrue(AppOpenAdPolicy.shouldShow(
                launchCount: 3, isAdFree: entitlement.isAdFree,
                isSessionRunning: false, screenshotMode: false, lastShownAt: nil
            ))

            let store = TipStore(entitlement: entitlement)
            await store.loadProducts()
            let product = try XCTUnwrap(store.products.first { $0.id == level.rawValue })
            XCTAssertEqual(product.type, .nonConsumable)
            await store.purchase(product)

            XCTAssertEqual(entitlement.ownedTips, [level])
            XCTAssertFalse(BannerAdVisibility.shouldShow(isAdFree: entitlement.isAdFree))
            XCTAssertEqual(AppOpenAdPolicy.denyReason(
                launchCount: 3, isAdFree: entitlement.isAdFree,
                isSessionRunning: false, screenshotMode: false, lastShownAt: nil
            ), .adFree)

            let freshEntitlement = AdFreeEntitlement()
            let restoredStore = TipStore(entitlement: freshEntitlement)
            XCTAssertFalse(freshEntitlement.isLoaded)
            await restoredStore.restore()
            XCTAssertEqual(freshEntitlement.ownedTips, [level])
            XCTAssertEqual(freshEntitlement.highestTip, level)
        }
    }
}
