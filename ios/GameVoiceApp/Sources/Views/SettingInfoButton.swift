import SwiftUI

/// Shared (i) button + sheet for Settings rows.
/// Keys are plain `String` resolved via `L10n.t` against the pinned `.lproj`
/// (not `LocalizedStringKey` / catalog lookup that ignores in-app language).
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
                .accessibilityLabel(Text(L10n.t(titleKey)))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.t(bodyKey))
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                }
                .navigationTitle(L10n.t(titleKey))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(L10n.t("Done")) { show = false }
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
            Text(L10n.t(labelKey))
            SettingInfoButton(titleKey: infoTitleKey, bodyKey: infoBodyKey)
        }
    }
}
