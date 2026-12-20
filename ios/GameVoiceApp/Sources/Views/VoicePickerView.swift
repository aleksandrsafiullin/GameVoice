import SwiftUI
import AVFoundation
import GameVoiceCore

// MARK: - Full-screen voice picker locked to the global Settings provider

struct VoicePickerView: View {
    @EnvironmentObject var vm: AppViewModel
    let selectedID: String
    let onSelect: (CatalogVoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var voices: [CatalogVoice] = []
    @State private var filter: VoiceCatalogSort.GenderFilter = .all
    @State private var previewingID: String? = nil
    @State private var isLoading = false
    @State private var loadError: String? = nil
    @State private var previewError: String? = nil
    @State private var showDownloadHelp = false

    /// Always the global Settings provider — no in-picker switch.
    private var providerID: TTSProviderID { vm.settings.selectedProviderID }

    var body: some View {
        List {
            if providerID == .apple {
                Section {
                    Button(L10n.t("Download More Voices")) {
                        showDownloadHelp = true
                    }
                }
            }

            if providerID != .openAI {
                Section {
                    // Plain All / Male / Female — no title label (avoids truncation).
                    Picker(selection: $filter) {
                        Text(L10n.t("All")).tag(VoiceCatalogSort.GenderFilter.all)
                        Text(L10n.t("Male")).tag(VoiceCatalogSort.GenderFilter.male)
                        Text(L10n.t("Female")).tag(VoiceCatalogSort.GenderFilter.female)
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    .accessibilityIdentifier("voice-gender-filter")
                }
            }

            Section {
                if let previewError, providerID == .openAI {
                    Text(previewError).foregroundStyle(.red).font(.caption)
                }
                if isLoading {
                    HStack {
                        ProgressView()
                        Text(L10n.t("Loading voices…"))
                            .foregroundStyle(.secondary)
                    }
                } else if let loadError {
                    Text(loadError)
                        .foregroundStyle(.red)
                        .font(.caption)
                } else if displayedVoices.isEmpty {
                    Text(L10n.t("Voice not installed"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(displayedVoices, id: \.identifier) { voice in
                        voiceRow(voice)
                    }
                }
            }
        }
        .navigationTitle(L10n.t("Select Voice"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.t("Done")) { dismiss() }
            }
        }
        .onAppear { Task { await refreshVoices() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshVoices() } }
        }
        .onChange(of: vm.settings.subtitleLanguage) { _, _ in
            Task { await refreshVoices() }
        }
        .onChange(of: vm.settings.selectedProviderID) { _, _ in
            Task { await refreshVoices() }
        }
        .alert(L10n.t("Download More Voices"), isPresented: $showDownloadHelp) {
            // No deep link to Accessibility > Read & Speak; UIApplication.openSettingsURLString
            // only opens this app's settings page, so we don't offer a misleading button.
            Button(L10n.t("OK"), role: .cancel) {}
        } message: {
            Text(String(format: L10n.t("Voice download path"), vm.settings.subtitleLanguage.displayName))
        }
    }

    private var displayedVoices: [CatalogVoice] {
        providerID == .openAI ? voices : VoiceCatalogSort.filter(voices, by: filter)
    }

    private func voiceRow(_ voice: CatalogVoice) -> some View {
        let isSelected = voice.identifier == selectedID
        return HStack(spacing: 10) {
            Button {
                onSelect(voice)
                dismiss()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: genderIcon(voice.gender))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(voice.name)
                            .fontWeight(isSelected ? .semibold : .regular)
                        if providerID != .openAI {
                            Text(qualityBadge(voice.qualityRank))
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.15))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(voice.name)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("voice-option-\(voice.identifier)")

            Button(L10n.t("Preview")) {
                preview(voice)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(previewingID != nil)
            .accessibilityIdentifier("voice-preview-\(voice.identifier)")
        }
    }

    private func qualityBadge(_ rank: Int) -> String {
        switch rank {
        case 4: return L10n.t("Premium")
        case 3: return L10n.t("Enhanced")
        case 2: return L10n.t("WaveNet")
        default: return L10n.t("Standard")
        }
    }

    private func genderIcon(_ g: VoiceGender) -> String {
        switch g {
        case .female: return "figure.stand.dress"
        case .male: return "figure.stand"
        case .unspecified: return "person"
        }
    }

    private func refreshVoices() async {
        isLoading = true
        loadError = nil
        let pid = providerID
        let lang = vm.languageCode(for: pid, lang: vm.settings.subtitleLanguage)
        do {
            let list = try await vm.catalog(for: pid).voices(languageCode: lang)
            // Enforce global provider — never mix Apple into a Google picker.
            voices = list.filter { $0.providerID == pid.rawValue }
        } catch {
            loadError = error.localizedDescription
            voices = []
        }
        isLoading = false
    }

    private func preview(_ voice: CatalogVoice) {
        previewingID = voice.identifier
        previewError = nil
        Task {
            do {
                let data: Data
                switch voice.providerID {
                case "apple":
                    let p = AppleTTSProvider()
                    p.speakingRateMultiplier = vm.settings.appleSpeakingRate
                    guard p.selectVoice(identifier: voice.identifier) else {
                        previewingID = nil
                        return
                    }
                    data = try await p.synthesize(text: voice.name)
                case "google_cloud":
                    let p = GoogleCloudTTSProvider(
                        http: URLSessionHTTPClient(),
                        voiceName: voice.identifier,
                        languageCode: voice.languageCode
                    )
                    p.apiKey = try? vm.keychain.get(.googleAPIKey)
                    data = try await p.synthesize(text: voice.name)
                case TTSProviderID.openAI.rawValue:
                    let provider = vm.makeOpenAIProvider(voice: OpenAIRealtimeVoice(rawValue: voice.identifier) ?? .marin)
                    data = try await provider.synthesize(text: L10n.t("Test audio phrase"))
                default:
                    previewingID = nil
                    return
                }
                let rate = voice.providerID == TTSProviderID.openAI.rawValue ? vm.settings.openAISpeakingRate : 1.0
                try await AudioSessionManager.shared.play(data: data, rate: rate)
            } catch {
                await MainActor.run {
                    let detail = speechErrorDescription(error)
                    vm.statsTracker.record(PipelineEvent(
                        kind: .error, text: voice.name,
                        detail: "Preview failed: \(detail)"
                    ))
                    vm.statusMessage = String(format: L10n.t("TTS Error: %@"),
                                              detail)
                    if voice.providerID == TTSProviderID.openAI.rawValue { previewError = detail }
                }
            }
            previewingID = nil
        }
    }

}

// MARK: - Pure helpers (unit-tested)

enum VoicePickerPolicy {
    /// Character picker is always locked to the global Settings provider.
    static func pickerProvider(settingsProvider: TTSProviderID) -> TTSProviderID {
        settingsProvider
    }

    /// Gender filter segment titles — short, no "Voice gender:" prefix.
    static let genderFilterTitles = ["All", "Male", "Female"]
}
