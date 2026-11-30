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
                    NavigationLink {
                        AppleVoicePickerView(
                            selectedID: vm.voiceMapping.narrator.voiceID,
                            onSelect: { info in
                                vm.voiceMapping.narrator = makeAssignment(from: info, label: "Narrator")
                                vm.saveVoiceMapping()
                            }
                        )
                    } label: {
                        voiceLinkLabel(currentID: vm.voiceMapping.narrator.voiceID)
                    }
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
                NavigationLink {
                    AppleVoicePickerView(
                        selectedID: assignment.voiceID,
                        onSelect: { info in
                            let a = makeAssignment(from: info, label: normalizedName.capitalized)
                            let snap = vm.voiceMapping.snapshot()
                            for (name, existing) in snap.table where existing == assignment {
                                vm.voiceMapping.setAssignment(a, for: name)
                            }
                            vm.voiceMapping.setAssignment(a, for: normalizedName)
                            vm.saveVoiceMapping()
                        }
                    )
                } label: {
                    voiceLinkLabel(currentID: assignment.voiceID)
                }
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

    private func voiceLinkLabel(currentID: String) -> some View {
        let name = appleVoices.first(where: { $0.identifier == currentID })?.name
            ?? (AppleVoiceAssigner.isConcreteIdentifier(currentID)
                ? String(localized: "Voice not installed")
                : String(localized: "Select Apple Voice"))
        return HStack {
            Text(String(localized: "Select Apple Voice"))
            Spacer()
            Text(name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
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
                loadGtaVIPreset()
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

    /// Apple: assign concrete best male/female/narrator identifiers for the
    /// current subtitle language. Other providers keep the catalog presets.
    private func loadGtaVIPreset() {
        let provID = vm.settings.selectedProviderID
        if provID == .apple {
            let voices = vm.appleVoicesForSubtitleLanguage()
            let preset = AppleVoiceAssigner.gtaVIApplePreset(voices: voices)
            if let lucia = preset.lucia {
                let a = makeAssignment(from: lucia, label: "Lucia")
                for name in GTAVIPreset.luciaNames {
                    vm.voiceMapping.setAssignment(a, for: name)
                }
            }
            if let jason = preset.jason {
                let a = makeAssignment(from: jason, label: "Jason")
                for name in GTAVIPreset.jasonNames {
                    vm.voiceMapping.setAssignment(a, for: name)
                }
            }
            if let narrator = preset.narrator {
                vm.voiceMapping.narrator = makeAssignment(from: narrator, label: "Narrator")
            } else {
                // Soft fallback if no voices installed yet
                let soft = VoiceMapping.gtaVIPreset(providerID: .apple)
                vm.voiceMapping.narrator = soft.narrator
            }
            vm.saveVoiceMapping()
            return
        }

        let preset = VoiceMapping.gtaVIPreset(providerID: provID)
        let snap = preset.snapshot()
        for (name, a) in snap.table {
            vm.voiceMapping.setAssignment(a, for: name)
        }
        vm.voiceMapping.narrator = preset.narrator
        vm.saveVoiceMapping()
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
