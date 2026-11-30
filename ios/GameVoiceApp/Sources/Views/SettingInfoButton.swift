import SwiftUI

/// Shared (i) button + sheet for Settings rows.
/// Keys are plain `String` resolved via `String(localized:)` so they hit the
/// bundled `Localizable.strings` table (not a LocalizedStringKey that only
/// participates in compile-time String Catalog extraction).
struct SettingInfoButton: View {
    let titleKey: String
    let bodyKey: String

    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(String(localized: String.LocalizationValue(titleKey))))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(String(localized: String.LocalizationValue(bodyKey)))
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                }
                .navigationTitle(String(localized: String.LocalizationValue(titleKey)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(String(localized: "Done")) { show = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// Convenience: label + trailing info button.
struct SettingLabelWithInfo: View {
    let labelKey: String
    let infoTitleKey: String
    let infoBodyKey: String

    var body: some View {
        HStack(spacing: 6) {
            Text(String(localized: String.LocalizationValue(labelKey)))
            SettingInfoButton(titleKey: infoTitleKey, bodyKey: infoBodyKey)
        }
    }
}
