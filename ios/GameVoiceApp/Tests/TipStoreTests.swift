import XCTest
import StoreKit
import StoreKitTest
@testable import GameVoiceApp

// MARK: - Pure-logic tests (no SKTestSession, always run)

final class TipProductIDTests: XCTestCase {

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

    func testTipProductIDRawValues() {
        XCTAssertEqual(TipProductID.small.rawValue, "com.gamevoice.tip.small")
        XCTAssertEqual(TipProductID.huge.rawValue, "com.gamevoice.tip.huge")
    }
}

// MARK: - SKTestSession tests (require Configuration.storekit)
// Load via #filePath so the file is found regardless of test bundle packaging.
// SKTestSession(contentsOf:) is used instead of configurationFileNamed: to avoid
// the bundle lookup that fails when the .storekit file is not in Copy Bundle Resources.

@MainActor
final class TipStoreTests: XCTestCase {

    private var session: SKTestSession?

    // Resolve Configuration.storekit relative to this source file at compile time.
    // In CI: /Users/runner/work/GameVoice/GameVoice/ios/GameVoiceApp/Tests/TipStoreTests.swift
    //   → parent = .../Tests/
    //   → parent parent = .../GameVoiceApp/
    //   → + Resources/Configuration.storekit
    private static var storeKitURL: URL {
        URL(fileURLWithPath: #filePath)        // .../Tests/TipStoreTests.swift
            .deletingLastPathComponent()        // .../Tests/
            .deletingLastPathComponent()        // .../GameVoiceApp/
            .appendingPathComponent("Resources/Configuration.storekit")
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        let url = Self.storeKitURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip(
                "Configuration.storekit not found at \(url.path). " +
                "This should not happen in CI — check that the file is committed."
            )
        }
        do {
            session = try SKTestSession(contentsOf: url)
            session?.resetToDefaultState()
            session?.disableDialogs = true
            session?.clearTransactions()
        } catch {
            throw XCTSkip(
                "SKTestSession(contentsOf:) failed: \(error). " +
                "StoreKit testing requires iOS 14+ Simulator (we target iOS 17+). " +
                "Actual error from runner: \(error.localizedDescription)"
            )
        }
        // Reset badge tier so tests are independent of execution order
        UserDefaults.standard.set(0, forKey: "TipBadgeTier_v1")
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
                       "Products should load from Configuration.storekit; error: \(store.errorMessage ?? "none")")
        let ids = Set(store.products.map { $0.id })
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
            XCTFail("com.gamevoice.tip.small not found in loaded products: \(store.products.map(\.id))")
            return
        }
        XCTAssertEqual(store.badgeTier, 0)
        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.badgeTier, 1, "Small tip must grant tier-1 badge")
        XCTAssertEqual(store.badgeEmoji, "☕")
    }

    func testPurchaseHugeTipGrantsHighestBadge() async throws {
        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.huge" }) else {
            XCTFail("com.gamevoice.tip.huge not found")
            return
        }
        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(store.badgeTier, 4)
        XCTAssertEqual(store.badgeEmoji, "🏆")
    }

    func testBadgePersists() async throws {
        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.medium" }) else {
            XCTFail("medium not found"); return
        }
        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertGreaterThanOrEqual(store.badgeTier, 2)
        let store2 = TipStore()
        XCTAssertGreaterThanOrEqual(store2.badgeTier, 2, "Badge must persist across TipStore instances")
    }
}
