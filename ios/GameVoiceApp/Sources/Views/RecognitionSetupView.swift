import SwiftUI
import GameVoiceCore

struct RecognitionSetupView: View {
    @EnvironmentObject private var vm: AppViewModel
    @EnvironmentObject private var languageStore: AppLanguageStore
    @Environment(\.openURL) private var openURL
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var languages: [SubtitleLanguage] = []
    @State private var voices: [CatalogVoice] = []
    @State private var selectedVoice: CatalogVoice?
    @State private var voiceUnavailable = false
    let step: RecognitionSetupStep

    var body: some View {
        let compact = verticalSizeClass == .compact && !textSize.isAccessibilitySize
        ScrollView {
            let layout = compact ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                                 : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                if step == .camera {
                    cameraAccess
                } else {
                    introduction.frame(maxWidth: .infinity, alignment: .leading)
                    choices.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: compact ? 880 : 540, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, compact ? 10 : 16)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            if step == .voice, let selectedVoice {
                let footer = compact ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 10))
                footer {
                    Text(L10n.t(voiceUnavailable ? "Voice not installed" : "setup.autoStart"))
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                    SetupAction(title: "setup.start", icon: "play.fill", id: "setup-start") {
                        voiceUnavailable = !vm.finishSetup(voice: selectedVoice, availableVoices: voices)
                    }
                    .disabled(!vm.speechReady)
                    .frame(maxWidth: compact ? 290 : .infinity)
                }
                .frame(maxWidth: compact ? 880 : 540)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .onChange(of: selectedVoice) { _, _ in voiceUnavailable = false }
        .onAppear {
            if step == .subtitleLanguage { languages = vm.availableSubtitleLanguages }
        }
    }

    @ViewBuilder private var introduction: some View {
        switch step {
        case .interfaceLanguage: heading("globe", "Interface language", "setup.intro")
        case .subtitleLanguage: heading("captions.bubble", "Subtitle Language", "setup.subtitleHelp")
        case .voice: heading("waveform", "setup.voice", "setup.voiceHelp")
        default: EmptyView()
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch step {
            case .interfaceLanguage:
                ForEach(AppUILanguage.allCases.filter { $0 != .system }) { language in
                    choice(language.endonym, id: "setup-ui-\(language.rawValue)") {
                        languageStore.selection = language
                        vm.setSetupStep(.subtitleLanguage)
                    }
                }
            case .subtitleLanguage:
                if languages.isEmpty {
                    Text(L10n.t("setup.noLanguages"))
                    Button(L10n.t("Retry")) { languages = vm.availableSubtitleLanguages }
                }
                ForEach(languages) { language in
                    choice(language.displayName, id: "setup-ocr-\(language.rawValue)") {
                        vm.chooseSubtitleLanguage(language)
                    }
                }
            case .voice:
                SetupVoicePicker(voices: $voices, selected: $selectedVoice)
            default:
                EmptyView()
            }
        }
    }

    private func heading(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.largeTitle.weight(.medium))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(L10n.t(title))
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
            Text(L10n.t(detail)).foregroundStyle(.primary.opacity(0.76))
        }
    }

    private func choice(_ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label).font(.headline).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .frame(minHeight: 48)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var cameraAccess: some View {
        switch vm.cameraState {
        case .waiting:
            heading("camera", "setup.camera", "setup.cameraHelp")
            SetupAction(title: "setup.allowCamera", icon: "camera.fill", id: "setup-allow-camera") {
                vm.refreshCamera(requestAccess: true)
            }
        case .authorized:
            heading("camera", "setup.cameraGranted", "setup.cameraGrantedHelp")
            SetupAction(title: "setup.openCamera", icon: "camera.fill", id: "setup-open-camera") {
                vm.refreshCamera(requestAccess: true)
            }
        case .starting, .ready:
            ProgressView(L10n.t("setup.openingCamera"))
                .frame(maxWidth: .infinity).padding(.top, 32)
        case .denied:
            heading("camera", "Camera access denied", "setup.cameraDenied")
            SetupAction(title: "Open Settings", icon: "gearshape", id: "setup-camera-settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case .restricted:
            heading("camera", "Camera access denied", "setup.cameraRestricted")
            SetupAction(title: "Retry", icon: "arrow.clockwise", id: "setup-camera-retry") {
                vm.refreshCamera()
            }
        case .failed:
            heading("camera", "Camera failed to start", "setup.cameraFailed")
            SetupAction(title: "Retry", icon: "arrow.clockwise", id: "setup-camera-retry") {
                vm.refreshCamera(requestAccess: true)
            }
        }
    }
}

