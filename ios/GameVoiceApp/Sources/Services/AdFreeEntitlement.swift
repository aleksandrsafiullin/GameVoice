import StoreKit
import SwiftUI

/// The verified, unrevoked StoreKit purchases that unlock ad-free use.
@MainActor
public final class AdFreeEntitlement: ObservableObject {
    public static let shared = AdFreeEntitlement()

    @Published private(set) var ownedTips: Set<TipProductID>?
    private var refreshVersion = 0
    private var initialLoad: Task<Void, Never>?

    var isLoaded: Bool { ownedTips != nil }
    public var isAdFree: Bool { ownedTips?.isEmpty == false }
    var highestTip: TipProductID? { ownedTips?.max { $0.tier < $1.tier } }

    func loadIfNeeded() async {
        if isLoaded { return }
        if let initialLoad {
            await initialLoad.value
            return
        }
        let task = Task { await refresh() }
        initialLoad = task
        await task.value
        initialLoad = nil
    }

    func refresh() async {
        refreshVersion += 1
        let version = refreshVersion
        var verifiedTips: Set<TipProductID> = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productType == .nonConsumable,
                  transaction.revocationDate == nil,
                  let tip = TipProductID(rawValue: transaction.productID)
            else { continue }
            verifiedTips.insert(tip)
        }
        // An older refresh must not overwrite the snapshot from a newer update.
        guard version == refreshVersion else { return }
        ownedTips = verifiedTips
    }
}
