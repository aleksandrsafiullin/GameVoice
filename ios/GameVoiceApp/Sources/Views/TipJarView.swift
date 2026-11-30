import SwiftUI
import StoreKit

struct TipJarView: View {
    @EnvironmentObject var vm: AppViewModel
    @ObservedObject private var adFree = AdFreeEntitlement.shared
    @State private var showThankYou = false

    private var store: TipStore { vm.tipStore }

    var body: some View {
        List {
            if let badge = store.badgeEmoji {
                Section {
                    HStack {
                        Text(badge).font(.largeTitle)
                        VStack(alignment: .leading) {
                            Text(String(localized: "Thank you for your support!"))
                                .fontWeight(.semibold)
                            Text(String(format: NSLocalizedString("You got the %@ badge", bundle: .main, comment: ""), badge))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section(String(localized: "Support the Developer")) {
                if adFree.isAdFree {
                    Label(String(localized: "Ad-free"), systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .fontWeight(.semibold)
                } else {
                    Text(String(localized: "Any tip removes ads forever."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if store.isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                        Text(String(localized: "Loading products\u{2026}"))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else if store.products.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(
                            store.errorMessage ?? String(localized: "tip.products.unavailable"),
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)
                        .font(.subheadline)
                        Text(String(localized: "tip.products.unavailable.hint"))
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
                        Button(String(localized: "Retry")) {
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
                Button(String(localized: "Restore Purchases")) {
                    Task { await store.restore() }
                }
                .foregroundStyle(.blue)
                Text(String(localized: "To restore on a new device, tap Restore Purchases."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let error = store.errorMessage, !store.products.isEmpty {
                Section {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
        }
        .navigationTitle(String(localized: "Support the Author"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadProducts() }
        .sheet(isPresented: $showThankYou) {
            ThankYouView(product: store.thankYouProduct, badge: store.badgeEmoji)
        }
        .onChange(of: store.thankYouProduct) { _, new in
            if new != nil { showThankYou = true }
        }
    }

    private func tipRow(_ product: Product) -> some View {
        HStack {
            Text(TipProductID(rawValue: product.id)?.badgeEmoji ?? "💙").font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(product.displayName).fontWeight(.medium)
                Text(product.description).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(product.displayPrice) {
                Task { await store.purchase(product) }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }
}

struct ThankYouView: View {
    let product: Product?
    let badge: String?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 24) {
            Text(badge ?? "💙").font(.system(size: 72))
            Text(String(localized: "Huge Thank You!")).font(.largeTitle.bold())
            if let p = product { Text(p.displayName).foregroundStyle(.secondary) }
            Text(String(localized: "Your support helps develop the app."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Label(String(localized: "Ads removed!"), systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .fontWeight(.semibold)
            Button(String(localized: "Done")) { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

#Preview {
    NavigationStack {
        TipJarView()
            .environmentObject(AppViewModel())
    }
}
