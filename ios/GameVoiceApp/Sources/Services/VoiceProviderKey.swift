import Foundation
import AVFoundation
import GameVoiceCore

// MARK: - Key for per-(provider, voice) TTSProvider instances

public struct VoiceProviderKey: Hashable {
    public let providerID: String
    public let voiceID: String
}

// MARK: - Build per-voice provider pool from VoiceMapping

extension AppViewModel {
    /// Rebuild the voiceProviders dictionary from the current voiceMapping + registry.
    /// Soft Apple gender hints are resolved to concrete identifiers first (round-robin).
    func rebuildVoiceProviders() {
        guard let registry = ttsRegistry else { return }
        resolveSoftAppleVoiceAssignments()

        var newProviders: [VoiceProviderKey: any TTSProvider] = [:]

        let allAssignments: [VoiceAssignment] = {
            var seen = Set<VoiceAssignment>()
            var result: [VoiceAssignment] = [voiceMapping.narrator]
            seen.insert(voiceMapping.narrator)
            for (_, assignment) in voiceMapping.allMappedNames {
                if seen.insert(assignment).inserted { result.append(assignment) }
            }
            return result
        }()

        let lang = settings.subtitleLanguage
        for assignment in allAssignments {
            guard let providerID = TTSProviderID(rawValue: assignment.providerID),
                  let baseProvider = registry.provider(for: providerID) else { continue }
            let key = VoiceProviderKey(providerID: assignment.providerID, voiceID: assignment.voiceID)
            newProviders[key] = configuredProvider(
                baseProvider,
                voiceID: assignment.voiceID,
                languageCode: assignment.languageCode.isEmpty
                    ? languageCode(for: providerID, lang: lang)
                    : assignment.languageCode
            )
        }

        // Always ensure a global default provider for the active Settings voice is available.
        if let base = registry.provider(for: settings.selectedProviderID) {
            let (vid, lcode) = globalDefaultVoice(for: settings.selectedProviderID)
            let key = VoiceProviderKey(providerID: settings.selectedProviderID.rawValue, voiceID: vid)
            if newProviders[key] == nil {
                newProviders[key] = configuredProvider(base, voiceID: vid, languageCode: lcode)
            }
        }

        voiceProviders = newProviders
    }

    func globalDefaultVoice(for providerID: TTSProviderID) -> (voiceID: String, languageCode: String) {
        switch providerID {
        case .apple:
            return ("default", settings.subtitleLanguage.avSpeechLanguage)
        case .googleCloud:
            return (settings.googleVoiceID, settings.subtitleLanguage.googleLanguageCode)
        case .azureNeural:
            return (settings.azureVoiceID, settings.subtitleLanguage.azureLanguageCode)
        }
    }

    func languageCode(for providerID: TTSProviderID, lang: SubtitleLanguage) -> String {
        switch providerID {
        case .apple: return lang.avSpeechLanguage
        case .googleCloud: return lang.googleLanguageCode
        case .azureNeural: return lang.azureLanguageCode
        }
    }

    /// Convert legacy `female_ru` / `male_ru` Apple assignments into concrete
    /// AVSpeechSynthesisVoice identifiers via deterministic round-robin so
    /// different characters get different installed voices.
    func resolveSoftAppleVoiceAssignments() {
        let langPrefix = String(settings.subtitleLanguage.avSpeechLanguage.prefix(2))
        let installed = AppleTTSProvider.installedVoices(languagePrefix: langPrefix)
        let infos = installed.map { AppleTTSProvider.voiceInfo(from: $0) }
        guard !infos.isEmpty else { return }

        let snap = voiceMapping.snapshot()
        var groups: [VoiceAssignment: [String]] = [:]
        for (name, assignment) in snap.table {
            guard assignment.providerID == "apple",
                  !AppleVoiceAssigner.isConcreteIdentifier(assignment.voiceID) else { continue }
            groups[assignment, default: []].append(name)
        }

        let narratorSoft = voiceMapping.narrator.providerID == "apple"
            && !AppleVoiceAssigner.isConcreteIdentifier(voiceMapping.narrator.voiceID)
        let narratorKey = "__narrator__"

        var softNames: [String] = []
        var hints: [String: AppleVoiceGenderHint] = [:]
        var repToGroup: [String: VoiceAssignment] = [:]

        for (assignment, names) in groups {
            let rep = names.sorted().first!
            softNames.append(rep)
            hints[rep] = assignment.gender != .unspecified
                ? assignment.gender
                : AppleVoiceAssigner.genderHint(from: assignment.voiceID)
            repToGroup[rep] = assignment
        }
        if narratorSoft {
            softNames.append(narratorKey)
            hints[narratorKey] = voiceMapping.narrator.gender != .unspecified
                ? voiceMapping.narrator.gender
                : AppleVoiceAssigner.genderHint(from: voiceMapping.narrator.voiceID)
        }

        guard !softNames.isEmpty else { return }

        let assigned = AppleVoiceAssigner.assign(
            names: softNames, genderHints: hints, voices: infos
        )
        let infoByID = Dictionary(uniqueKeysWithValues: infos.map { ($0.identifier, $0) })

        for (rep, identifier) in assigned {
            guard let info = infoByID[identifier] else { continue }
            let catalog = CatalogVoice(
                providerID: "apple",
                identifier: info.identifier,
                name: info.name,
                languageCode: info.language,
                qualityRank: VoiceTier.appleQualityRank(info.qualityRank),
                gender: info.gender
            )
            let label: String
            if rep == narratorKey {
                label = "Narrator"
            } else if let old = repToGroup[rep],
                      let short = old.displayName.split(separator: "(").first {
                label = short.trimmingCharacters(in: .whitespaces)
            } else {
                label = rep.capitalized
            }
            let newAssignment = VoiceAssignment(from: catalog, label: label)
            if rep == narratorKey {
                voiceMapping.narrator = newAssignment
            } else if let old = repToGroup[rep], let aliases = groups[old] {
                for name in aliases {
                    voiceMapping.setAssignment(newAssignment, for: name)
                }
            }
        }
        persistVoiceMappingOnly()
    }

