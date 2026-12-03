import SwiftUI
import AVFoundation
import GameVoiceCore

// MARK: - Format helpers (avoid Cyrillic literals in view code)

private func fmtMs(_ v: Double) -> String {
    String(format: L10n.t("%d ms"), Int(v))
}
private func fmtSec(_ v: Double) -> String {
    String(format: L10n.t("%.0f s"), v)
}
private func fmtKB(_ bytes: Int, _ maxKB: Int) -> String {
    String(format: L10n.t("%d KB / %d KB"), bytes / 1024, maxKB)
}

struct SettingsView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var languageStore: AppLanguageStore
    @Environment(\.dismiss) var dismiss

    @State private var googleKeyInput: String = ""
    @State private var azureKeyInput: String = ""
    @State private var showGoogleKey = false
    @State private var showAzureKey = false
    @State private var testResult: String = ""
    @State private var isTesting = false

    var body: some View {
        // Observe selection so titles/labels refresh without dismissing the sheet.
        let lang = languageStore.selection
        NavigationStack {
            Form {
                tipJarSection
                providerSection
                languageSection
                characterVoicesNavigationSection
                ocrSection
                stabilizerSection
                queueSection
                audioSection
                cacheSection
                demoSection
            }
            // Remount Form + toolbar when UI language changes so L10n.t
            // rebinds (toolbar titles otherwise stick). Sheet stays presented —
            // only the root ContentView must avoid `.id(language)`.
            .id(lang.rawValue)
            .navigationTitle(L10n.t("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("settings-screen")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Done")) {
                        vm.saveSettings()
                        dismiss()
                    }
                    .accessibilityIdentifier("settings-done-button")
                    .accessibilityLabel(L10n.t("Done"))
                }
            }
            .onAppear {
                loadKeys()
                Task { await vm.ensureDefaultCloudVoice() }
            }
            .onChange(of: vm.settings.selectedProviderID) { _, _ in
                Task { await vm.ensureDefaultCloudVoice() }
            }
            .onChange(of: vm.settings.subtitleLanguage) { _, _ in
                Task {
                    await vm.reassignVoicesForCurrentLanguage()
                    await vm.ensureDefaultCloudVoice()
                }
            }
        }
    }

    // MARK: - Tip jar (prominent, top)

    private var tipJarSection: some View {
        Section {
            NavigationLink {
                TipJarView()
                    .environmentObject(vm)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .font(.title2)
                        .foregroundStyle(.pink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("Support the Author"))
                            .font(.headline)
                        Text(L10n.t("Any tip removes ads forever."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if vm.adFree.isAdFree {
                        Text(L10n.t("Ad-free"))
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if let badge = vm.tipStore.badgeEmoji {
                        Text(badge)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Provider section

    private var providerSection: some View {
        Section {
            SettingLabelWithInfo(
                labelKey: "Provider",
                infoTitleKey: "setting.info.provider.title",
                infoBodyKey: "setting.info.provider.body"
            )

            providerOption(
                id: .apple,
                titleKey: "Apple (built-in)",
                costKey: "provider.cost.apple"
            )
            providerOption(
                id: .googleCloud,
                titleKey: "Google Cloud TTS",
                costKey: "provider.cost.google"
            )
            // Azure: leave as-is (no new cost hint until Alex decides).
            providerOption(
                id: .azureNeural,
                titleKey: "Azure Neural TTS",
                costKey: nil
            )

            if vm.settings.selectedProviderID == .apple {
                HStack {
                    SettingLabelWithInfo(
                        labelKey: "Speaking Rate",
                        infoTitleKey: "setting.info.apple_speaking_rate.title",
                        infoBodyKey: "setting.info.apple_speaking_rate.body"
                    )
                    Slider(
                        value: $vm.settings.appleSpeakingRate,
                        in: AppleSpeechRate.multiplierRange,
                        step: 0.05
                    )
                    Text(String(format: L10n.t("%.2fx"),
                                vm.settings.appleSpeakingRate))
                        .monospacedDigit()
                }
                .accessibilityIdentifier("apple-speaking-rate")
            }

            if vm.settings.selectedProviderID == .googleCloud {
                googleKeyField
                HStack {
                    SettingLabelWithInfo(
                        labelKey: "Speaking Rate",
                        infoTitleKey: "setting.info.speaking_rate.title",
                        infoBodyKey: "setting.info.speaking_rate.body"
                    )
                    Slider(value: $vm.settings.googleSpeakingRate, in: 0.5...2.0, step: 0.05)
                    Text(String(format: L10n.t("%.2fx"),
                                vm.settings.googleSpeakingRate))
                        .monospacedDigit()
                }
            }

            if vm.settings.selectedProviderID == .azureNeural {
                azureKeyField
                TextField(L10n.t("Region placeholder"), text: $vm.settings.azureRegion)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            testButton
        } header: {
            Text(L10n.t("TTS Provider"))
        }
        .accessibilityIdentifier("provider-settings-section")
    }

    private func providerOption(
        id: TTSProviderID,
        titleKey: String,
        costKey: String?
    ) -> some View {
        Button {
            vm.settings.selectedProviderID = id
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: vm.settings.selectedProviderID == id
                      ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(vm.settings.selectedProviderID == id
                                     ? Color.accentColor : .secondary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t(titleKey))
                        .foregroundStyle(.primary)
                    if let costKey {
                        Text(L10n.t(costKey))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("provider-cost-\(id.rawValue)")
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tts-provider-\(id.rawValue)")
        .accessibilityAddTraits(vm.settings.selectedProviderID == id ? .isSelected : [])
    }

    private var googleKeyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("API Key"))
                Spacer()
                if showGoogleKey {
                    TextField(L10n.t("Enter key"), text: $googleKeyInput)
                        .multilineTextAlignment(.trailing)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { saveGoogleKey() }
                } else {
                    SecureField(L10n.t("Enter key"), text: $googleKeyInput)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { saveGoogleKey() }
                }
                Button { showGoogleKey.toggle() } label: {
                    Image(systemName: showGoogleKey ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
            }
            NavigationLink {
                GoogleAPIKeyHelpView()
            } label: {
                Label(L10n.t("How to get a Google API key"), systemImage: "questionmark.circle")
                    .font(.footnote)
            }
            .accessibilityIdentifier("google-api-key-help-link")
        }
        .onChange(of: googleKeyInput) { _, _ in saveGoogleKey() }
    }

    private var azureKeyField: some View {
        HStack {
            Text(L10n.t("Subscription Key"))
            Spacer()
            if showAzureKey {
                TextField(L10n.t("Enter key"), text: $azureKeyInput)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { saveAzureKey() }
            } else {
                SecureField(L10n.t("Enter key"), text: $azureKeyInput)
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
                    Text(L10n.t("Test Phrase"))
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
        Section {
            HStack {
                SettingLabelWithInfo(
                    labelKey: "Interface language",
                    infoTitleKey: "setting.info.interface_language.title",
                    infoBodyKey: "setting.info.interface_language.body"
                )
                Spacer()
                Picker("", selection: $languageStore.selection) {
                    ForEach(AppUILanguage.allCases) { lang in
                        // Endonyms are fixed — do not wrap in String(localized:).
                        // Per-option ids help UITests avoid Subtitle Language collisions.
                        Text(lang.endonym)
                            .tag(lang)
                            .accessibilityIdentifier("ui-lang-\(lang.rawValue)")
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("interface-language-picker")
            }

            HStack {
                SettingLabelWithInfo(
                    labelKey: "Subtitle Language",
                    infoTitleKey: "setting.info.subtitle_language.title",
                    infoBodyKey: "setting.info.subtitle_language.body"
                )
                Spacer()
                Picker("", selection: $vm.settings.subtitleLanguage) {
                    ForEach(vm.availableSubtitleLanguages) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("subtitle-language-picker")
            }
        } header: {
            Text(L10n.t("Language"))
        }
        .accessibilityIdentifier("language-settings-section")
    }

    // MARK: - Character voices navigation

    private var characterVoicesNavigationSection: some View {
        Section {
            NavigationLink {
                CharacterVoicesView()
                    .environmentObject(vm)
            } label: {
                HStack {
                    Label(L10n.t("Character Voices"), systemImage: "person.2")
                    Spacer()
                    let count = vm.voiceMapping.allMappedNames.count
                    if count > 0 {
                        Text(String(format: L10n.t("%d assigned"), count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !vm.voiceMapping.unknownSpeakers.isEmpty {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .accessibilityIdentifier("character-voices-link")
        }
    }

    // MARK: - OCR

    private var ocrSection: some View {
        Section {
            HStack {
                SettingLabelWithInfo(
                    labelKey: "Frame Rate (FPS)",
                    infoTitleKey: "setting.info.fps.title",
                    infoBodyKey: "setting.info.fps.body"
                )
                Spacer()
                Stepper("\(String(format: "%.0f", vm.settings.ocrFPS)) FPS",
                        value: $vm.settings.ocrFPS, in: 1...15, step: 1)
            }
        } header: {
            Text(L10n.t("OCR"))
        }
    }

    // MARK: - Stabilizer

    private var stabilizerSection: some View {
        Section {
            LabeledContent {
                Stepper(fmtMs(vm.settings.settleMs),
                        value: $vm.settings.settleMs, in: 0...2000, step: 50)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Settle Delay (ms)",
                    infoTitleKey: "setting.info.settle_delay.title",
                    infoBodyKey: "setting.info.settle_delay.body"
                )
            }
            LabeledContent {
                Stepper(fmtMs(vm.settings.cooldownMs),
                        value: $vm.settings.cooldownMs, in: 0...2000, step: 50)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Cooldown (ms)",
                    infoTitleKey: "setting.info.cooldown.title",
                    infoBodyKey: "setting.info.cooldown.body"
                )
            }
            LabeledContent {
                Stepper(fmtSec(vm.settings.textExpirySec),
                        value: $vm.settings.textExpirySec, in: 1...30, step: 1)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Deduplication Window (s)",
                    infoTitleKey: "setting.info.dedup_window.title",
                    infoBodyKey: "setting.info.dedup_window.body"
                )
            }
            LabeledContent {
                Stepper("\(vm.settings.stabilityCount)",
                        value: $vm.settings.stabilityCount, in: 1...5)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Stability Frames",
                    infoTitleKey: "setting.info.stability_frames.title",
                    infoBodyKey: "setting.info.stability_frames.body"
                )
            }
        } header: {
            Text(L10n.t("Stabilizer"))
        }
    }

    // MARK: - Queue

    private var queueSection: some View {
        Section {
            HStack {
                SettingLabelWithInfo(
                    labelKey: "Queue Mode",
                    infoTitleKey: "setting.info.queue_mode.title",
                    infoBodyKey: "setting.info.queue_mode.body"
                )
                Spacer()
                Picker("", selection: $vm.settings.dropPolicy) {
                    Text("Natural (don't interrupt)").tag(DropPolicy.natural)
                    Text("Fast (interrupt)").tag(DropPolicy.fast)
                }
                .labelsHidden()
            }
            LabeledContent {
                Stepper("\(vm.settings.maxQueueSize)",
                        value: $vm.settings.maxQueueSize, in: 1...5)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Max Queue Size",
                    infoTitleKey: "setting.info.max_queue_size.title",
                    infoBodyKey: "setting.info.max_queue_size.body"
                )
            }
            LabeledContent {
                Stepper(fmtSec(vm.settings.maxQueueAgeSec),
                        value: $vm.settings.maxQueueAgeSec, in: 1...10, step: 1)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Max Queue Age (s)",
                    infoTitleKey: "setting.info.max_queue_age.title",
                    infoBodyKey: "setting.info.max_queue_age.body"
                )
            }
        } header: {
            Text(L10n.t("Speech Queue"))
        }
    }

    // MARK: - Audio

    private var audioSection: some View {
        Section {
            HStack {
                Text(L10n.t("Choose Bluetooth Speaker"))
                Spacer()
                AudioRoutePickerButton()
                    .frame(width: 44, height: 32)
            }
        } header: {
            Text(L10n.t("Audio"))
        }
    }

    // MARK: - Cache

    private var cacheSection: some View {
        Section {
            LabeledContent {
                Text(fmtKB(vm.cache.sizeBytes, vm.settings.cacheMaxMB * 1024))
                    .foregroundStyle(.secondary)
            } label: {
                SettingLabelWithInfo(
                    labelKey: "Cache Size",
                    infoTitleKey: "setting.info.cache.title",
                    infoBodyKey: "setting.info.cache.body"
                )
            }
            Button(L10n.t("Clear Cache"), role: .destructive) {
                vm.cache.clear()
            }
        } header: {
            Text(L10n.t("Cache"))
        }
    }

    // MARK: - Demo + Debug

    private var demoSection: some View {
        Section {
            Toggle(isOn: $vm.settings.demoModeEnabled) {
                SettingLabelWithInfo(
                    labelKey: "Demo Mode (no camera)",
                    infoTitleKey: "setting.info.demo_mode.title",
                    infoBodyKey: "setting.info.demo_mode.body"
                )
            }
            if vm.settings.demoModeEnabled {
                Text(L10n.t("Demo mode description"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle(isOn: $vm.settings.showDebugOverlay) {
                SettingLabelWithInfo(
                    labelKey: "Debug Overlay",
                    infoTitleKey: "setting.info.debug_overlay.title",
                    infoBodyKey: "setting.info.debug_overlay.body"
                )
            }
            if vm.settings.showDebugOverlay {
                Text(L10n.t("Debug overlay description"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.t("Demo Mode"))
        }
    }

    // MARK: - Helpers

    private func loadKeys() {
#if DEBUG
        if vm.screenshotModeEnabled {
            // Masked fake key for App Store provider screenshot only — never written to Keychain.
            googleKeyInput = ScreenshotMode.fakeGoogleKeyDisplay
            azureKeyInput = ""
            return
        }
#endif
        googleKeyInput = (try? vm.keychain.get(.googleAPIKey)) ?? ""
        azureKeyInput = (try? vm.keychain.get(.azureAPIKey)) ?? ""
    }

    private func saveGoogleKey() {
        guard !googleKeyInput.isEmpty else { return }
#if DEBUG
        // Never persist the screenshot fake key.
        if vm.screenshotModeEnabled || googleKeyInput == ScreenshotMode.fakeGoogleKeyDisplay {
            return
        }
#endif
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
                    testResult = String(format: L10n.t("Test failed: %@"),
                                       L10n.t("Provider not configured"))
                    isTesting = false
                    return
                }
                let phrase = L10n.t("Test audio phrase")
                let data: Data
                do {
                    data = try await provider.synthesize(text: phrase)
                } catch {
                    let apple = AppleTTSProvider()
                    apple.speakingRateMultiplier = vm.settings.appleSpeakingRate
                    let lang = String(vm.settings.subtitleLanguage.avSpeechLanguage.prefix(2))
                    apple.selectedVoice = apple.bestVoice(language: lang)
                    vm.statsTracker.record(PipelineEvent(
                        kind: .error, text: phrase,
                        detail: "TTS fallback to Apple: \(error.localizedDescription)"
                    ))
                    data = try await apple.synthesize(text: phrase)
                    testResult = String(format: L10n.t("Test OK: %d KB"),
                                        data.count / 1024) + " [Apple fallback]"
                    try await AudioSessionManager.shared.play(data: data)
                    isTesting = false
                    return
                }
                try await AudioSessionManager.shared.play(data: data)
                testResult = String(format: L10n.t("Test OK: %d KB"),
                                    data.count / 1024)
            } catch {
                testResult = String(format: L10n.t("Test failed: %@"),
                                    error.localizedDescription)
            }
            isTesting = false
        }
    }

}

#Preview {
    SettingsView()
        .environmentObject(AppViewModel())
        .environmentObject(AppLanguageStore())
}
