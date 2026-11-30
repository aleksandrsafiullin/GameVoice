import Foundation

// MARK: - Deterministic Apple voice assignment (identifier-based)
// Pure logic — no AVFoundation. App layer maps AVSpeechSynthesisVoice → AppleVoiceInfo.

public enum AppleVoiceGenderHint: String, Equatable, Codable {
    case female
    case male
    case unspecified
}

public struct AppleVoiceInfo: Equatable, Hashable {
    public let identifier: String
    public let name: String
    public let language: String
    /// 1 = default, 2 = enhanced, 3 = premium
    public let qualityRank: Int
    public let gender: AppleVoiceGenderHint

    public init(identifier: String, name: String, language: String,
                qualityRank: Int, gender: AppleVoiceGenderHint) {
        self.identifier = identifier
        self.name = name
        self.language = language
        self.qualityRank = qualityRank
        self.gender = gender
    }
}

public enum AppleVoiceAssigner {
    /// Legacy gender hints look like `female_ru` / `male_en` (no dots).
    /// Concrete AVSpeech identifiers look like `com.apple.voice.compact.ru-RU.Milena`.
    public static func isConcreteIdentifier(_ voiceID: String) -> Bool {
        voiceID.contains(".")
    }

    public static func genderHint(from voiceID: String) -> AppleVoiceGenderHint {
        let lower = voiceID.lowercased()
        if lower.contains("female") { return .female }
        if lower.contains("male") { return .male }
        return .unspecified
    }

    /// Stable djb2 hash so assignment is deterministic across process launches.
    public static func stableHash(_ s: String) -> Int {
        var h: UInt64 = 5381
        for b in s.utf8 {
            h = ((h << 5) &+ h) &+ UInt64(b)
        }
        return Int(h % UInt64(Int.max))
    }

    /// Round-robin distinct voice identifiers for `names`.
    /// Prefers gender match when possible; falls back to any unused voice;
    /// if every voice is used, wraps around. Deterministic for a given name set.
    public static func assign(
        names: [String],
        genderHints: [String: AppleVoiceGenderHint] = [:],
        voices: [AppleVoiceInfo]
    ) -> [String: String] {
        guard !voices.isEmpty, !names.isEmpty else { return [:] }
        let sortedVoices = voices.sorted { $0.identifier < $1.identifier }
        let sortedNames = names.sorted()
        var used = Set<String>()
        var result: [String: String] = [:]

        for name in sortedNames {
            let hint = genderHints[name] ?? .unspecified
            let preferred: [AppleVoiceInfo] = {
                guard hint != .unspecified else { return sortedVoices }
                let matched = sortedVoices.filter { $0.gender == hint }
                return matched.isEmpty ? sortedVoices : matched
            }()

            let start = stableHash(name) % preferred.count
            var chosen: AppleVoiceInfo?
            for offset in 0..<preferred.count {
                let candidate = preferred[(start + offset) % preferred.count]
                if !used.contains(candidate.identifier) {
                    chosen = candidate
                    break
                }
            }
            // All preferred taken — pick any unused from full list
            if chosen == nil {
                for v in sortedVoices where !used.contains(v.identifier) {
                    chosen = v
                    break
                }
            }
            // Everything used — wrap (reuse), still deterministic
            let voice = chosen ?? preferred[start]
            used.insert(voice.identifier)
            result[name] = voice.identifier
        }
        return result
    }
}