    private func configuredProvider(
        _ provider: any TTSProvider,
        voiceID: String,
        languageCode: String
    ) -> any TTSProvider {
        switch provider {
        case let p as AppleTTSProvider:
            let clone = AppleTTSProvider()
            clone.speakingRateMultiplier = p.speakingRateMultiplier
            let langPrefix = String(languageCode.prefix(2))
            if AppleVoiceAssigner.isConcreteIdentifier(voiceID),
               clone.selectVoice(identifier: voiceID) {
                // ok
            } else if AppleVoiceAssigner.isConcreteIdentifier(voiceID) {
                clone.selectedVoice = clone.bestVoice(language: langPrefix)
            } else if voiceID == "default" {
                clone.selectedVoice = clone.bestVoice(language: langPrefix)
            } else {
                clone.selectedVoice = clone.bestVoice(language: langPrefix)
                clone.applyGenderHint(voiceID, languagePrefix: langPrefix)
            }
            return clone
        case let p as GoogleCloudTTSProvider:
            let clone = GoogleCloudTTSProvider(
                http: URLSessionHTTPClient(),
                voiceName: voiceID,
                languageCode: languageCode.isEmpty
                    ? (GoogleCloudTTSProvider.localePrefix(from: voiceID) ?? settings.subtitleLanguage.googleLanguageCode)
                    : languageCode,
                speakingRate: p.speakingRate,
                pitch: p.pitch
            )
            clone.apiKey = p.apiKey
            return clone
        case let p as AzureNeuralTTSProvider:
            let clone = AzureNeuralTTSProvider(
                http: URLSessionHTTPClient(),
                region: p.region,
                voiceName: voiceID,
                languageCode: languageCode.isEmpty
                    ? (AzureNeuralTTSProvider.localePrefix(from: voiceID) ?? settings.subtitleLanguage.azureLanguageCode)
                    : languageCode,
                speakingRate: p.speakingRate,
                pitch: p.pitch
            )
            clone.subscriptionKey = p.subscriptionKey
            return clone
        default:
            return provider
        }
    }

    func persistVoiceMappingOnly() {
        if let data = try? JSONEncoder().encode(voiceMapping.snapshot()) {
            UserDefaults.standard.set(data, forKey: "VoiceMapping_v1")
        }
    }

    func saveVoiceMapping() {
        persistVoiceMappingOnly()
        rebuildVoiceProviders()
    }

    /// Installed Apple voices for the current subtitle language (for UI picker).
    func appleVoicesForSubtitleLanguage() -> [AppleVoiceInfo] {
        let lang = String(settings.subtitleLanguage.avSpeechLanguage.prefix(2))
        let infos = AppleTTSProvider.installedVoices(languagePrefix: lang)
            .map { AppleTTSProvider.voiceInfo(from: $0) }
        return AppleVoiceAssigner.sortedForPicker(infos)
    }

    // MARK: - Catalogs

    func makeAppleCatalog() -> AppleVoiceCatalog {
        AppleVoiceCatalog()
    }

