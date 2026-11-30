import SwiftUI

/// Shared (i) button + sheet for Settings rows.
struct SettingInfoButton: View {
    let titleKey: LocalizedStringKey
    let bodyKey: LocalizedStringKey

    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(titleKey))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(bodyKey)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding()
                }
                .navigationTitle(Text(titleKey))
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
    let labelKey: LocalizedStringKey
    let infoTitleKey: LocalizedStringKey
    let infoBodyKey: LocalizedStringKey

    var body: some View {
        HStack(spacing: 6) {
            Text(labelKey)
            SettingInfoButton(titleKey: infoTitleKey, bodyKey: infoBodyKey)
        }
    }
}
