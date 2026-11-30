import SwiftUI
import AVFoundation
import GameVoiceCore

struct CharacterVoicesView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var testResult: [String: String] = [:]
    @State private var testingKey: String? = nil

    private var appleVoices: [AppleVoiceInfo] { vm.appleVoicesForSubtitleLanguage() }
    private var showVoiceDownloadHint: Bool { appleVoices.count < 2 }

    var body: some View {
        List {
            if showVoiceDownloadHint && vm.settings.selectedProviderID == .apple {
                voiceDownloadHintSection
            }
            narratorSection
            mappedCharactersSection
            unknownSpeakersSection
            presetSection
        }
        .navigationTitle(String(localized: "Character Voices"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { vm.rebuildVoiceProviders() }
    }

    // MARK: - Download hint

    private var voiceDownloadHintSection: some View {
        Section {
            Text(String(localized: "Download more voices hint"))
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    // MARK: - Narrator

    private var narratorSection: some View {
        Section(String(localized: "Narrator (nil speaker)")) {
            VStack(alignment: .leading, spacing: 6) {
                Text(vm.voiceMapping.narrator.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(String(localized: "Narrator description"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if vm.voiceMapping.narrator.providerID == "apple" {
                    appleVoicePicker(
                        currentID: vm.voiceMapping.narrator.voiceID,
                        onSelect: { info in
                            vm.voiceMapping.narrator = makeAssignment(from: info, label: "Narrator")
                            vm.saveVoiceMapping()
                        }
                    )
                }
                testPhraseButton(
                    key: "narrator",
                    assignment: vm.voiceMapping.narrator,
                    phrase: NSLocalizedString("Narrator test phrase", bundle: .main, comment: "")
                )
            }
        }
    }

    // MARK: - Mapped characters

    private var mappedCharactersSection: some View {
        Section(String(localized: "Characters")) {
            let all = vm.voiceMapping.allMappedNames
            if all.isEmpty {
                Text(String(localized: "No characters yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(all, id: \.normalizedName) { entry in
                    characterRow(normalizedName: entry.normalizedName, assignment: entry.assignment)
                }
                .onDelete { idx in
                    let names = all.map { $0.normalizedName }
                    for i in idx {
                        vm.voiceMapping.removeAssignment(for: names[i])
                    }
                    vm.saveVoiceMapping()
                }
            }
        }
    }

    private func characterRow(normalizedName: String, assignment: VoiceAssignment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(normalizedName.capitalized)
                    .fontWeight(.medium)
                Spacer()
                Text(assignment.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if assignment.providerID == "apple" {
                appleVoicePicker(
                    currentID: assignment.voiceID,
                    onSelect: { info in
                        let a = makeAssignment(from: info, label: normalizedName.capitalized)
                        // Update all aliases that share this assignment identity
                        let snap = vm.voiceMapping.snapshot()
                        for (name, existing) in snap.table where existing == assignment {
                            vm.voiceMapping.setAssignment(a, for: name)
                        }
                        vm.voiceMapping.setAssignment(a, for: normalizedName)
                        vm.saveVoiceMapping()
                    }
                )
            }
            testPhraseButton(
                key: normalizedName,
                assignment: assignment,
                phrase: String(format: NSLocalizedString("Character test phrase: %@",
                                                          bundle: .main, comment: ""),
                               normalizedName.capitalized)
            )
        }
        .padding(.vertical, 2)
    }

    // MARK: - Apple voice picker

    private func appleVoicePicker(currentID: String,
                                  onSelect: @escaping (AppleVoiceInfo) -> Void) -> some View {
        let voices = appleVoices
        return VStack(alignment: .leading, spacing: 4) {
            Picker(String(localized: "Select Apple Voice"), selection: Binding(
                get: { currentID },
                set: { newID in
                    if let info = voices.first(where: { $0.identifier == newID }) {
                        onSelect(info)
                    }
                }
            )) {
                ForEach(voices, id: \.identifier) { info in
                    Text(voicePickerLabel(info)).tag(info.identifier)
                }
                if !voices.contains(where: { $0.identifier == currentID })
                    && AppleVoiceAssigner.isConcreteIdentifier(currentID) {
                    Text(String(localized: "Voice not installed")).tag(currentID)
                }
            }
            .pickerStyle(.menu)

            if let info = voices.first(where: { $0.identifier == currentID }) {
                Button(String(localized: "Preview")) {
                    previewAppleVoice(info)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func voicePickerLabel(_ info: AppleVoiceInfo) -> String {
        let q: String
        switch info.qualityRank {
        case 3: q = String(localized: "Voice quality: Premium")
        case 2: q = String(localized: "Voice quality: Enhanced")
        default: q = String(localized: "Voice quality: Default")
        }
        let g: String
        switch info.gender {
        case .female: g = String(localized: "Voice gender: Female")
        case .male: g = String(localized: "Voice gender: Male")
        case .unspecified: g = String(localized: "Voice gender: Unspecified")
        }
        return "\(info.name) — \(q), \(g)"
    }

    private func makeAssignment(from info: AppleVoiceInfo, label: String) -> VoiceAssignment {
        let q: String
        switch info.qualityRank {
        case 3: q = "Premium"
        case 2: q = "Enhanced"
        default: q = "Default"
        }
        let g: String
        switch info.gender {
        case .female: g = "Female"
        case .male: g = "Male"
        case .unspecified: g = "Any"
        }
        return VoiceAssignment(
            providerID: "apple",
            voiceID: info.identifier,
            displayName: "\(label) (\(info.name), \(q), \(g))"
        )
    }

    private func previewAppleVoice(_ info: AppleVoiceInfo) {
        let key = "preview-\(info.identifier)"
        testingKey = key
        Task {
            let p = AppleTTSProvider()
            guard p.selectVoice(identifier: info.identifier) else {
                testResult[key] = String(localized: "Voice not installed")
                testingKey = nil
                return
            }
            do {
                let data = try await p.synthesize(text: info.name)
                try await AudioSessionManager.shared.play(data: data)
            } catch {
                testResult[key] = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                         error.localizedDescription)
            }
            testingKey = nil
        }
    }

    // MARK: - Unknown speakers (auto-learn)

    private var unknownSpeakersSection: some View {
        let unknown = vm.voiceMapping.unknownSpeakers
        return Group {
            if !unknown.isEmpty {
                Section(String(localized: "Unknown Characters")) {
                    ForEach(unknown, id: \.self) { name in
                        unknownRow(name: name)
                    }
                }
            }
        }
    }

    private func unknownRow(name: String) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(name)
                    .fontWeight(.medium)
                Text(String(localized: "Voice not assigned"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Assign")) {
                assignUnknown(name: name)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private func assignUnknown(name: String) {
        let existingVoices = vm.voiceMapping.allMappedNames.map { $0.assignment.voiceID }
        let femaleCount = existingVoices.filter {
            $0.lowercased().contains("female") || $0.contains("Neural2-A") ||
            $0.contains("Svetlana") || $0.contains("Dariya") ||
            $0.contains("Aoede") || $0.contains("Kore") || $0.contains("Milena")
        }.count
        let maleCount = existingVoices.filter {
            ($0.lowercased().contains("male") && !$0.lowercased().contains("female")) ||
            $0.contains("Charon") || $0.contains("Dmitry") || $0.contains("Neural2-D") ||
            $0.contains("Yuri")
        }.count
        let preferFemale = femaleCount <= maleCount
        let provID = vm.settings.selectedProviderID
        let assignment: VoiceAssignment
        switch provID {
        case .apple:
            // Soft gender hint — rebuildVoiceProviders resolves to a concrete ID
            assignment = VoiceAssignment(
                providerID: "apple",
                voiceID: preferFemale ? "female_ru" : "male_ru",
                displayName: "\(name) (Apple)"
            )
        case .googleCloud:
            assignment = VoiceAssignment(
                providerID: "google_cloud",
                voiceID: preferFemale ? "ru-RU-Chirp3-HD-Aoede" : "ru-RU-Chirp3-HD-Charon",
                displayName: "\(name) (Google)"
            )
        case .azureNeural:
            assignment = VoiceAssignment(
                providerID: "azure_neural",
                voiceID: preferFemale ? "ru-RU-DariyaNeural" : "ru-RU-DmitryNeural",
                displayName: "\(name) (Azure)"
            )
        }
        vm.voiceMapping.setAssignment(assignment, for: name)
        vm.saveVoiceMapping()
    }

    // MARK: - Preset

    private var presetSection: some View {
        Section(String(localized: "Presets")) {
            Button(String(localized: "Load GTA VI Preset")) {
                let preset = VoiceMapping.gtaVIPreset(providerID: vm.settings.selectedProviderID)
                for entry in preset.allMappedNames {
                    vm.voiceMapping.setAssignment(entry.assignment, for: entry.normalizedName)
                }
                // Also store alias keys from the preset table
                let snap = preset.snapshot()
                for (name, a) in snap.table {
                    vm.voiceMapping.setAssignment(a, for: name)
                }
                vm.voiceMapping.narrator = preset.narrator
                vm.saveVoiceMapping()
            }
            Button(String(localized: "Reset All Voices"), role: .destructive) {
                for entry in vm.voiceMapping.allMappedNames {
                    vm.voiceMapping.removeAssignment(for: entry.normalizedName)
                }
                let snap = vm.voiceMapping.snapshot()
                for name in snap.table.keys {
                    vm.voiceMapping.removeAssignment(for: name)
                }
                vm.voiceMapping.clearUnknown()
                vm.saveVoiceMapping()
            }
        }
    }

    // MARK: - Test phrase button

    private func testPhraseButton(key: String, assignment: VoiceAssignment, phrase: String) -> some View {
        HStack {
            if let result = testResult[key] {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(result.hasPrefix("✓") ? .green : .red)
            }
            Spacer()
            Button {
                testVoice(key: key, assignment: assignment, phrase: phrase)
            } label: {
                HStack(spacing: 4) {
                    if testingKey == key { ProgressView().scaleEffect(0.7) }
                    Text(String(localized: "Test"))
                }
            }
            .disabled(testingKey == key)
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func testVoice(key: String, assignment: VoiceAssignment, phrase: String) {
        testingKey = key
        testResult.removeValue(forKey: key)
        Task {
            do {
                let pKey = VoiceProviderKey(providerID: assignment.providerID, voiceID: assignment.voiceID)
                guard let prov = vm.voiceProviders[pKey] else {
                    testResult[key] = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                             NSLocalizedString("Provider not found", bundle: .main, comment: ""))
                    testingKey = nil
                    return
                }
                let data = try await prov.synthesize(text: phrase)
                try await AudioSessionManager.shared.play(data: data)
                let voiceNote: String
                if let apple = prov as? AppleTTSProvider, let id = apple.selectedVoiceIdentifier {
                    voiceNote = id
                    await MainActor.run { vm.debugInfo.lastTTSVoiceID = id }
                } else {
                    voiceNote = assignment.voiceID
                }
                testResult[key] = String(format: NSLocalizedString("Test OK: %d KB", bundle: .main, comment: ""),
                                         data.count / 1024) + " [\(voiceNote)]"
            } catch {
                testResult[key] = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                         error.localizedDescription)
            }
            testingKey = nil
        }
    }
}

#Preview {
    NavigationStack {
        CharacterVoicesView()
            .environmentObject(AppViewModel())
    }
}