    func makeGoogleCatalog() -> GoogleVoiceCatalog {
        let cat = GoogleVoiceCatalog(http: URLSessionHTTPClient())
        cat.apiKey = try? keychain.get(.googleAPIKey)
        return cat
    }

    func makeAzureCatalog() -> AzureVoiceCatalog {
        let cat = AzureVoiceCatalog(http: URLSessionHTTPClient(), region: settings.azureRegion)
        cat.subscriptionKey = try? keychain.get(.azureAPIKey)
        return cat
    }

    func catalog(for providerID: TTSProviderID) -> any VoiceCatalog {
        switch providerID {
        case .apple: return makeAppleCatalog()
        case .googleCloud: return makeGoogleCatalog()
        case .azureNeural: return makeAzureCatalog()
        }
    }

    func configuredProviderIDs() -> [TTSProviderID] {
        var ids: [TTSProviderID] = [.apple]
        if let key = try? keychain.get(.googleAPIKey), !key.isEmpty {
            ids.append(.googleCloud)
        }
        if let key = try? keychain.get(.azureAPIKey), !key.isEmpty, !settings.azureRegion.isEmpty {
            ids.append(.azureNeural)
        }
        return ids
    }

    /// Derive (or refresh) the internal default cloud voice for unknown/narrator fallback.
    /// Also activates the selected provider slice and fills any missing character assignments.
    func ensureDefaultCloudVoice() async {
        await switchActiveProvider()
    }

    /// Activate `settings.selectedProviderID`, keep other providers' slices intact,
    /// auto-assign missing characters (best tier for subtitle language + gender),
    /// and refresh Settings default cloud voice IDs.
    func switchActiveProvider() async {
        let pid = settings.selectedProviderID
        let missing = voiceMapping.activateProvider(pid.rawValue)
        let code = languageCode(for: pid, lang: settings.subtitleLanguage)
        let voices = (try? await catalog(for: pid).voices(languageCode: code)) ?? []

        // Narrator must belong to the active provider.
        if voiceMapping.narrator.providerID != pid.rawValue
            || voiceMapping.narrator.voiceID == "default" {
            if let best = VoiceCatalogSort.best(in: voices, preferring: .female) {
                voiceMapping.narrator = VoiceAssignment(from: best, label: "Narrator")
            } else {
                let fallback = VoiceMapping.gtaVIPreset(providerID: pid)
                voiceMapping.narrator = fallback.narrator
            }
        }

        // Characters present on other providers but missing here → auto-assign.
        for name in missing {
            let prefer = genderHintAcrossProviders(for: name) ?? .female
            if let best = VoiceCatalogSort.best(in: voices, preferring: prefer) {
                voiceMapping.setAssignment(
                    VoiceAssignment(from: best, label: name.capitalized),
                    for: name
                )
            }
        }

        // Empty active table → seed GTA VI preset for this provider only.
        if voiceMapping.allMappedNames.isEmpty {
            let preset: VoiceMapping
            if !voices.isEmpty {
                preset = VoiceMapping.gtaVIPreset(from: voices, providerID: pid.rawValue)
            } else {
                preset = VoiceMapping.gtaVIPreset(providerID: pid)
            }
            if let slice = preset.snapshot().providers[pid.rawValue] {
                voiceMapping.replaceActiveSlice(slice)
            }
        }

        // Settings default cloud voice ID for synthesis fallback.
        if pid == .googleCloud || pid == .azureNeural, !voices.isEmpty {
            let currentID = pid == .googleCloud ? settings.googleVoiceID : settings.azureVoiceID
            let currentMatches = voices.contains {
                $0.identifier == currentID && VoiceCatalogSort.matchesLanguage($0.languageCode, code)
            }
            if !currentMatches,
               let best = VoiceCatalogSort.best(in: voices, preferring: .male) {
                if pid == .googleCloud {
                    settings.googleVoiceID = best.identifier
                } else {
                    settings.azureVoiceID = best.identifier
                }
                settingsStore.save(settings)
            }
        }

        saveVoiceMapping()
        applyAPIKeys()
        rebuildVoiceProviders()
    }

    /// Prefer gender from another provider's assignment for the same character.
    private func genderHintAcrossProviders(for name: String) -> VoiceGender? {
        let key = normalizeCharacterName(name)
        let snap = voiceMapping.snapshot()
        for (pid, slice) in snap.providers where pid != snap.activeProviderID {
            if let a = slice.table[key], a.gender != .unspecified { return a.gender }
        }
        // Known GTA VI defaults
        if GTAVIPreset.luciaNames.contains(where: { normalizeCharacterName($0) == key }) {
            return .female
        }
        if GTAVIPreset.jasonNames.contains(where: { normalizeCharacterName($0) == key }) {
            return .male
        }
        return nil
    }

