import SwiftUI
import AVFoundation
import GameVoiceCore

struct CharacterVoicesView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var previewResult: [String: String] = [:]
    @State private var previewingKey: String? = nil

    private var appleVoices: [AppleVoiceInfo] { vm.appleVoicesForSubtitleLanguage() }
    private var showVoiceDownloadHint: Bool {
        vm.settings.selectedProviderID == .apple && appleVoices.count < 2
    }

    var body: some View {
        List {
            if let note = vm.settings.voiceLanguageNote {
                Section {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            if showVoiceDownloadHint {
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
            characterContent(
                title: String(localized: "Narrator"),
                assignment: vm.voiceMapping.narrator,
                key: "narrator",
                onSelect: { voice in
                    vm.voiceMapping.narrator = VoiceAssignment(from: voice, label: "Narrator")
                    vm.saveVoiceMapping()
                }
            )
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
                    characterContent(
                        title: entry.normalizedName.capitalized,
                        assignment: entry.assignment,
                        key: entry.normalizedName,
                        onSelect: { voice in
                            let a = VoiceAssignment(from: voice, label: entry.normalizedName.capitalized)
                            let snap = vm.voiceMapping.snapshot()
                            for (name, existing) in snap.table where existing == entry.assignment {
                                vm.voiceMapping.setAssignment(a, for: name)
                            }
                            vm.voiceMapping.setAssignment(a, for: entry.normalizedName)
                            vm.saveVoiceMapping()
                        }
                    )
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

    private func characterContent(
        title: String,
        assignment: VoiceAssignment,
        key: String,
        onSelect: @escaping (CatalogVoice) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .fontWeight(.medium)
                Spacer()
                assignmentSummary(assignment)
            }
            NavigationLink {
                VoicePickerView(
                    selectedID: assignment.voiceID,
                    initialProviderID: assignment.providerID.isEmpty
                        ? vm.settings.selectedProviderID.rawValue
                        : assignment.providerID,
                    onSelect: onSelect
                )
            } label: {
                HStack {
                    Text(String(localized: "Select Voice"))
                    Spacer()
                    Text(shortVoiceName(assignment))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            previewButton(key: key, assignment: assignment, phrase: previewPhrase(for: title))
        }
        .padding(.vertical, 2)
    }

    private func assignmentSummary(_ a: VoiceAssignment) -> some View {
        HStack(spacing: 6) {
            Text(qualityBadge(a.qualityRank))
                .font(.caption2)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.secondary.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 4))
            Image(systemName: genderIcon(a.gender))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func shortVoiceName(_ a: VoiceAssignment) -> String {
        // Prefer human voice name from displayName "Lucia (Aoede)" → Aoede, else voiceID tail.
        if let open = a.displayName.firstIndex(of: "("),
           let close = a.displayName.firstIndex(of: ")") {
            let inner = a.displayName[a.displayName.index(after: open)..<close]
            let trimmed = inner.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
        }
        return a.voiceID.split(separator: ".").last.map(String.init) ?? a.voiceID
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

    private func previewPhrase(for title: String) -> String {
        if title == String(localized: "Narrator") {
            return NSLocalizedString("Narrator test phrase", bundle: .main, comment: "")
        }
        return String(format: NSLocalizedString("Character test phrase: %@",
                                                bundle: .main, comment: ""), title)
    }

    // MARK: - Unknown speakers

    private var unknownSpeakersSection: some View {
        let unknown = vm.voiceMapping.unknownSpeakers
        return Group {
            if !unknown.isEmpty {
                Section(String(localized: "Unknown Characters")) {
                    ForEach(unknown, id: \.self) { name in
                        unknownRow(name: name)
                    }
                    .onDelete { idx in
                        let names = unknown
                        for i in idx {
                            vm.voiceMapping.removeUnknown(names[i])
                        }
                        vm.saveVoiceMapping()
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
            NavigationLink {
                VoicePickerView(
                    selectedID: "",
                    initialProviderID: vm.settings.selectedProviderID.rawValue,
                    onSelect: { voice in
                        let a = VoiceAssignment(from: voice, label: name)
                        vm.voiceMapping.setAssignment(a, for: name)
                        vm.saveVoiceMapping()
                    }
                )
            } label: {
                Text(String(localized: "Assign"))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    // MARK: - Preset

    private var presetSection: some View {
        Section(String(localized: "Presets")) {
            Button(String(localized: "Load GTA VI Preset")) {
                Task { await loadGtaVIPreset() }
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
                vm.settings.voiceLanguageNote = nil
                vm.saveVoiceMapping()
            }
        }
    }

    private func loadGtaVIPreset() async {
        let provID = vm.settings.selectedProviderID
        let lang = vm.languageCode(for: provID, lang: vm.settings.subtitleLanguage)
        let voices = (try? await vm.catalog(for: provID).voices(languageCode: lang)) ?? []
        if !voices.isEmpty {
            let unknowns = vm.voiceMapping.unknownSpeakers
            let preset = VoiceMapping.gtaVIPreset(from: voices, providerID: provID.rawValue)
            vm.voiceMapping = VoiceMapping(
                narrator: preset.narrator,
                initialTable: preset.snapshot().table,
                unknownSpeakers: unknowns
            )
            // Soft Apple IDs → concrete on rebuild
            vm.saveVoiceMapping()
            return
        }
        // Offline table fallback
        let preset = VoiceMapping.gtaVIPreset(providerID: provID)
        let unknowns = vm.voiceMapping.unknownSpeakers
        vm.voiceMapping = VoiceMapping(
            narrator: preset.narrator,
            initialTable: preset.snapshot().table,
            unknownSpeakers: unknowns
        )
        vm.saveVoiceMapping()
    }

    // MARK: - Single Preview action

    private func previewButton(key: String, assignment: VoiceAssignment, phrase: String) -> some View {
        HStack {
            if let result = previewResult[key] {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(result.hasPrefix("✓") ? .green : .red)
            }
            Spacer()
            Button {
                previewVoice(key: key, assignment: assignment, phrase: phrase)
            } label: {
                HStack(spacing: 4) {
                    if previewingKey == key { ProgressView().scaleEffect(0.7) }
                    Text(String(localized: "Preview"))
                }
            }
            .disabled(previewingKey == key)
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func previewVoice(key: String, assignment: VoiceAssignment, phrase: String) {
        previewingKey = key
        previewResult.removeValue(forKey: key)
        Task {
            do {
                let pKey = VoiceProviderKey(providerID: assignment.providerID, voiceID: assignment.voiceID)
                var prov = vm.voiceProviders[pKey]
                if prov == nil {
                    vm.rebuildVoiceProviders()
                    prov = vm.voiceProviders[pKey]
                }
                guard let prov else {
                    previewResult[key] = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                             NSLocalizedString("Provider not found", bundle: .main, comment: ""))
                    previewingKey = nil
                    return
                }
                let data: Data
                do {
                    data = try await prov.synthesize(text: phrase)
                } catch {
                    // Fallback to Apple for preview too
                    let apple = AppleTTSProvider()
                    let lang = String((assignment.languageCode.isEmpty
                                       ? vm.settings.subtitleLanguage.avSpeechLanguage
                                       : assignment.languageCode).prefix(2))
                    apple.selectedVoice = apple.bestVoice(language: lang)
                    vm.statsTracker.record(PipelineEvent(
                        kind: .error, text: phrase,
                        detail: "TTS fallback to Apple: \(error.localizedDescription)"
                    ))
                    data = try await apple.synthesize(text: phrase)
                }
                try await AudioSessionManager.shared.play(data: data)
                let voiceNote: String
                if let apple = prov as? AppleTTSProvider, let id = apple.selectedVoiceIdentifier {
                    voiceNote = id
                    await MainActor.run { vm.debugInfo.lastTTSVoiceID = id }
                } else {
                    voiceNote = assignment.voiceID
                }
                previewResult[key] = String(format: NSLocalizedString("Test OK: %d KB", bundle: .main, comment: ""),
                                         data.count / 1024) + " [\(voiceNote)]"
            } catch {
                previewResult[key] = String(format: NSLocalizedString("Test failed: %@", bundle: .main, comment: ""),
                                         error.localizedDescription)
            }
            previewingKey = nil
        }
    }
}

#Preview {
    NavigationStack {
        CharacterVoicesView()
            .environmentObject(AppViewModel())
    }
}
