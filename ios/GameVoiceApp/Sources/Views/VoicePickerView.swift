import SwiftUI
import AVFoundation
import GameVoiceCore

// MARK: - Unified full-screen voice picker (Apple / Google / Azure)

struct VoicePickerView: View {
    @EnvironmentObject var vm: AppViewModel
    let selectedID: String
    let initialProviderID: String
    let onSelect: (CatalogVoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var providerID: String
    @State private var voices: [CatalogVoice] = []
    @State private var filter: VoiceCatalogSort.GenderFilter = .all
    @State private var previewingID: String? = nil
    @State private var isLoading = false
    @State private var loadError: String? = nil
    @State private var showDownloadHelp = false

    init(selectedID: String, initialProviderID: String, onSelect: @escaping (CatalogVoice) -> Void) {
        self.selectedID = selectedID
        self.initialProviderID = initialProviderID
        self.onSelect = onSelect
        _providerID = State(initialValue: initialProviderID)
    }

    private var usableProviders: [TTSProviderID] {
        vm.configuredProviderIDs()
    }

    var body: some View {
        List {
            if usableProviders.count > 1 {
                Section {
                    Picker(String(localized: "Provider"), selection: $providerID) {
                        ForEach(usableProviders, id: \.rawValue) { id in
                            Text(providerLabel(id)).tag(id.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
            }

            if providerID == "apple" {
                Section {
                    Button(String(localized: "Download More Voices")) {
                        showDownloadHelp = true
                    }
                }
            }

            Section {
                Picker(String(localized: "Voice filter"), selection: $filter) {
                    Text(String(localized: "Voice filter: All")).tag(VoiceCatalogSort.GenderFilter.all)
                    Text(String(localized: "Voice gender: Male")).tag(VoiceCatalogSort.GenderFilter.male)
                    Text(String(localized: "Voice gender: Female")).tag(VoiceCatalogSort.GenderFilter.female)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            Section {
                if isLoading {
                    HStack {
                        ProgressView()
                        Text(String(localized: "Loading voices…"))
                            .foregroundStyle(.secondary)
                    }
                } else if let loadError {
                    Text(loadError)
                        .foregroundStyle(.red)
                        .font(.caption)
                } else if displayedVoices.isEmpty {
                    Text(String(localized: "Voice not installed"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(displayedVoices, id: \.identifier) { voice in
                        voiceRow(voice)
                    }
                }
            }
        }
        .navigationTitle(String(localized: "Select Voice"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Done")) { dismiss() }
            }
        }
        .onAppear { Task { await refreshVoices() } }
        .onChange(of: providerID) { _, _ in Task { await refreshVoices() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshVoices() } }
        }
        .onChange(of: vm.settings.subtitleLanguage) { _, _ in
            Task { await refreshVoices() }
        }
        .alert(String(localized: "Download More Voices"), isPresented: $showDownloadHelp) {
            Button(String(localized: "Open Settings")) { openSettings() }
            Button(String(localized: "Done"), role: .cancel) {}
        } message: {
            Text(String(format: NSLocalizedString(
                "Voice download path", bundle: .main, comment: ""
            ), vm.settings.subtitleLanguage.displayName))
        }
    }

    private var displayedVoices: [CatalogVoice] {
        VoiceCatalogSort.filter(voices, by: filter)
    }

    private func voiceRow(_ voice: CatalogVoice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: genderIcon(voice.gender))
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(voice.name)
                    .fontWeight(voice.identifier == selectedID ? .semibold : .regular)
                Text(qualityBadge(voice.qualityRank))
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            Spacer()
            Button(String(localized: "Preview")) {
                preview(voice)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(previewingID == voice.identifier)

            if voice.identifier == selectedID {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect(voice)
            dismiss()
        }
    }

    private func qualityBadge(_ rank: Int) -> String {
        switch rank {
        case 4: return String(localized: "Premium")
        case 3: return String(localized: "Enhanced")
        case 2: return String(localized: "WaveNet")
        default: return String(localized: "Standard")
        }
    }

    private func genderIcon(_ g: VoiceGender) -> String {
        switch g {
        case .female: return "figure.stand.dress"
        case .male: return "figure.stand"
        case .unspecified: return "person"
        }
    }

    private func providerLabel(_ id: TTSProviderID) -> String {
        switch id {
        case .apple: return "Apple"
        case .googleCloud: return "Google"
        case .azureNeural: return "Azure"
        }
    }

    private func refreshVoices() async {
        isLoading = true
        loadError = nil
        guard let pid = TTSProviderID(rawValue: providerID) else {
            isLoading = false
            return
        }
        let lang = vm.languageCode(for: pid, lang: vm.settings.subtitleLanguage)
        do {
            let list = try await vm.catalog(for: pid).voices(languageCode: lang)
            voices = list
        } catch {
            loadError = error.localizedDescription
            voices = []
        }
        isLoading = false
    }

    private func preview(_ voice: CatalogVoice) {
        previewingID = voice.identifier
        Task {
            do {
                let data: Data
                switch voice.providerID {
                case "apple":
                    let p = AppleTTSProvider()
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
                case "azure_neural":
                    let p = AzureNeuralTTSProvider(
                        http: URLSessionHTTPClient(),
                        region: vm.settings.azureRegion,
                        voiceName: voice.identifier,
                        languageCode: voice.languageCode
                    )
                    p.subscriptionKey = try? vm.keychain.get(.azureAPIKey)
                    data = try await p.synthesize(text: voice.name)
                default:
                    previewingID = nil
                    return
                }
                try await AudioSessionManager.shared.play(data: data)
            } catch {
                await MainActor.run {
                    vm.statsTracker.record(PipelineEvent(
                        kind: .error, text: voice.name,
                        detail: "Preview failed: \(error.localizedDescription)"
                    ))
                    vm.statusMessage = String(format: NSLocalizedString("TTS Error: %@", bundle: .main, comment: ""),
                                              error.localizedDescription)
                }
            }
            previewingID = nil
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
