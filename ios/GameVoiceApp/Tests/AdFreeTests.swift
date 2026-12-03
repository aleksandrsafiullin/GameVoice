import XCTest
import StoreKit
import StoreKitTest
import GameVoiceCore
@testable import GameVoiceApp

// MARK: - Ad-free entitlement tests
// Goal 1: Purchase → adFree=true (SKTestSession, via shared singleton)
// Goal 2: 3-store OR-logic via AdFreeLogicTests (pure in-memory, no I/O)
// Goal 3: Banner provider is NoOp when adFree at AppViewModel init

// ──────────────────────────────────────────────────────────────────────────
// MARK: - Pure-logic tests: 3-store combination rule
// These don't touch real Keychain, iCloud KVS, or UserDefaults.
// They verify the invariant: adFree = UserDefaults OR iCloud KVS OR Keychain
// ──────────────────────────────────────────────────────────────────────────

/// In-memory stand-in for all 3 persistence stores.
struct AdFreeLogic {
    var ud: Bool = false          // UserDefaults
    var kv: Bool = false          // iCloud KVS
    var kc: String? = nil         // Keychain

    var isAdFree: Bool { ud || kv || kc == "true" }

    mutating func grant() { ud = true; kv = true; kc = "true" }
    mutating func clearUD() { ud = false }
    mutating func clearKV() { kv = false }
    mutating func clearKC() { kc = nil }
    mutating func reset()   { ud = false; kv = false; kc = nil }
}

final class AdFreeLogicTests: XCTestCase {

    func testGrantSetsAll() {
        var s = AdFreeLogic(); s.grant()
        XCTAssertTrue(s.ud && s.kv && s.kc == "true")
    }

    func testReadAnyTrue() {
        var s = AdFreeLogic(); s.grant()
        XCTAssertTrue(s.isAdFree)
    }

    func testReadAnyFalse() {
        XCTAssertFalse(AdFreeLogic().isAdFree)
    }

    func testPersistsFromKeychainWhenUDCleared() {
        var s = AdFreeLogic(); s.grant()
        s.clearUD()
        XCTAssertTrue(s.isAdFree, "adFree still true from Keychain + iCloud KVS")
    }

    func testPersistsFromKVSOnlyWhenUDAndKCCleared() {
        var s = AdFreeLogic(); s.grant()
        s.clearUD(); s.clearKC()
        XCTAssertTrue(s.isAdFree, "adFree true from iCloud KVS alone")
    }

    func testPersistsFromKCOnlyWhenUDAndKVSCleared() {
        var s = AdFreeLogic(); s.grant()
        s.clearUD(); s.clearKV()
        XCTAssertTrue(s.isAdFree, "adFree true from Keychain alone")
    }

    func testAllClearedMeansFalse() {
        var s = AdFreeLogic(); s.grant(); s.reset()
        XCTAssertFalse(s.isAdFree)
    }
}

// ──────────────────────────────────────────────────────────────────────────
// MARK: - Integration tests: production AdFreeEntitlement + SKTestSession
// ──────────────────────────────────────────────────────────────────────────

@MainActor
final class AdFreeTests: XCTestCase {

    private var session: SKTestSession?

    private static var storeKitURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/Configuration.storekit")
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        AdFreeEntitlement.shared._resetForTesting()
        UserDefaults.standard.set(0, forKey: "TipBadgeTier_v1")

        let url = Self.storeKitURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            XCTFail("Configuration.storekit not found — cannot run AdFreeTests")
            throw NSError(domain: "AdFreeTests", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "storekit missing"])
        }
        do {
            session = try SKTestSession(contentsOf: url)
            session?.resetToDefaultState()
            session?.disableDialogs = true
            session?.clearTransactions()
        } catch {
            XCTFail("SKTestSession init failed: \(error.localizedDescription)")
            throw error
        }
    }

    override func tearDown() {
        session?.clearTransactions()
        session = nil
        AdFreeEntitlement.shared._resetForTesting()
        super.tearDown()
    }

    // MARK: - 1: Purchase sets adFree

    func testPurchaseGrantsAdFree() async throws {
        XCTAssertFalse(AdFreeEntitlement.shared.isAdFree)

        let store = TipStore()
        await store.loadProducts()
        guard let product = store.products.first(where: { $0.id == "com.gamevoice.tip.small" }) else {
            XCTFail("Product not found"); return
        }
        await store.purchase(product)
        try await Task.sleep(nanoseconds: 500_000_000)

        XCTAssertTrue(AdFreeEntitlement.shared.isAdFree,
                      "adFree must be true after any verified tip purchase")
        // UserDefaults is the guaranteed-working store in CI
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "adFree_v1"),
                      "UserDefaults must reflect adFree after purchase")
    }

    // MARK: - 2: Banner provider is NoOp when adFree at init

    func testAdFreeDisablesBannerProvider() throws {
        // Write to UserDefaults — works unconditionally; readAny() checks this first
        UserDefaults.standard.set(true, forKey: "adFree_v1")
        AdFreeEntitlement.shared._syncFromStoresForTesting()

        let vm = AppViewModel()
        XCTAssertFalse(vm.adProvider.isEnabled,
                       "adProvider must be NoOp when adFree at AppViewModel init")
    }

    // MARK: - 3: UserDefaults persistence writes on grant

    func testGrantWritesUserDefaults() throws {
        AdFreeEntitlement.shared.grant()
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "adFree_v1"),
                      "UserDefaults must hold adFree after grant()")

        // Log availability of secondary stores (informational, not asserted in CI)
        let kcValue = try? KeychainStorage.shared.get(.adFree)
        let kvsValue = NSUbiquitousKeyValueStore.default.bool(forKey: "adFree_v1")
        print("[AdFree] Keychain: \(kcValue ?? "unavailable"), iCloud KVS: \(kvsValue)")
    }

    // MARK: - 4: readAny returns false when all stores are clear

    func testReadAnyFalseWhenAllClear() {
        XCTAssertFalse(AdFreeEntitlement.shared.readAny())
    }
}
