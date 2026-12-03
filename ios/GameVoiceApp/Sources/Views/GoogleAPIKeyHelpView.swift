import SwiftUI

/// Short guide for creating a Google Cloud TTS API key (opens links in Safari).
struct GoogleAPIKeyHelpView: View {
    static let consoleURL = URL(string: "https://console.cloud.google.com/")!
    static let pricingURL = URL(string: "https://cloud.google.com/text-to-speech/pricing")!

    var body: some View {
        List {
            Section {
                Text(L10n.t("google.api_key.help.intro"))
                    .font(.body)
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("google-api-key-help-intro")
            }

            Section {
                numberedStep(1, key: "google.api_key.help.step1")
                numberedStep(2, key: "google.api_key.help.step2")
                numberedStep(3, key: "google.api_key.help.step3")
                numberedStep(4, key: "google.api_key.help.step4")
                numberedStep(5, key: "google.api_key.help.step5")
                numberedStep(6, key: "google.api_key.help.step6")
            }

            Section {
                Text(L10n.t("google.api_key.help.billing_note"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Link(destination: Self.consoleURL) {
                    Label(L10n.t("Open Google Cloud Console"), systemImage: "safari")
                }
                .accessibilityIdentifier("google-console-link")

                Link(destination: Self.pricingURL) {
                    Label(L10n.t("View Google Cloud TTS pricing"), systemImage: "safari")
                }
                .accessibilityIdentifier("google-pricing-link")
            }
        }
        .navigationTitle(L10n.t("How to get a Google API key"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("google-api-key-help-screen")
    }

    private func numberedStep(_ n: Int, key: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n).")
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)
            Text(L10n.t(key))
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        GoogleAPIKeyHelpView()
    }
}
