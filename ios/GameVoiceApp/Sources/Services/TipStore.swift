import Foundation
import StoreKit

// MARK: - Tip product IDs

public enum TipProductID: String, CaseIterable {
    case small  = "com.gamevoice.tip.small"
    case medium = "com.gamevoice.tip.medium"
    case large  = "com.gamevoice.tip.large"
    case huge   = "com.gamevoice.tip.huge"

    public var tier: Int {
        switch self { case .small: return 1; case .medium: return 2; case .large: return 3; case .huge: return 4 }
    }

    public var badgeEmoji: String {
        switch self { case .small: return "☕"; case .medium: return "🍕"; case .large: return "🎁"; case .huge: return "🏆" }
    }
}

// MARK: - TipStore (StoreKit 2)

@MainActor
public final class TipStore: ObservableObject {
    @Published public private(set) var products: [Product] = []
    @Published public private(set) var isLoading: Bool = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var thankYouProduct: Product?

    // Highest badge tier earned — persisted in UserDefaults
    @Published public private(set) var badgeTier: Int = 0 {
        didSet { UserDefaults.standard.set(badgeTier, forKey: "TipBadgeTier_v1") }
    }

    private var transactionUpdates: Task<Void, Never>?

    public init() {
        badgeTier = UserDefaults.standard.integer(forKey: "TipBadgeTier_v1")
        transactionUpdates = Task.detached { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(transactionResult: result)
            }
        }
    }

    deinit { transactionUpdates?.cancel() }

    // MARK: - Load products

    public func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let ids = TipProductID.allCases.map { $0.rawValue }
            products = try await Product.products(for: ids)
                .sorted { a, b in
                    let ta = TipProductID(rawValue: a.id)?.tier ?? 0
                    let tb = TipProductID(rawValue: b.id)?.tier ?? 0
                    return ta < tb
                }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Purchase

    public func purchase(_ product: Product) async {
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                await handle(transactionResult: verification)
            case .pending:
                errorMessage = String(localized: "Purchase pending")
            case .userCancelled:
                break
            @unknown default: break
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Restore

    public func restore() async {
        do {
            try await AppStore.sync()
            // Check Transaction.all for any historic tip.* purchase to restore adFree
            await AdFreeEntitlement.shared.restoreFromTransactionHistory()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Internal

    private func handle(transactionResult: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = transactionResult else { return }
        if let tipID = TipProductID(rawValue: transaction.productID) {
            if tipID.tier > badgeTier { badgeTier = tipID.tier }
            thankYouProduct = products.first { $0.id == transaction.productID }
            // Any verified tip purchase removes ads permanently
            await AdFreeEntitlement.shared.grant()
        }
        await transaction.finish()
    }

    // MARK: - Convenience

    public var badgeEmoji: String? {
        guard badgeTier > 0,
              let tipID = TipProductID.allCases.first(where: { $0.tier == badgeTier })
        else { return nil }
        return tipID.badgeEmoji
    }
}
