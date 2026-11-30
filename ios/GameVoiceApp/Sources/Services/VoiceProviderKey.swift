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

        for assignment in allAssignments {
            guard let providerID = TTSProviderID(rawValue: assignment.providerID),
                  let baseProvider = registry.provider(for: providerID) else { continue }
            let key = VoiceProviderKey(providerID: assignment.providerID, voiceID: assignment.voiceID)
            newProviders[key] = configuredProvider(baseProvider, voiceID: assignment.voiceID)
        }
        voiceProviders = newProviders
    }

    /// Convert legacy `female_ru` / `male_ru` Apple assignments into concrete
    /// AVSpeechSynthesisVoice identifiers via deterministic round-robin so
    /// different characters get different installed voices.
    /// Aliases that share the same soft assignment receive the same concrete ID.
    func resolveSoftAppleVoiceAssignments() {
        let langPrefix = String(settings.subtitleLanguage.avSpeechLanguage.prefix(2))
        let installed = AppleTTSProvider.installedVoices(languagePrefix: langPrefix)
        let infos = installed.map { AppleTTSProvider.voiceInfo(from: $0) }
        guard !infos.isEmpty else { return }

        let snap = voiceMapping.snapshot()
        // Group alias names by their shared soft VoiceAssignment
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
            hints[rep] = AppleVoiceAssigner.genderHint(from: assignment.voiceID)
            repToGroup[rep] = assignment
        }
        if narratorSoft {
            softNames.append(narratorKey)
            hints[narratorKey] = AppleVoiceAssigner.genderHint(from: voiceMapping.narrator.voiceID)
        }

        guard !softNames.isEmpty else { return }

        let assigned = AppleVoiceAssigner.assign(
            names: softNames, genderHints: hints, voices: infos
        )
        let infoByID = Dictionary(uniqueKeysWithValues: infos.map { ($0.identifier, $0) })

        for (rep, identifier) in assigned {
            guard let info = infoByID[identifier] else { continue }
            let display = "\(info.name) (\(qualityLabel(info.qualityRank)), \(genderLabel(info.gender)))"
            let newAssignment = VoiceAssignment(
                providerID: "apple", voiceID: identifier, displayName: display
            )
            if rep == narratorKey {
                voiceMapping.narrator = newAssignment
            } else if let old = repToGroup[rep], let aliases = groups[old] {
                for name in aliases {
                    voiceMapping.setAssignment(newAssignment, for: name)
                }
            }
        }
        if let data = try? JSONEncoder().encode(voiceMapping.snapshot()) {
            UserDefaults.standard.set(data, forKey: "VoiceMapping_v1")
        }
    }

    private func qualityLabel(_ rank: Int) -> String {
        switch rank {
        case 3: return "Premium"
        case 2: return "Enhanced"
        default: return "Default"
        }
    }

    private func genderLabel(_ g: AppleVoiceGenderHint) -> String {
        switch g {
        case .female: return "Female"
        case .male: return "Male"
        case .unspecified: return "Any"
        }
    }

    private func configuredProvider(_ provider: any TTSProvider, voiceID: String) -> any TTSProvider {
        switch provider {
        case is AppleTTSProvider:
            let clone = AppleTTSProvider()
            let langPrefix = String(settings.subtitleLanguage.avSpeechLanguage.prefix(2))
            if AppleVoiceAssigner.isConcreteIdentifier(voiceID),
               clone.selectVoice(identifier: voiceID) {
                // Concrete identifier installed — use it.
            } else if AppleVoiceAssigner.isConcreteIdentifier(voiceID) {
                // Identifier was persisted but is no longer installed → language fallback
                clone.selectedVoice = clone.bestVoice(language: langPrefix)
            } else {
                // Legacy gender hint
                clone.selectedVoice = clone.bestVoice(language: langPrefix)
                clone.applyGenderHint(voiceID, languagePrefix: langPrefix)
            }
            return clone
        case let p as GoogleCloudTTSProvider:
            let clone = GoogleCloudTTSProvider(http: URLSessionHTTPClient())
            clone.apiKey = p.apiKey
            clone.speakingRate = p.speakingRate
            clone.pitch = p.pitch
            if let voice = GoogleCloudTTSProvider.Voice(rawValue: voiceID) {
                clone.selectedVoice = voice
            }
            return clone
        case let p as AzureNeuralTTSProvider:
            let clone = AzureNeuralTTSProvider(http: URLSessionHTTPClient(), region: p.region)
            clone.subscriptionKey = p.subscriptionKey
            clone.region = p.region
            clone.speakingRate = p.speakingRate
            clone.pitch = p.pitch
            if let voice = AzureNeuralTTSProvider.Voice(rawValue: voiceID) {
                clone.selectedVoice = voice
            }
            return clone
        default:
            return provider
        }
    }

    func saveVoiceMapping() {
        if let data = try? JSONEncoder().encode(voiceMapping.snapshot()) {
            UserDefaults.standard.set(data, forKey: "VoiceMapping_v1")
        }
        rebuildVoiceProviders()
    }

    /// Installed Apple voices for the current subtitle language (for UI picker).
    /// Sorted premium → enhanced → default, then by name.
    func appleVoicesForSubtitleLanguage() -> [AppleVoiceInfo] {
        let lang = String(settings.subtitleLanguage.avSpeechLanguage.prefix(2))
        let infos = AppleTTSProvider.installedVoices(languagePrefix: lang)
            .map { AppleTTSProvider.voiceInfo(from: $0) }
        return AppleVoiceAssigner.sortedForPicker(infos)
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
