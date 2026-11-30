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
        .navigationTitle("Голоса персонажей")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Narrator

    private var narratorSection: some View {
        Section("Нарратор (speaker = nil)") {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.voiceMapping.narrator.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("Используется для строк без имени персонажа и неизвестных имён.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                testPhraseButton(key: "narrator", assignment: vm.voiceMapping.narrator, phrase: "Нарратор говорит.")
            }
        }
    }

    // MARK: - Mapped characters

    private var mappedCharactersSection: some View {
        Section("Персонажи") {
            let all = vm.voiceMapping.allMappedNames
            if all.isEmpty {
                Text("Нет персонажей. Загрузите пресет GTA VI ниже.")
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
            testPhraseButton(key: normalizedName, assignment: assignment,
                             phrase: "Это говорит \(normalizedName.capitalized).")
        }
        .padding(.vertical, 2)
    }

    // MARK: - Unknown speakers (auto-learn)

    private var unknownSpeakersSection: some View {
        let unknown = vm.voiceMapping.unknownSpeakers
        return Group {
            if !unknown.isEmpty {
                Section("Неизвестные персонажи (авто-определение)") {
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
                Text("Не назначен голос")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Назначить") {
                // Auto-assign: alternate gender based on existing assignments
                let existingVoices = vm.voiceMapping.allMappedNames.map { $0.assignment.voiceID }
                let femaleCount = existingVoices.filter { $0.contains("female") || $0.contains("Neural2-A") || $0.contains("Svetlana") || $0.contains("Dariya") }.count
                let maleCount = existingVoices.filter { $0.contains("male") || $0.contains("Neural2-D") || $0.contains("Dmitry") }.count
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
                                                  voiceID: preferFemale ? "ru-RU-Neural2-A" : "ru-RU-Neural2-D",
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
        Section("Пресеты") {
            Button("Загрузить пресет GTA VI") {
                let preset = VoiceMapping.gtaVIPreset(providerID: vm.settings.selectedProviderID)
                for entry in preset.allMappedNames {
                    vm.voiceMapping.setAssignment(entry.assignment, for: entry.normalizedName)
                }
                vm.voiceMapping.narrator = preset.narrator
                vm.saveVoiceMapping()
            }
            Button("Сбросить все голоса", role: .destructive) {
                let preset = VoiceMapping.gtaVIPreset(providerID: vm.settings.selectedProviderID)
                for entry in vm.voiceMapping.allMappedNames {
                    vm.voiceMapping.removeAssignment(for: entry.normalizedName)
                }
                vm.voiceMapping.narrator = preset.narrator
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
                    Text("Тест")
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
                    testResult[key] = "✗ Провайдер не найден"
                    testingKey = nil
                    return
                }
                let data = try await prov.synthesize(text: phrase)
                try await AudioSessionManager.shared.play(data: data)
                testResult[key] = "✓ ОК (\(data.count / 1024) КБ)"
            } catch {
                testResult[key] = "✗ \(error.localizedDescription)"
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
