import Foundation
import StoreKit
import os

private let tipLog = Logger(subsystem: "com.gamevoice", category: "tipstore")

// MARK: - Tip product IDs

public enum TipProductID: String, CaseIterable {
    case small  = "com.gamevoice.support.small"
    case medium = "com.gamevoice.support.medium"
    case large  = "com.gamevoice.support.large"
    case huge   = "com.gamevoice.support.huge"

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
    @Published public private(set) var loadFailed: Bool = false
    @Published public private(set) var thankYouProduct: Product?
    @Published private(set) var isPurchasing = false

    /// Last Product.products request diagnostics (surfaced in debug overlay).
    @Published public private(set) var lastRequestedIDs: [String] = TipProductID.allCases.map(\.rawValue)
    @Published public private(set) var lastReturnedCount: Int = -1
    @Published public private(set) var lastLoadError: String = ""
    @Published public private(set) var lastLoadNote: String = ""

    private let entitlement: AdFreeEntitlement
    private var transactionUpdates: Task<Void, Never>?

    /// Optional sink so AppViewModel.debugInfo can mirror tip diagnostics.
    /// Args: requested IDs, returned count, error string, note.
    public var onDiagnostics: (([String], Int, String, String) -> Void)?

    public init(entitlement: AdFreeEntitlement? = nil) {
        self.entitlement = entitlement ?? .shared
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
        loadFailed = false
        defer { isLoading = false }
        let ids = TipProductID.allCases.map { $0.rawValue }
        lastRequestedIDs = ids
        tipLog.info("Product.products requesting \(ids.joined(separator: ","), privacy: .public)")
        do {
            let loaded = try await Product.products(for: ids)
                .filter { $0.type == .nonConsumable }
                .sorted { a, b in
                    let ta = TipProductID(rawValue: a.id)?.tier ?? 0
                    let tb = TipProductID(rawValue: b.id)?.tier ?? 0
                    return ta < tb
                }
            products = loaded
            lastReturnedCount = loaded.count
            lastLoadError = ""
            if loaded.isEmpty {
                // StoreKit returns [] (not an error) when products are missing from
                // App Store Connect readiness OR when the Paid Apps Agreement /
                // sandbox account / bundle-id pairing is wrong. .storekit config
                // only applies under Xcode Run — not xcodebuild+devicectl installs.
                loadFailed = true
                lastLoadNote = "empty: check ASC status, Paid Apps Agreement, sandbox Apple ID, bundle id"
                errorMessage = L10n.t("tip.products.unavailable")
                tipLog.warning("Product.products returned 0 for \(ids.joined(separator: ","), privacy: .public)")
            } else {
                errorMessage = nil
                loadFailed = false
                lastLoadNote = "ok ids=\(loaded.map(\.id).joined(separator: ","))"
                tipLog.info("Product.products returned \(loaded.count)")
            }
        } catch {
            products = []
            loadFailed = true
            lastReturnedCount = 0
            lastLoadError = error.localizedDescription
            lastLoadNote = "error"
            errorMessage = error.localizedDescription
            tipLog.error("Product.products error: \(error.localizedDescription, privacy: .public)")
        }
        onDiagnostics?(lastRequestedIDs, lastReturnedCount, lastLoadError, lastLoadNote)
    }

    // MARK: - Purchase

    public func purchase(_ product: Product) async {
        guard !isPurchasing, product.type == .nonConsumable,
              let tip = TipProductID(rawValue: product.id),
              entitlement.ownedTips?.contains(tip) == false else { return }
        isPurchasing = true
        errorMessage = nil
        defer { isPurchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if await handle(transactionResult: verification) {
                    thankYouProduct = product
                } else {
                    errorMessage = L10n.t("Purchase verification failed")
                }
            case .pending:
                errorMessage = L10n.t("Purchase pending")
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
        errorMessage = nil
        do {
            try await AppStore.sync()
            await entitlement.refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Internal

    @discardableResult
    private func handle(transactionResult: VerificationResult<Transaction>) async -> Bool {
        guard case .verified(let transaction) = transactionResult,
              transaction.productType == .nonConsumable,
              TipProductID(rawValue: transaction.productID) != nil else { return false }
        await entitlement.refresh()
        await transaction.finish()
        return transaction.revocationDate == nil
    }

    // MARK: - Convenience

    public var badgeProductID: TipProductID? {
        entitlement.highestTip
    }

    public var badgeTier: Int { badgeProductID?.tier ?? 0 }

    public var badgeEmoji: String? {
        badgeProductID?.badgeEmoji
    }
}
