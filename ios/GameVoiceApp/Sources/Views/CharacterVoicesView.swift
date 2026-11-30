import SwiftUI
import AVFoundation
import GameVoiceCore

struct CharacterVoicesView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var testResult: [String: String] = [:]
    @State private var testingKey: String? = nil

    var body: some View {
        List {
            narratorSection
            mappedCharactersSection
            unknownSpeakersSection
            presetSection
        }
        .navigationTitle(String(localized: "Character Voices"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Narrator

    private var narratorSection: some View {
        Section(String(localized: "Narrator (nil speaker)")) {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.voiceMapping.narrator.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(String(localized: "Narrator description"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(normalizedName.capitalized)
                    .fontWeight(.medium)
                Spacer()
                Text(assignment.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                let existingVoices = vm.voiceMapping.allMappedNames.map { $0.assignment.voiceID }
                let femaleCount = existingVoices.filter {
                    $0.contains("female") || $0.contains("Neural2-A") ||
                    $0.contains("Svetlana") || $0.contains("Dariya") ||
                    $0.contains("Aoede") || $0.contains("Kore")
                }.count
                let maleCount = existingVoices.filter {
                    $0.contains("male") || $0.contains("Charon") ||
                    $0.contains("Dmitry") || $0.contains("Neural2-D")
                }.count
                let preferFemale = femaleCount <= maleCount
                let provID = vm.settings.selectedProviderID
                let assignment: VoiceAssignment
                switch provID {
                case .apple:
                    assignment = VoiceAssignment(providerID: "apple",
                                                  voiceID: preferFemale ? "female_ru" : "male_ru",
                                                  displayName: "\(name) (Apple)")
                case .googleCloud:
                    assignment = VoiceAssignment(providerID: "google_cloud",
                                                  voiceID: preferFemale ? "ru-RU-Chirp3-HD-Aoede" : "ru-RU-Chirp3-HD-Charon",
                                                  displayName: "\(name) (Google)")
                case .azureNeural:
                    assignment = VoiceAssignment(providerID: "azure_neural",
                                                  voiceID: preferFemale ? "ru-RU-DariyaNeural" : "ru-RU-DmitryNeural",
                                                  displayName: "\(name) (Azure)")
                }
                vm.voiceMapping.setAssignment(assignment, for: name)
                vm.saveVoiceMapping()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    // MARK: - Preset

    private var presetSection: some View {
        Section(String(localized: "Presets")) {
            Button(String(localized: "Load GTA VI Preset")) {
                let preset = VoiceMapping.gtaVIPreset(providerID: vm.settings.selectedProviderID)
                for entry in preset.allMappedNames {
                    vm.voiceMapping.setAssignment(entry.assignment, for: entry.normalizedName)
                }
                vm.voiceMapping.narrator = preset.narrator
                vm.saveVoiceMapping()
            }
            Button(String(localized: "Reset All Voices"), role: .destructive) {
                for entry in vm.voiceMapping.allMappedNames {
                    vm.voiceMapping.removeAssignment(for: entry.normalizedName)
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
                testResult[key] = String(format: NSLocalizedString("Test OK: %d KB", bundle: .main, comment: ""),
                                         data.count / 1024)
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
