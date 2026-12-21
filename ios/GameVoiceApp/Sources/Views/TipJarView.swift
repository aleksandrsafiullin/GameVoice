import SwiftUI
import StoreKit

struct TipJarView: View {
    @ObservedObject var store: TipStore
    @ObservedObject private var adFree = AdFreeEntitlement.shared
    @State private var showThankYou = false

    var body: some View {
        List {
            if let badge = store.badgeProductID {
                Section {
                    HStack {
                        TipArtwork(tip: badge, size: 44)
                        Text(L10n.t("Thank you for your support!"))
                            .fontWeight(.semibold)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section(L10n.t("Support the Developer")) {
                if adFree.isAdFree {
                    Label(L10n.t("Ad-free"), systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .fontWeight(.semibold)
                } else {
                    Text(L10n.t("Any tip removes ads forever."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(L10n.t("Each level is a one-time purchase."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if store.isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                        Text(L10n.t("Loading products\u{2026}"))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else if store.products.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(
                            store.errorMessage ?? L10n.t("tip.products.unavailable"),
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)
                        .font(.subheadline)
                        Text(L10n.t("tip.products.unavailable.hint"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "StoreKit: asked %d, got %d",
                                      store.lastRequestedIDs.count, max(store.lastReturnedCount, 0)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if !store.lastLoadError.isEmpty {
                            Text(store.lastLoadError)
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                        Button(L10n.t("Retry")) {
                            Task { await store.loadProducts() }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 4)
                } else {
                    ForEach(store.products, id: \.id) { product in
                        tipRow(product)
                    }
                }
            }

            Section {
                Button(L10n.t("Restore Purchases")) {
                    Task { await store.restore() }
                }
                .foregroundStyle(.blue)
                Text(L10n.t("To restore on a new device, tap Restore Purchases."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let error = store.errorMessage, !store.products.isEmpty {
                Section {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
        }
        .navigationTitle(L10n.t("Support the Author"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadProducts() }
        .sheet(isPresented: $showThankYou) {
            ThankYouView(product: store.thankYouProduct, badge: store.badgeProductID)
        }
        .onChange(of: store.thankYouProduct) { _, new in
            if new != nil { showThankYou = true }
        }
    }

    private func tipRow(_ product: Product) -> some View {
        HStack {
            TipArtwork(tip: TipProductID(rawValue: product.id), size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(product.displayName).fontWeight(.medium)
                Text(product.description).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let tip = TipProductID(rawValue: product.id), adFree.ownedTips?.contains(tip) == true {
                Text(L10n.t("Purchased"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button(product.displayPrice) {
                    Task { await store.purchase(product) }
                }
                .accessibilityIdentifier("tip-price-\(product.id)")
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!adFree.isLoaded || store.isPurchasing)
            }
        }
        .padding(.vertical, 2)
    }
}

struct ThankYouView: View {
    let product: Product?
    let badge: TipProductID?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 24) {
            TipArtwork(tip: product.flatMap { TipProductID(rawValue: $0.id) } ?? badge, size: 88)
            Text(L10n.t("Huge Thank You!")).font(.largeTitle.bold())
            if let p = product { Text(p.displayName).foregroundStyle(.secondary) }
            Text(L10n.t("Your support helps develop the app."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Label(L10n.t("Ads removed!"), systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .fontWeight(.semibold)
            Button(L10n.t("Done")) { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

struct TipArtwork: View {
    let tip: TipProductID?
    let size: CGFloat

    var body: some View {
        Group {
            if let tip {
                Image(tip.artworkName)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: size * 0.21))
            } else {
                Image(systemName: "heart.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension TipProductID {
    var artworkName: String {
        switch self {
        case .small: "TipSmall"
        case .medium: "TipMedium"
        case .large: "TipLarge"
        case .huge: "TipHuge"
        }
    }
}

#Preview {
    NavigationStack {
        TipJarView(store: TipStore())
    }
}
