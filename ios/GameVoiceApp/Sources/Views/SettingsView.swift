import SwiftUI
import AVFoundation
import GameVoiceCore

// MARK: - Format helpers (avoid Cyrillic literals in view code)

private func fmtMs(_ v: Double) -> String {
    String(format: NSLocalizedString("%d ms", bundle: .main, comment: ""), Int(v))
}
private func fmtSec(_ v: Double) -> String {
    String(format: NSLocalizedString("%.0f s", bundle: .main, comment: ""), v)
}
private func fmtKB(_ bytes: Int, _ maxKB: Int) -> String {
    String(format: NSLocalizedString("%d KB / %d KB", bundle: .main, comment: ""), bytes / 1024, maxKB)
}

struct SettingsView: View {
    @EnvironmentObject var vm: AppViewModel
    @Environment(\.dismiss) var dismiss

    @State private var googleKeyInput: String = ""
    @State private var azureKeyInput: String = ""
    @State private var showGoogleKey = false
    @State private var showAzureKey = false
    @State private var testResult: String = ""
    @State private var isTesting = false
    @State private var catalogVoices: [CatalogVoice] = []
    @State private var catalogLoading = false

    var body: some View {
        NavigationStack {
            Form {
                providerSection
                languageSection
                characterVoicesNavigationSection
                ocrSection
                stabilizerSection
                queueSection
                audioSection
                cacheSection
                demoSection
                tipJarSection
            }
            .navigationTitle(String(localized: "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "Done")) {
                        vm.saveSettings()
                        dismiss()
                    }
                }
            }
            .onAppear {
                loadKeys()
                Task { await reloadCatalogVoices() }
            }
            .onChange(of: vm.settings.selectedProviderID) { _, _ in
                Task { await reloadCatalogVoices() }
            }
            .onChange(of: vm.settings.subtitleLanguage) { _, _ in
                Task {
                    await vm.reassignVoicesForCurrentLanguage()
                    await reloadCatalogVoices()
                }
            }
        }
    }

    // MARK: - Provider section

    private var providerSection: some View {
        Section(String(localized: "TTS Provider")) {
            Picker(String(localized: "Provider"), selection: $vm.settings.selectedProviderID) {
                Text("Apple (built-in)").tag(TTSProviderID.apple)
                Text("Google Cloud TTS").tag(TTSProviderID.googleCloud)
                Text("Azure Neural TTS").tag(TTSProviderID.azureNeural)
            }

            if vm.settings.selectedProviderID == .googleCloud {
                googleKeyField
                globalVoicePicker(
                    selection: $vm.settings.googleVoiceID,
                    voices: catalogVoices
                )
                HStack {
                    Text(String(localized: "Speaking Rate"))
                    Slider(value: $vm.settings.googleSpeakingRate, in: 0.5...2.0, step: 0.05)
                    Text(String(format: NSLocalizedString("%.2fx", bundle: .main, comment: ""),
                                vm.settings.googleSpeakingRate))
                        .monospacedDigit()
                }
            }

            if vm.settings.selectedProviderID == .azureNeural {
                azureKeyField
                TextField(String(localized: "Region placeholder"), text: $vm.settings.azureRegion)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                globalVoicePicker(
                    selection: $vm.settings.azureVoiceID,
                    voices: catalogVoices
                )
            }

            testButton
        }
    }

    private func globalVoicePicker(selection: Binding<String>, voices: [CatalogVoice]) -> some View {
        Group {
            if catalogLoading {
                HStack {
                    ProgressView()
                    Text(String(localized: "Loading voices…"))
                        .foregroundStyle(.secondary)
                }
            } else if voices.isEmpty {
                Text(String(localized: "Voice not installed"))
                    .foregroundStyle(.secondary)
            } else {
                Picker(String(localized: "Voice"), selection: selection) {
                    ForEach(voices, id: \.identifier) { v in
                        Text(v.name).tag(v.identifier)
                    }
                }
                .onChange(of: selection.wrappedValue) { _, _ in
                    vm.applyAPIKeys()
                    vm.rebuildVoiceProviders()
                }
            }
            NavigationLink {
                VoicePickerView(
                    selectedID: selection.wrappedValue,
                    initialProviderID: vm.settings.selectedProviderID.rawValue,
                    onSelect: { voice in
                        selection.wrappedValue = voice.identifier
                        vm.applyAPIKeys()
                        vm.rebuildVoiceProviders()
                    }
                )
            } label: {
                Text(String(localized: "Select Voice"))
            }
        }
    }

    private var googleKeyField: some View {
        HStack {
            Text("API Key")
            Spacer()
            if showGoogleKey {
                TextField(String(localized: "Enter key"), text: $googleKeyInput)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { saveGoogleKey() }
            } else {
                SecureField(String(localized: "Enter key"), text: $googleKeyInput)
                    .multilineTextAlignment(.trailing)
                    .onSubmit { saveGoogleKey() }
            }
            Button { showGoogleKey.toggle() } label: {
                Image(systemName: showGoogleKey ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: googleKeyInput) { _, _ in saveGoogleKey() }
    }

    private var azureKeyField: some View {
        HStack {
            Text(String(localized: "Subscription Key"))
            Spacer()
            if showAzureKey {
                TextField(String(localized: "Enter key"), text: $azureKeyInput)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { saveAzureKey() }
            } else {
                SecureField(String(localized: "Enter key"), text: $azureKeyInput)
                    .multilineTextAlignment(.trailing)
                    .onSubmit { saveAzureKey() }
            }
            Button { showAzureKey.toggle() } label: {
                Image(systemName: showAzureKey ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: azureKeyInput) { _, _ in saveAzureKey() }
    }

    private var testButton: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                runTestPhrase()
            } label: {
                HStack {
                    if isTesting { ProgressView().scaleEffect(0.8) }
                    Text(String(localized: "Test Phrase"))
                }
            }
            .disabled(isTesting)

            if !testResult.isEmpty {
                Text(testResult)
                    .font(.caption)
                    .foregroundStyle(testResult.hasPrefix("✓") ? .green : .red)
            }
        }
    }

    // MARK: - Language

    private var languageSection: some View {
        Section(String(localized: "Subtitle Language")) {
            Picker(String(localized: "Subtitle Language"), selection: $vm.settings.subtitleLanguage) {
                ForEach(SubtitleLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .pickerStyle(.menu)
        }
    }

    // MARK: - Character voices navigation

    private var characterVoicesNavigationSection: some View {
        Section {
            NavigationLink {
                CharacterVoicesView()
                    .environmentObject(vm)
            } label: {
                HStack {
                    Label(String(localized: "Character Voices"), systemImage: "person.2")
                    Spacer()
                    let count = vm.voiceMapping.allMappedNames.count
                    if count > 0 {
                        Text(String(format: NSLocalizedString("%d assigned", bundle: .main, comment: ""), count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !vm.voiceMapping.unknownSpeakers.isEmpty {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    // MARK: - OCR

    private var ocrSection: some View {
        Section(String(localized: "OCR")) {
            HStack {
                Text(String(localized: "Frame Rate (FPS)"))
                Spacer()
                Stepper("\(String(format: "%.0f", vm.settings.ocrFPS)) FPS",
                        value: $vm.settings.ocrFPS, in: 1...15, step: 1)
            }
        }
    }

    // MARK: - Stabilizer

    private var stabilizerSection: some View {
        Section(String(localized: "Stabilizer")) {
            LabeledContent(String(localized: "Settle Delay (ms)")) {
                Stepper(fmtMs(vm.settings.settleMs),
                        value: $vm.settings.settleMs, in: 0...2000, step: 50)
            }
            LabeledContent(String(localized: "Cooldown (ms)")) {
                Stepper(fmtMs(vm.settings.cooldownMs),
                        value: $vm.settings.cooldownMs, in: 0...2000, step: 50)
            }
            LabeledContent(String(localized: "Deduplication Window (s)")) {
                Stepper(fmtSec(vm.settings.textExpirySec),
                        value: $vm.settings.textExpirySec, in: 1...30, step: 1)
            }
            LabeledContent(String(localized: "Stability Frames")) {
                Stepper("\(vm.settings.stabilityCount)",
                        value: $vm.settings.stabilityCount, in: 1...5)
            }
        }
    }

    // MARK: - Queue

    private var queueSection: some View {
        Section(String(localized: "Speech Queue")) {
            Picker(String(localized: "Queue Mode"), selection: $vm.settings.dropPolicy) {
                Text("Natural (don't interrupt)").tag(DropPolicy.natural)
                Text("Fast (interrupt)").tag(DropPolicy.fast)
            }
            LabeledContent(String(localized: "Max Queue Size")) {
                Stepper("\(vm.settings.maxQueueSize)",
                        value: $vm.settings.maxQueueSize, in: 1...5)
            }
            LabeledContent(String(localized: "Max Queue Age (s)")) {
                Stepper(fmtSec(vm.settings.maxQueueAgeSec),
                        value: $vm.settings.maxQueueAgeSec, in: 1...10, step: 1)
            }
        }
    }

    // MARK: - Audio

    private var audioSection: some View {
        Section(String(localized: "Audio")) {
            HStack {
                Text(String(localized: "Choose Bluetooth Speaker"))
                Spacer()
                AudioRoutePickerButton()
                    .frame(width: 44, height: 32)
            }
        }
    }

    // MARK: - Cache

    private var cacheSection: some View {
        Section(String(localized: "Cache")) {
            LabeledContent(String(localized: "Cache Size")) {
                Text(fmtKB(vm.cache.sizeBytes, vm.settings.cacheMaxMB * 1024))
                    .foregroundStyle(.secondary)
            }
            Button(String(localized: "Clear Cache"), role: .destructive) {
                vm.cache.clear()
            }
        }
    }

    // MARK: - Demo + Debug

    private var demoSection: some View {
        Section(String(localized: "Demo Mode")) {
            Toggle(String(localized: "Demo Mode (no camera)"), isOn: $vm.settings.demoModeEnabled)
            if vm.settings.demoModeEnabled {
                Text(String(localized: "Demo mode description"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle("Debug Overlay", isOn: $vm.settings.showDebugOverlay)
            if vm.settings.showDebugOverlay {
                Text("Shows frames/OCR counters, raw text, stabilizer state, and Vision ROI rect on the camera view.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Tip jar

    private var tipJarSection: some View {
        Section {
            NavigationLink {
                TipJarView()
            } label: {
                HStack {
                    Label(String(localized: "Support the Author"), systemImage: "heart")
                    Spacer()
                    if vm.adFree.isAdFree {
                        Text(String(localized: "Ad-free"))
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if let badge = vm.tipStore.badgeEmoji {
                        Text(badge)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func loadKeys() {
        googleKeyInput = (try? vm.keychain.get(.googleAPIKey)) ?? ""
        azureKeyInput = (try? vm.keychain.get(.azureAPIKey)) ?? ""
    }

    private func saveGoogleKey() {
        guard !googleKeyInput.isEmpty else { return }
        vm.saveAPIKey(googleKeyInput, for: .googleAPIKey)
    }

    private func saveAzureKey() {
        guard !azureKeyInput.isEmpty else { return }
        vm.saveAPIKey(azureKeyInput, for: .azureAPIKey)
    }

    private func runTestPhrase() {
        isTesting = true
        testResult = ""
        Task {
            do {
                vm.applyAPIKeys()
                guard let provider = vm.activeTTSProvider else {
                    testResult = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                       NSLocalizedString("Provider not configured", bundle: .main, comment: ""))
                    isTesting = false
                    return
                }
                let phrase = NSLocalizedString("Test audio phrase", bundle: .main, comment: "")
                let data: Data
                do {
                    data = try await provider.synthesize(text: phrase)
                } catch {
                    let apple = AppleTTSProvider()
                    let lang = String(vm.settings.subtitleLanguage.avSpeechLanguage.prefix(2))
                    apple.selectedVoice = apple.bestVoice(language: lang)
                    vm.statsTracker.record(PipelineEvent(
                        kind: .error, text: phrase,
                        detail: "TTS fallback to Apple: \(error.localizedDescription)"
                    ))
                    data = try await apple.synthesize(text: phrase)
                    testResult = String(format: NSLocalizedString("Test OK: %d KB", bundle: .main, comment: ""),
                                        data.count / 1024) + " [Apple fallback]"
                    try await AudioSessionManager.shared.play(data: data)
                    isTesting = false
                    return
                }
                try await AudioSessionManager.shared.play(data: data)
                testResult = String(format: NSLocalizedString("Test OK: %d KB", bundle: .main, comment: ""),
                                    data.count / 1024)
            } catch {
                testResult = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                    error.localizedDescription)
            }
            isTesting = false
        }
    }

    private func reloadCatalogVoices() async {
        catalogLoading = true
        let pid = vm.settings.selectedProviderID
        guard pid != .apple else {
            catalogVoices = []
            catalogLoading = false
            return
        }
        let code = vm.languageCode(for: pid, lang: vm.settings.subtitleLanguage)
        catalogVoices = (try? await vm.catalog(for: pid).voices(languageCode: code)) ?? []
        // Ensure current selection is in the list; otherwise pick best male.
        let current = pid == .googleCloud ? vm.settings.googleVoiceID : vm.settings.azureVoiceID
        if !catalogVoices.contains(where: { $0.identifier == current }),
           let best = VoiceCatalogSort.best(in: catalogVoices, preferring: .male) {
            if pid == .googleCloud {
                vm.settings.googleVoiceID = best.identifier
            } else {
                vm.settings.azureVoiceID = best.identifier
            }
            vm.applyAPIKeys()
        }
        catalogLoading = false
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppViewModel())
}
