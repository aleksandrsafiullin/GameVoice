import XCTest
import StoreKit
import StoreKitTest
import GameVoiceCore
@testable import GameVoiceApp

// MARK: - Ad-free entitlement tests
// These tests all run with the same SKTestSession setup as TipStoreTests.
// Three goals:
//   1. Verified tip purchase → adFree = true
//   2. adFree persists in Keychain even after UserDefaults is cleared
//   3. When adFree on init, AppViewModel uses NoOpAdProvider

@MainActor
final class AdFreeTests: XCTestCase {

    private var session: SKTestSession?

    private static var storeKitURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // .../Tests/
            .deletingLastPathComponent()   // .../GameVoiceApp/
            .appendingPathComponent("Resources/Configuration.storekit")
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        // Reset all three stores so each test starts clean
        AdFreeEntitlement.shared._resetForTesting()

        let url = Self.storeKitURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip(
                "Configuration.storekit not found at \(url.path). " +
                "Cannot run AdFree tests without StoreKit session."
            )
        }
        do {
            session = try SKTestSession(contentsOf: url)
            session?.resetToDefaultState()
            session?.disableDialogs = true
            session?.clearTransactions()
        } catch {
            throw XCTSkip("SKTestSession init failed: \(error.localizedDescription)")
        }

        // Also reset badge tier
        UserDefaults.standard.set(0, forKey: "TipBadgeTier_v1")
    }

    override func tearDown() {
        session?.clearTransactions()
        session = nil
        AdFreeEntitlement.shared._resetForTesting()
        super.tearDown()
    }

    // MARK: - 1: Purchase grants adFree

    func testPurchaseGrantsAdFree() async throws {
        XCTAssertFalse(AdFreeEntitlement.shared.isAdFree, "Should start not ad-free")

        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.small" }) else {
            XCTFail("Product not found"); return
        }

        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)  // let transaction process

        XCTAssertTrue(AdFreeEntitlement.shared.isAdFree,
                      "adFree must be true after any verified tip purchase")
    }

    // MARK: - 2: adFree persists from Keychain after UserDefaults is cleared

    func testAdFreePersistsFromKeychain() throws {
        // Grant via Keychain directly (simulates reinstall scenario)
        try KeychainStorage.shared.set("true", for: .adFree)
        UserDefaults.standard.removeObject(forKey: "adFree_v1")

        // A fresh read should still return true (from Keychain)
        XCTAssertTrue(AdFreeEntitlement.shared.readAny(),
                      "adFree should be true from Keychain even when UserDefaults is cleared")
    }

    // MARK: - 3: NoOpAdProvider when adFree at init

    func testAdFreeDisablesBannerProvider() throws {
        // Pre-grant adFree so the next AppViewModel init sees it
        try KeychainStorage.shared.set("true", for: .adFree)

        // AppViewModel reads adFree on init and sets NoOpAdProvider
        let vm = AppViewModel()
        XCTAssertFalse(vm.adProvider.isEnabled,
                       "adProvider must be NoOp (not enabled) when adFree at launch")
    }

    // MARK: - 4: adFree visible via three stores independently

    func testGrantWritesAllThreeStores() throws {
        AdFreeEntitlement.shared.grant()

        XCTAssertTrue(UserDefaults.standard.bool(forKey: "adFree_v1"),
                      "UserDefaults must be set after grant()")
        XCTAssertEqual(try? KeychainStorage.shared.get(.adFree), "true",
                       "Keychain must be set after grant()")
        // iCloud KVS may not sync in CI (no team entitlement), but the value should be set locally
        XCTAssertTrue(NSUbiquitousKeyValueStore.default.bool(forKey: "adFree_v1"),
                      "iCloud KVS must be set locally after grant() (sync requires valid Apple ID)")
    }

    // MARK: - 5: readAny returns false when all stores are clear

    func testReadAnyFalseWhenAllClear() {
        // _resetForTesting clears all three; readAny should be false
        XCTAssertFalse(AdFreeEntitlement.shared.readAny())
    }
}
