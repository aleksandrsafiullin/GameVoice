import SwiftUI
import StoreKit

struct TipJarView: View {
    @StateObject private var store = TipStore()
    @State private var showThankYou = false

    var body: some View {
        List {
            if let badge = store.badgeEmoji {
                Section {
                    HStack {
                        Text(badge).font(.largeTitle)
                        VStack(alignment: .leading) {
                            Text(String(localized: "Спасибо за поддержку!"))
                                .fontWeight(.semibold)
                            Text(String(localized: "Вы получили значок \(badge)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section(String(localized: "Поддержать разработчика")) {
                if store.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if store.products.isEmpty {
                    Text(store.errorMessage ?? String(localized: "Загрузка продуктов..."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.products, id: \.id) { product in
                        tipRow(product)
                    }
                }
            }

            Section {
                Button(String(localized: "Восстановить покупки")) {
                    Task { await store.restore() }
                }
                .foregroundStyle(.blue)
            }

            if let error = store.errorMessage {
                Section {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
        }
        .navigationTitle(String(localized: "Поддержать автора"))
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
            Text(TipProductID(rawValue: product.id)?.badgeEmoji ?? "💙")
                .font(.title2)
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
            Text(String(localized: "Огромное спасибо!")).font(.largeTitle.bold())
            if let p = product {
                Text(p.displayName).foregroundStyle(.secondary)
            }
            Text(String(localized: "Ваша поддержка помогает развивать приложение."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(String(localized: "Готово"), action: dismiss.callAsFunction)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}

#Preview {
    NavigationStack { TipJarView() }
}
