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
    func rebuildVoiceProviders() {
        guard let registry = ttsRegistry else { return }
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
            // Clone provider with the right voice configured
            newProviders[key] = configuredProvider(baseProvider, voiceID: assignment.voiceID)
        }
        voiceProviders = newProviders
    }

    private func configuredProvider(_ provider: any TTSProvider, voiceID: String) -> any TTSProvider {
        switch provider {
        case let p as AppleTTSProvider:
            let clone = AppleTTSProvider()
            // 1. Set language from subtitle language (not hardcoded Russian)
            let bcp47 = settings.subtitleLanguage.avSpeechLanguage
            clone.selectedVoice = clone.bestVoice(language: String(bcp47.prefix(2)))
            // 2. Optionally refine with gender hint (for character voice overrides)
            clone.applyGenderHint(voiceID)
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
}

// MARK: - AppleTTSProvider gender hint

extension AppleTTSProvider {
    /// Pick the best installed ru-RU voice of the given gender.
    func applyGenderHint(_ hint: String) {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
        guard !voices.isEmpty else { return }
        let wantFemale = hint.contains("female")
        // AVSpeechSynthesisVoice doesn't expose gender directly; use name heuristics
        let genderVoices = voices.filter { v in
            let name = v.name.lowercased()
            if wantFemale {
                return name.contains("milena") || name.contains("katya") ||
                       name.contains("svetlana") || name.contains("oksana") ||
                       !name.contains("yuri") && !name.contains("юрий") && !name.contains("dmitr")
            } else {
                return name.contains("yuri") || name.contains("юрий") ||
                       name.contains("dmitr") || name.contains("alexander")
            }
        }
        let ranked = (genderVoices.isEmpty ? voices : genderVoices).sorted {
            qualityRankPublic($0.quality) > qualityRankPublic($1.quality)
        }
        if let voice = ranked.first { selectedVoice = voice }
    }

    private func qualityRankPublic(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        case .default: return 1
        @unknown default: return 0
        }
    }
}
