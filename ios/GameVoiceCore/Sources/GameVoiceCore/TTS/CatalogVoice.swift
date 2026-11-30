import Foundation

// MARK: - Unified catalog voice (Apple / Google / Azure)

public enum VoiceGender: String, Equatable, Codable, Hashable {
    case female
    case male
    case unspecified
}

/// One selectable TTS voice from any provider.
public struct CatalogVoice: Equatable, Hashable, Codable {
    public let providerID: String
    public let identifier: String
    public let name: String
    public let languageCode: String
    /// Higher is better: Chirp3/Premium=4, Neural2/Studio/Enhanced=3, WaveNet=2, Standard/Default=1
    public let qualityRank: Int
    public let gender: VoiceGender

    public init(providerID: String, identifier: String, name: String,
                languageCode: String, qualityRank: Int, gender: VoiceGender) {
        self.providerID = providerID
        self.identifier = identifier
        self.name = name
        self.languageCode = languageCode
        self.qualityRank = qualityRank
        self.gender = gender
    }

    /// Short human badge for UI (not a localization key — UI maps rank → localized string).
    public var qualityKey: String {
        switch qualityRank {
        case 4: return "premium"
        case 3: return "enhanced"
        case 2: return "wavenet"
        default: return "default"
        }
    }
}

// MARK: - Tier helpers (shared by catalogs)

public enum VoiceTier {
    /// Google name → tier rank.
    public static func googleQualityRank(voiceName: String) -> Int {
        let n = voiceName.lowercased()
        if n.contains("chirp3") || n.contains("chirp-3") { return 4 }
        if n.contains("neural2") || n.contains("studio") { return 3 }
        if n.contains("wavenet") { return 2 }
        return 1
    }

    public static func azureQualityRank(voiceType: String?, shortName: String) -> Int {
        let t = (voiceType ?? "").lowercased()
        let n = shortName.lowercased()
        if t.contains("neural") || n.contains("neural") { return 3 }
        if n.contains("wavenet") { return 2 }
        return 1
    }

    public static func appleQualityRank(_ raw: Int) -> Int {
        // Map AVSpeech 1/2/3 → our scale (default=1, enhanced=3, premium=4)
        switch raw {
        case 3: return 4
        case 2: return 3
        default: return 1
        }
    }

    public static func gender(fromSSML _g: String?) -> VoiceGender {
        switch (_g ?? "").uppercased() {
        case "FEMALE": return .female
        case "MALE": return .male
        default: return .unspecified
        }
    }

    public static func gender(fromAzure _g: String?) -> VoiceGender {
        switch (_g ?? "").lowercased() {
        case "female": return .female
        case "male": return .male
        default: return .unspecified
        }
    }
}

// MARK: - VoiceCatalog protocol

public protocol VoiceCatalog: Sendable {
    var providerID: String { get }
    /// Whether this catalog can be used (key/region present, etc.).
    var isConfigured: Bool { get }
    /// Voices for a BCP-47 language code (e.g. "en-US", "ru-RU"). May hit network.
    func voices(languageCode: String) async throws -> [CatalogVoice]
}

// MARK: - Sorting / filtering (provider-agnostic)

public enum VoiceCatalogSort {
    public enum GenderFilter: String, CaseIterable, Equatable {
        case all, male, female
    }

    public static func sortedByQualityThenName(_ voices: [CatalogVoice]) -> [CatalogVoice] {
        voices.sorted { a, b in
            if a.qualityRank != b.qualityRank { return a.qualityRank > b.qualityRank }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    public static func filter(_ voices: [CatalogVoice], by filter: GenderFilter) -> [CatalogVoice] {
        switch filter {
        case .all: return voices
        case .male: return voices.filter { $0.gender == .male }
        case .female: return voices.filter { $0.gender == .female }
        }
    }

    public static func best(
        in voices: [CatalogVoice],
        preferring gender: VoiceGender,
        excluding: Set<String> = []
    ) -> CatalogVoice? {
        guard !voices.isEmpty else { return nil }
        let available = voices.filter { !excluding.contains($0.identifier) }
        let poolBase = available.isEmpty ? voices : available
        let preferred: [CatalogVoice]
        switch gender {
        case .female: preferred = poolBase.filter { $0.gender == .female }
        case .male: preferred = poolBase.filter { $0.gender == .male }
        case .unspecified: preferred = poolBase
        }
        let pool = preferred.isEmpty ? poolBase : preferred
        return sortedByQualityThenName(pool).first
    }

    public static func gtaPreset(voices: [CatalogVoice]) -> (lucia: CatalogVoice?, jason: CatalogVoice?, narrator: CatalogVoice?) {
        let lucia = best(in: voices, preferring: .female)
        let jason = best(in: voices, preferring: .male)
        var used = Set<String>()
        if let id = lucia?.identifier { used.insert(id) }
        if let id = jason?.identifier { used.insert(id) }
        let narrator = best(in: voices, preferring: .unspecified, excluding: used)
        return (lucia, jason, narrator)
    }

    /// Language-code prefix match (en-US matches en, en-US, en-GB loosely via hasPrefix on primary tag).
    public static func matchesLanguage(_ voiceLang: String, _ wanted: String) -> Bool {
        let v = voiceLang.lowercased()
        let w = wanted.lowercased()
        if v == w { return true }
        let vp = v.split(separator: "-").first.map(String.init) ?? v
        let wp = w.split(separator: "-").first.map(String.init) ?? w
        return vp == wp
    }
}