    /// Auto-assign a voice for an unknown speaker: best tier for subtitle language,
    /// gender alternates based on how many mapped voices already lean male/female.
    func autoAssignVoice(for name: String) async {
        let pid = settings.selectedProviderID
        let code = languageCode(for: pid, lang: settings.subtitleLanguage)
        let voices = (try? await catalog(for: pid).voices(languageCode: code)) ?? []
        let mapped = voiceMapping.allMappedNames.map(\.assignment)
        let femaleCount = mapped.filter { $0.gender == .female }.count
        let maleCount = mapped.filter { $0.gender == .male }.count
        let prefer: VoiceGender = femaleCount <= maleCount ? .female : .male
        guard let best = VoiceCatalogSort.best(in: voices, preferring: prefer) else { return }
        voiceMapping.setAssignment(VoiceAssignment(from: best, label: name), for: name)
        saveVoiceMapping()
    }

    /// Re-filter assignments when subtitle language changes; auto-replace mismatched voices.
    func reassignVoicesForCurrentLanguage() async {
        let lang = settings.subtitleLanguage
        var byProvider: [String: [CatalogVoice]] = [:]
        for id in configuredProviderIDs() {
            let code: String
            switch id {
            case .apple: code = lang.avSpeechLanguage
            case .googleCloud: code = lang.googleLanguageCode
            case .azureNeural: code = lang.azureLanguageCode
            }
            if let voices = try? await catalog(for: id).voices(languageCode: code) {
                byProvider[id.rawValue] = voices
            }
        }
        // Also load active provider even if not in "configured" (Apple always is).
        let active = settings.selectedProviderID
        if byProvider[active.rawValue] == nil {
            let code = languageCode(for: active, lang: lang)
            byProvider[active.rawValue] = (try? await catalog(for: active).voices(languageCode: code)) ?? []
        }

        let result = VoiceLanguageReassigner.reassign(
            mapping: voiceMapping,
            voicesByProvider: byProvider,
            wantedLanguage: languageCode(for: active, lang: lang)
        )
        if result.replacedCount > 0 {
            // Only replace the active provider slice — keep other providers intact.
            voiceMapping.replaceActiveSlice(
                ProviderVoiceSlice(narrator: result.narrator, table: result.table)
            )
            let langLabel = result.note ?? lang.displayName
            settings.voiceLanguageNote = String(
                format: NSLocalizedString("Updated %d voice(s) for %@", bundle: .main, comment: ""),
                result.replacedCount, langLabel
            )
            settingsStore.save(settings)
            saveVoiceMapping()
        } else {
            settings.voiceLanguageNote = nil
            settingsStore.save(settings)
        }

        // Keep global Settings default voice in the current language when possible.
        if let googleVoices = byProvider["google_cloud"],
           !VoiceCatalogSort.matchesLanguage(
               GoogleCloudTTSProvider.localePrefix(from: settings.googleVoiceID) ?? "",
               lang.googleLanguageCode
           ),
           let best = VoiceCatalogSort.best(in: googleVoices, preferring: .male) {
            settings.googleVoiceID = best.identifier
        }
        if let azureVoices = byProvider["azure_neural"],
           !VoiceCatalogSort.matchesLanguage(
               AzureNeuralTTSProvider.localePrefix(from: settings.azureVoiceID) ?? "",
               lang.azureLanguageCode
           ),
           let best = VoiceCatalogSort.best(in: azureVoices, preferring: .male) {
            settings.azureVoiceID = best.identifier
        }
        settingsStore.save(settings)
        applyAPIKeys()
        rebuildVoiceProviders()
    }
}

// MARK: - AppleTTSProvider gender hint (legacy soft IDs)

extension AppleTTSProvider {
    /// Pick the best installed voice of the given gender for `languagePrefix`.
    func applyGenderHint(_ hint: String, languagePrefix: String = "ru") {
        let voices = Self.installedVoices(languagePrefix: languagePrefix)
        guard !voices.isEmpty else { return }
        let want = AppleVoiceAssigner.genderHint(from: hint)
        let genderVoices: [AVSpeechSynthesisVoice]
        switch want {
        case .female:
            genderVoices = voices.filter { $0.gender == .female }
        case .male:
            genderVoices = voices.filter { $0.gender == .male }
        case .unspecified:
            genderVoices = voices
        }
        let pool = genderVoices.isEmpty ? voices : genderVoices
        let ranked = pool.sorted { Self.qualityRank($0.quality) > Self.qualityRank($1.quality) }
        if let voice = ranked.first { selectedVoice = voice }
    }
}
