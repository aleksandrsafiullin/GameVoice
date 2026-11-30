import XCTest
import StoreKit
import StoreKitTest
@testable import GameVoiceApp

// MARK: - StoreKit tip jar tests
// Uses SKTestSession to simulate purchases in the iOS Simulator.
// SKTestSession requires:
//   - The .storekit configuration file in the test bundle
//   - iOS 14+ Simulator (we target iOS 17+, so this is satisfied)
//   - Xcode 12+ on the CI runner (satisfied by macos-latest with Xcode 26)

@MainActor
final class TipStoreTests: XCTestCase {

    private var session: SKTestSession?

    override func setUpWithError() throws {
        try super.setUpWithError()
        // Locate the StoreKit configuration in the test bundle
        let bundle = Bundle(for: TipStoreTests.self)
        guard bundle.url(forResource: "Configuration", withExtension: "storekit") != nil else {
            throw XCTSkip(
                "Configuration.storekit not found in test bundle. " +
                "Ensure it is listed in project.yml GameVoiceAppTests resources. " +
                "SKTestSession cannot run without the configuration file."
            )
        }
        do {
            session = try SKTestSession(configurationFileNamed: "Configuration")
            session?.resetToDefaultState()
            session?.disableDialogs = true
            session?.clearTransactions()
        } catch {
            throw XCTSkip("SKTestSession init failed: \(error.localizedDescription). " +
                          "StoreKit testing may require a connected App Store environment.")
        }
    }

    override func tearDown() {
        session?.clearTransactions()
        session = nil
        super.tearDown()
    }

    // MARK: - Product loading

    func testProductsLoad() async throws {
        let store = TipStore()
        await store.loadProducts()
        XCTAssertFalse(store.products.isEmpty,
                       "Products should load from Configuration.storekit; got error: \(store.errorMessage ?? "none")")
        let ids = store.products.map { $0.id }
        XCTAssertTrue(ids.contains("com.gamevoice.tip.small"))
        XCTAssertTrue(ids.contains("com.gamevoice.tip.medium"))
        XCTAssertTrue(ids.contains("com.gamevoice.tip.large"))
        XCTAssertTrue(ids.contains("com.gamevoice.tip.huge"))
    }

    // MARK: - Purchase and badge

    func testPurchaseSmallTipGrantsBadge() async throws {
        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.small" }) else {
            XCTFail("com.gamevoice.tip.small not found in products")
            return
        }

        XCTAssertEqual(store.badgeTier, 0, "Badge starts at 0")
        await store.purchase(product)

        // Give StoreKit a moment to process
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.badgeTier, 1, "Small tip should grant tier 1 badge")
        XCTAssertEqual(store.badgeEmoji, "☕")
    }

    func testPurchaseHugeTipGrantsHighestBadge() async throws {
        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.huge" }) else {
            XCTFail("com.gamevoice.tip.huge not found in products")
            return
        }
        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.badgeTier, 4, "Huge tip should grant tier 4 badge")
        XCTAssertEqual(store.badgeEmoji, "🏆")
    }

    func testBadgePersists() async throws {
        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.medium" }) else {
            XCTFail("medium not found")
            return
        }
        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertGreaterThanOrEqual(store.badgeTier, 2)

        // Create a new TipStore — badge tier should be restored from UserDefaults
        let store2 = TipStore()
        XCTAssertGreaterThanOrEqual(store2.badgeTier, 2, "Badge should persist across TipStore instances")
    }

    // MARK: - TipProductID

    func testTipProductIDTiers() {
        XCTAssertEqual(TipProductID.small.tier, 1)
        XCTAssertEqual(TipProductID.medium.tier, 2)
        XCTAssertEqual(TipProductID.large.tier, 3)
        XCTAssertEqual(TipProductID.huge.tier, 4)
    }

    func testTipProductIDBadgeEmojis() {
        XCTAssertEqual(TipProductID.small.badgeEmoji, "☕")
        XCTAssertEqual(TipProductID.medium.badgeEmoji, "🍕")
        XCTAssertEqual(TipProductID.large.badgeEmoji, "🎁")
        XCTAssertEqual(TipProductID.huge.badgeEmoji, "🏆")
    }
}
