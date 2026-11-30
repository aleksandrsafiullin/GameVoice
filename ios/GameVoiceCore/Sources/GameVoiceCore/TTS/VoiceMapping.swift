import Foundation

// MARK: - Voice assignment

/// A specific voice within a provider, e.g. ("google_cloud", "ru-RU-Neural2-A").
/// For Apple TTS, `voiceID` SHOULD be a concrete `AVSpeechSynthesisVoice.identifier`
/// (e.g. `com.apple.voice.compact.ru-RU.Milena`). Legacy gender hints
/// (`female_ru` / `male_ru`) are still accepted and auto-resolved to distinct
/// installed identifiers at runtime.
public struct VoiceAssignment: Codable, Equatable, Hashable {
    public let providerID: String    // TTSProviderID.rawValue
    public let voiceID: String       // provider-specific voice identifier
    public let displayName: String   // human-readable, e.g. "Svetlana (Azure)"

    public init(providerID: String, voiceID: String, displayName: String) {
        self.providerID = providerID
        self.voiceID = voiceID
        self.displayName = displayName
    }
}

// MARK: - Well-known GTA VI character voice presets

public enum GTAVIPreset {
    // Character names (both Russian and Latin transliterations recognized)
    public static let luciaNames  = ["Лусия", "Lucia", "Луcия"]  // common OCR variants
    public static let jasonNames  = ["Джейсон", "Jason", "Джeйсон"]

    // Apple TTS: voiceID encodes gender; AppleTTSProvider resolves at runtime
    public static let appleAssignments: [(names: [String], assignment: VoiceAssignment)] = [
        (luciaNames,  VoiceAssignment(providerID: "apple", voiceID: "female_ru", displayName: "Lucia (Apple, Female)")),
        (jasonNames,  VoiceAssignment(providerID: "apple", voiceID: "male_ru",   displayName: "Jason (Apple, Male)")),
    ]
    public static let appleNarrator = VoiceAssignment(providerID: "apple", voiceID: "female_ru", displayName: "Narrator (Apple, Female)")

    // Google Cloud TTS — Chirp 3 HD voices for Russian
    // ru-RU has NO Neural2 voices. Chirp 3 HD and Wavenet are the only options.
    // Source: https://cloud.google.com/text-to-speech/docs/list-voices-and-types
    // Source: https://cloud.google.com/text-to-speech/docs/chirp3-hd
    public static let googleAssignments: [(names: [String], assignment: VoiceAssignment)] = [
        (luciaNames,  VoiceAssignment(providerID: "google_cloud", voiceID: "ru-RU-Chirp3-HD-Aoede",  displayName: "Lucia (Google Chirp3-HD Aoede, Female)")),
        (jasonNames,  VoiceAssignment(providerID: "google_cloud", voiceID: "ru-RU-Chirp3-HD-Charon", displayName: "Jason (Google Chirp3-HD Charon, Male)")),
    ]
    public static let googleNarrator = VoiceAssignment(providerID: "google_cloud", voiceID: "ru-RU-Chirp3-HD-Kore", displayName: "Narrator (Google Chirp3-HD Kore, Female)")

    // Azure Neural TTS — real ru-RU Neural voices
    // Source: https://learn.microsoft.com/en-us/azure/ai-services/speech-service/language-support
    // SvetlanaNeural: Female, DariyaNeural: Female, DmitryNeural: Male
    public static let azureAssignments: [(names: [String], assignment: VoiceAssignment)] = [
        (luciaNames,  VoiceAssignment(providerID: "azure_neural", voiceID: "ru-RU-SvetlanaNeural", displayName: "Lucia (Azure Svetlana, Female)")),
        (jasonNames,  VoiceAssignment(providerID: "azure_neural", voiceID: "ru-RU-DmitryNeural",   displayName: "Jason (Azure Dmitry, Male)")),
    ]
    public static let azureNarrator = VoiceAssignment(providerID: "azure_neural", voiceID: "ru-RU-DariyaNeural", displayName: "Narrator (Azure Dariya, Female)")
}

// MARK: - Voice mapping table

/// Maps (normalized) speaker names to voice assignments.
/// Thread-safe via NSLock for read/write.
public final class VoiceMapping: @unchecked Sendable {
    public var narrator: VoiceAssignment
    private var table: [String: VoiceAssignment]  // normalized name → assignment
    private let lock = NSLock()

    // Speakers seen but not yet mapped (session auto-learn)
    private var _unknownSpeakers: [String] = []

    public init(narrator: VoiceAssignment, initialTable: [String: VoiceAssignment] = [:]) {
        self.narrator = narrator
        self.table = initialTable
    }

