import Foundation
import StoreKit
import os

private let tipLog = Logger(subsystem: "com.gamevoice", category: "tipstore")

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
    @Published public private(set) var loadFailed: Bool = false
    @Published public private(set) var thankYouProduct: Product?

    /// Last Product.products request diagnostics (surfaced in debug overlay).
    @Published public private(set) var lastRequestedIDs: [String] = TipProductID.allCases.map(\.rawValue)
    @Published public private(set) var lastReturnedCount: Int = -1
    @Published public private(set) var lastLoadError: String = ""
    @Published public private(set) var lastLoadNote: String = ""

    // Highest badge tier earned — persisted in UserDefaults
    @Published public private(set) var badgeTier: Int = 0 {
        didSet { UserDefaults.standard.set(badgeTier, forKey: "TipBadgeTier_v1") }
    }

    private var transactionUpdates: Task<Void, Never>?

    /// Optional sink so AppViewModel.debugInfo can mirror tip diagnostics.
    /// Args: requested IDs, returned count, error string, note.
    public var onDiagnostics: (([String], Int, String, String) -> Void)?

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
        loadFailed = false
        defer { isLoading = false }
        let ids = TipProductID.allCases.map { $0.rawValue }
        lastRequestedIDs = ids
        tipLog.info("Product.products requesting \(ids.joined(separator: ","), privacy: .public)")
        do {
            let loaded = try await Product.products(for: ids)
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
                errorMessage = String(localized: "tip.products.unavailable")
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