struct SetupAction: View {
    let title: String
    let icon: String
    let id: String
    var controlSize: ControlSize = .large
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(L10n.t(title), systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(controlSize)
        .accessibilityIdentifier(id)
    }
}

private struct SetupVoicePicker: View {
    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Binding var voices: [CatalogVoice]
    @Binding var selected: CatalogVoice?
    @State private var loading = true
    @State private var previewTask: Task<Void, Never>?
    @State private var previewID: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(vm.settings.subtitleLanguage.displayName, systemImage: "captions.bubble")
                .font(.subheadline.weight(.semibold))
            if loading {
                ProgressView(L10n.t("Loading voices…"))
            } else if voices.isEmpty {
                Text(L10n.t("Voice not installed")).font(.headline)
                Text(L10n.format("Voice download path", vm.settings.subtitleLanguage.displayName))
                Button(L10n.t("Retry")) { Task { await loadVoices() } }
            } else {
                if let error { Text(error).foregroundStyle(.red) }
                ForEach(voices, id: \.identifier) { voice in voiceRow(voice) }
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await loadVoices() }
            else { stopPreview() }
        }
        .onDisappear { stopPreview() }
    }

    private func voiceRow(_ voice: CatalogVoice) -> some View {
        let isSelected = selected == voice
        let isApple = voice.providerID == "apple"
        let tier = voice.qualityRank == 4 ? "Premium" : voice.qualityRank == 3 ? "Enhanced" : "Standard"
        return HStack(spacing: 6) {
            Button {
                stopPreview()
                selected = voice
                error = nil
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(voice.name).font(.headline)
                        Text(isApple ? "Apple · \(voice.languageCode) · \(L10n.t(tier))" : L10n.t("setup.keepVoice"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("setup-voice-\(voice.identifier)")
            .accessibilityLabel(voice.name)
            .accessibilityValue(isApple ? "\(voice.languageCode), \(L10n.t(tier))" : L10n.t("setup.keepVoice"))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if isApple {
                Button {
                    if previewID == voice.identifier { stopPreview() }
                    else { preview(voice) }
                } label: {
                    Image(systemName: previewID == voice.identifier ? "stop.circle.fill" : "speaker.wave.2.fill")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("\(L10n.t(previewID == voice.identifier ? "Stop" : "Preview")) \(voice.name)")
                .accessibilityIdentifier("setup-preview-\(voice.identifier)")
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func loadVoices() async {
        let language = vm.settings.subtitleLanguage.avSpeechLanguage
        let installed = (try? await vm.makeAppleCatalog().voices(languageCode: language)) ?? []
        guard !Task.isCancelled else { return }
        var options = SetupVoiceOrder.ranked(installed, language: language)
        let saved = vm.voiceMapping.narrator
        if let provider = TTSProviderID(rawValue: saved.providerID), provider != .apple,
           vm.configuredProviderIDs().contains(provider),
           provider == .openAI || VoiceCatalogSort.matchesLanguage(saved.languageCode, vm.settings.subtitleLanguage.googleLanguageCode) {
            options.insert(CatalogVoice(providerID: saved.providerID, identifier: saved.voiceID,
                                        name: saved.displayName, languageCode: saved.languageCode,
                                        qualityRank: saved.qualityRank, gender: saved.gender), at: 0)
        }
        let preferred = selected?.identifier ?? saved.voiceID
        if let index = options.firstIndex(where: { $0.identifier == preferred }) {
            let chosen = options.remove(at: index)
            options.insert(chosen, at: 0)
        }
        voices = options
        selected = options.first
        loading = false
    }

    private func stopPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewID = nil
    }

    private func preview(_ voice: CatalogVoice) {
        stopPreview()
        selected = voice
        previewID = voice.identifier
        error = nil
        previewTask = Task {
            let provider = AppleTTSProvider()
            provider.speakingRateMultiplier = vm.settings.appleSpeakingRate
            do {
                guard provider.selectVoice(identifier: voice.identifier) else { throw TTSError.unsupportedLanguage }
                let data = try await provider.synthesize(text: vm.settings.subtitleLanguage.sampleLine)
                try Task.checkCancellation()
                try await AudioSessionManager.shared.play(data: data)
            } catch {
                if !Task.isCancelled { self.error = L10n.t("setup.previewFailed") }
            }
            if !Task.isCancelled { previewID = nil }
        }
    }
}