    // MARK: - Lookup

    /// Return the voice assignment for a speaker name.
    /// Uses fuzzy matching (threshold 0.80) so OCR jitter in names still matches.
    /// Falls back to `narrator` for nil speaker or unknown names.
    public func assignment(for speaker: String?) -> VoiceAssignment {
        guard let name = speaker, !name.isEmpty else { return narrator }
        lock.lock(); defer { lock.unlock() }

        let normalized = normalizeCharacterName(name)

        // Exact normalized match
        if let hit = table[normalized] { return hit }

        // Fuzzy match
        var best: (VoiceAssignment, Double)?
        for (key, assignment) in table {
            let sim = characterNameSimilarity(normalized, key)
            if sim >= 0.80 {
                if best == nil || sim > best!.1 { best = (assignment, sim) }
            }
        }
        if let (assignment, _) = best { return assignment }

        // Unknown — record for auto-learn
        if !_unknownSpeakers.contains(where: { normalizeCharacterName($0) == normalized }) {
            _unknownSpeakers.append(name)
        }
        return narrator
    }

    // MARK: - Table management

    public func setAssignment(_ assignment: VoiceAssignment, for speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        let key = normalizeCharacterName(speakerName)
        // No-op if the same assignment is already stored (prevents duplicate entries
        // when LoadPreset is tapped more than once).
        if table[key] == assignment { return }
        table[key] = assignment
        // Remove from unknown if now mapped
        _unknownSpeakers.removeAll { normalizeCharacterName($0) == key }
    }

    public func removeAssignment(for speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        table.removeValue(forKey: normalizeCharacterName(speakerName))
    }

    /// Returns one entry per unique VoiceAssignment, using the alphabetically first
    /// normalized name as the canonical display name.  This ensures aliases (e.g.
    /// "лусия" and "lucia") don't create duplicate rows in the UI.
    public var allMappedNames: [(normalizedName: String, assignment: VoiceAssignment)] {
        lock.lock(); defer { lock.unlock() }
        // Group by assignment, pick the first (alphabetically) key per group.
        var byAssignment: [VoiceAssignment: String] = [:]
        for (name, assignment) in table.sorted(by: { $0.key < $1.key }) {
            if byAssignment[assignment] == nil { byAssignment[assignment] = name }
        }
        return byAssignment.map { ($0.value, $0.key) }.sorted { $0.0 < $1.0 }
    }

    // MARK: - Auto-learn

    public var unknownSpeakers: [String] {
        lock.lock(); defer { lock.unlock() }
        return _unknownSpeakers
    }

    public func clearUnknown() {
        lock.lock(); defer { lock.unlock() }
        _unknownSpeakers.removeAll()
    }

    // MARK: - Preset factory

    public static func gtaVIPreset(providerID: TTSProviderID) -> VoiceMapping {
        // All alias names are stored so cross-script lookups work (e.g. the table contains
        // both "лусия" and "lucia" so both Cyrillic and Latin spellings hit exact matches,
        // since "лусия" ≁ "lucia" across scripts via fuzzy similarity alone).
        // Duplicates in allMappedNames are suppressed by deduplication on VoiceAssignment
        // identity (see allMappedNames implementation).
        switch providerID {
        case .apple:
            var tbl: [String: VoiceAssignment] = [:]
            for (names, assignment) in GTAVIPreset.appleAssignments {
                for name in names { tbl[normalizeCharacterName(name)] = assignment }
            }
            return VoiceMapping(narrator: GTAVIPreset.appleNarrator, initialTable: tbl)
        case .googleCloud:
            var tbl: [String: VoiceAssignment] = [:]
            for (names, assignment) in GTAVIPreset.googleAssignments {
                for name in names { tbl[normalizeCharacterName(name)] = assignment }
            }
            return VoiceMapping(narrator: GTAVIPreset.googleNarrator, initialTable: tbl)
        case .azureNeural:
            var tbl: [String: VoiceAssignment] = [:]
            for (names, assignment) in GTAVIPreset.azureAssignments {
                for name in names { tbl[normalizeCharacterName(name)] = assignment }
            }
            return VoiceMapping(narrator: GTAVIPreset.azureNarrator, initialTable: tbl)
        }
    }

    // MARK: - Persistence

    public struct Snapshot: Codable {
        public var narrator: VoiceAssignment
        public var table: [String: VoiceAssignment]
    }

    public func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(narrator: narrator, table: table)
    }

    public convenience init(snapshot: Snapshot) {
        self.init(narrator: snapshot.narrator, initialTable: snapshot.table)
    }
}
