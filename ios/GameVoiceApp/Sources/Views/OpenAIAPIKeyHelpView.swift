import GameVoiceCore
import SwiftUI

struct OpenAIAPIKeyHelpView: View {
    private static let keysURL = URL(string: "https://platform.openai.com/api-keys")!
    private static let billingURL = URL(string: "https://platform.openai.com/settings/organization/billing/overview")!
    private static let creditsURL = URL(string: "https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions")!
    private static let pricingURL = URL(string: "https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini#pricing")!

    var body: some View {
        List {
            Section(L10n.t("openai.help.setup")) {
                step(1, "openai.help.sign_in")
                step(2, "openai.help.fund")
                step(3, "openai.help.create_key")
                step(4, "openai.help.connect")
                Link(L10n.t("openai.help.open_keys"), destination: Self.keysURL)
                Link(L10n.t("openai.help.open_billing"), destination: Self.billingURL)
            }

            Section(L10n.t("openai.help.credits")) {
                Text(L10n.t("openai.help.subscription"))
                Link(L10n.t("openai.help.credits_details"), destination: Self.creditsURL)
            }

            Section(L10n.t("openai.help.cost")) {
                Text(OpenAIRealtimeTTSProvider.model)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
                Text(L10n.t("openai.help.audio_rate"))
                Text(L10n.t("openai.help.example"))
                Link(L10n.t("openai.help.open_pricing"), destination: Self.pricingURL)
            }
        }
        .navigationTitle(L10n.t("openai.get_key"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("openai-api-key-help-screen")
    }

    private func step(_ number: Int, _ key: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number).")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(L10n.t(key))
        }
        .accessibilityElement(children: .combine)
    }
}
