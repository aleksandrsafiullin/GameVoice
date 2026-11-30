import SwiftUI
import AVFoundation
import GameVoiceCore

struct SettingsView: View {
    @EnvironmentObject var vm: AppViewModel
    @Environment(\.dismiss) var dismiss

    @State private var googleKeyInput: String = ""
    @State private var azureKeyInput: String = ""
    @State private var showGoogleKey = false
    @State private var showAzureKey = false
    @State private var testResult: String = ""
    @State private var isTesting = false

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
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        vm.saveSettings()
                        dismiss()
                    }
                }
            }
            .onAppear(perform: loadKeys)
        }
    }

    // MARK: - Provider section

    private var providerSection: some View {
        Section("Провайдер TTS") {
            Picker("Провайдер", selection: $vm.settings.selectedProviderID) {
                Text("Apple (встроенный)").tag(TTSProviderID.apple)
                Text("Google Cloud TTS").tag(TTSProviderID.googleCloud)
                Text("Azure Neural TTS").tag(TTSProviderID.azureNeural)
            }

            if vm.settings.selectedProviderID == .googleCloud {
                googleKeyField
                Picker("Голос", selection: $vm.settings.googleVoice) {
                    ForEach(GoogleCloudTTSProvider.Voice.allCases, id: \.self) { v in
                        Text(v.displayName).tag(v)
                    }
                }
                HStack {
                    Text("Скорость речи")
                    Slider(value: $vm.settings.googleSpeakingRate, in: 0.5...2.0, step: 0.05)
                    Text(String(format: "%.2fx", vm.settings.googleSpeakingRate))
                        .monospacedDigit()
                }
            }

            if vm.settings.selectedProviderID == .azureNeural {
                azureKeyField
                TextField("Регион (напр. eastus)", text: $vm.settings.azureRegion)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Picker("Голос", selection: $vm.settings.azureVoice) {
                    ForEach(AzureNeuralTTSProvider.Voice.allCases, id: \.self) { v in
                        Text(v.displayName).tag(v)
                    }
                }
            }

            testButton
        }
    }

    private var googleKeyField: some View {
        HStack {
            Text("API Key")
            Spacer()
            if showGoogleKey {
                TextField("Введите ключ", text: $googleKeyInput)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { saveGoogleKey() }
            } else {
                SecureField("Введите ключ", text: $googleKeyInput)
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
            Text("Subscription Key")
            Spacer()
            if showAzureKey {
                TextField("Введите ключ", text: $azureKeyInput)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { saveAzureKey() }
            } else {
                SecureField("Введите ключ", text: $azureKeyInput)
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
                    Text("Тестовая фраза")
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
                    Label("Голоса персонажей", systemImage: "person.2")
                    Spacer()
                    let count = vm.voiceMapping.allMappedNames.count
                    if count > 0 {
                        Text("\(count) назначено")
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
        Section("OCR") {
            HStack {
                Text("Частота кадров (FPS)")
                Spacer()
                Stepper("\(String(format: "%.0f", vm.settings.ocrFPS)) FPS",
                        value: $vm.settings.ocrFPS, in: 1...15, step: 1)
            }
        }
    }

    // MARK: - Stabilizer

    private var stabilizerSection: some View {
        Section("Стабилизатор") {
            LabeledContent("Задержка стабилизации (мс)") {
                Stepper("\(Int(vm.settings.settleMs)) мс",
                        value: $vm.settings.settleMs, in: 0...2000, step: 50)
            }
            LabeledContent("Кулдаун (мс)") {
                Stepper("\(Int(vm.settings.cooldownMs)) мс",
                        value: $vm.settings.cooldownMs, in: 0...2000, step: 50)
            }
            LabeledContent("Окно дедупликации (сек)") {
                Stepper("\(String(format: "%.0f", vm.settings.textExpirySec)) с",
                        value: $vm.settings.textExpirySec, in: 1...30, step: 1)
            }
            LabeledContent("Стабильных кадров") {
                Stepper("\(vm.settings.stabilityCount)",
                        value: $vm.settings.stabilityCount, in: 1...5)
            }
        }
    }

    // MARK: - Queue

    private var queueSection: some View {
        Section("Очередь речи") {
            Picker("Режим", selection: $vm.settings.dropPolicy) {
                Text("Естественный (не прерывать)").tag(DropPolicy.natural)
                Text("Быстрый (прерывать)").tag(DropPolicy.fast)
            }
            LabeledContent("Макс. в очереди") {
                Stepper("\(vm.settings.maxQueueSize)",
                        value: $vm.settings.maxQueueSize, in: 1...5)
            }
            LabeledContent("Макс. возраст (сек)") {
                Stepper("\(String(format: "%.0f", vm.settings.maxQueueAgeSec)) с",
                        value: $vm.settings.maxQueueAgeSec, in: 1...10, step: 1)
            }
        }
    }

    // MARK: - Audio

    private var audioSection: some View {
        Section("Аудио") {
            HStack {
                Text("Выбор Bluetooth-колонки")
                Spacer()
                AudioRoutePickerButton()
                    .frame(width: 44, height: 32)
            }
        }
    }

    // MARK: - Cache

    private var cacheSection: some View {
        Section("Кэш синтеза") {
            LabeledContent("Размер кэша") {
                Text("\(vm.cache.sizeBytes / 1024) КБ / \(vm.settings.cacheMaxMB * 1024) КБ")
                    .foregroundStyle(.secondary)
            }
            Button("Очистить кэш", role: .destructive) {
                vm.cache.clear()
            }
        }
    }

    // MARK: - Demo

    private var demoSection: some View {
        Section("Демо-режим") {
            Toggle("Демо-режим (без камеры)", isOn: $vm.settings.demoModeEnabled)
            if vm.settings.demoModeEnabled {
                Text("Тестовые изображения субтитров будут поданы в OCR-пайплайн вместо камеры.")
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
                    if let badge = vm.tipStore.badgeEmoji {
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
                guard let provider = vm.activeTTSProvider else {
                    testResult = "✗ Провайдер не выбран"
                    isTesting = false
                    return
                }
                let data = try await provider.synthesize(text: "Это тест GameVoice. Аудио работает.")
                try await AudioSessionManager.shared.play(data: data)
                testResult = "✓ Успешно (\(data.count / 1024) КБ)"
            } catch {
                testResult = "✗ \(error.localizedDescription)"
            }
            isTesting = false
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppViewModel())
}
