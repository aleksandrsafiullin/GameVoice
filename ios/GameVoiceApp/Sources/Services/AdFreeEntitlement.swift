import Foundation
import StoreKit
import GameVoiceCore

// MARK: - AdFreeEntitlement
// Persisted in THREE places so the entitlement survives reinstall and new devices:
//   1. Keychain  — survives app reinstall on the same device
//   2. NSUbiquitousKeyValueStore — survives a new device on the same Apple ID (iCloud KVS)
//   3. UserDefaults — fast in-process cache; rebuilt from Keychain/KVS on launch
//
// adFree = true if ANY of the three says true.

@MainActor
public final class AdFreeEntitlement: ObservableObject {
    public static let shared = AdFreeEntitlement()

    private let udKey = "adFree_v1"
    private let iCloudKey = "adFree_v1"
    private let keychain = KeychainStorage.shared

    @Published public private(set) var isAdFree: Bool = false

    private init() {
        isAdFree = readAny()
    }

    // MARK: - Read

    /// Returns true if ANY persistence layer says adFree.
    public func readAny() -> Bool {
        if UserDefaults.standard.bool(forKey: udKey) { return true }
        if NSUbiquitousKeyValueStore.default.bool(forKey: iCloudKey) { return true }
        if (try? keychain.get(.adFree)) == "true" { return true }
        return false
    }

    // MARK: - Grant

    /// Call on any verified tip.* transaction.
    public func grant() {
        guard !isAdFree else { return }
        UserDefaults.standard.set(true, forKey: udKey)
        NSUbiquitousKeyValueStore.default.set(true, forKey: iCloudKey)
        NSUbiquitousKeyValueStore.default.synchronize()
        try? keychain.set("true", for: .adFree)
        isAdFree = true
    }

    // MARK: - Restore

    /// Check StoreKit 2 `Transaction.all` for any past tip.* purchase.
    /// Must be called from an async context (e.g. on App launch or Restore Purchases).
    public func restoreFromTransactionHistory() async {
        guard !isAdFree else { return }
        for await result in Transaction.all {
            guard case .verified(let tx) = result,
                  tx.productID.hasPrefix("com.gamevoice.tip.") else { continue }
            grant()
            return
        }
        // Also propagate from Keychain/KVS to UserDefaults if the cache was cleared
        if readAny() { isAdFree = true }
    }

    // MARK: - Testing helpers

    /// Reset all three stores — for use in unit tests only.
    public func _resetForTesting() {
        UserDefaults.standard.removeObject(forKey: udKey)
        NSUbiquitousKeyValueStore.default.removeObject(forKey: iCloudKey)
        keychain.delete(.adFree)
        isAdFree = false
    }

    /// Re-read all stores and update isAdFree — for tests that write to stores directly.
    public func _syncFromStoresForTesting() {
        isAdFree = readAny()
    }
}
