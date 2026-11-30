import Foundation

// MARK: - Voice assignment

/// A specific voice within a provider.
/// `voiceID` is provider-specific (AVSpeech identifier, Google voice name, Azure ShortName).
public struct VoiceAssignment: Codable, Equatable, Hashable {
    public let providerID: String
    public let voiceID: String
    public let displayName: String
    public let gender: VoiceGender
    public let qualityRank: Int
    public let languageCode: String

    public init(
        providerID: String,
        voiceID: String,
        displayName: String,
        gender: VoiceGender = .unspecified,
        qualityRank: Int = 1,
        languageCode: String = ""
    ) {
        self.providerID = providerID
        self.voiceID = voiceID
        self.displayName = displayName
        self.gender = gender
        self.qualityRank = qualityRank
        self.languageCode = languageCode
    }

    public init(from catalog: CatalogVoice, label: String? = nil) {
        let name = label.map { "\($0) (\(catalog.name))" } ?? catalog.name
        self.init(
            providerID: catalog.providerID,
            voiceID: catalog.identifier,
            displayName: name,
            gender: catalog.gender,
            qualityRank: catalog.qualityRank,
            languageCode: catalog.languageCode
        )
    }

    private enum CodingKeys: String, CodingKey {
        case providerID, voiceID, displayName, gender, qualityRank, languageCode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        providerID = try c.decode(String.self, forKey: .providerID)
        voiceID = try c.decode(String.self, forKey: .voiceID)
        displayName = try c.decode(String.self, forKey: .displayName)
        gender = try c.decodeIfPresent(VoiceGender.self, forKey: .gender) ?? .unspecified
        qualityRank = try c.decodeIfPresent(Int.self, forKey: .qualityRank) ?? 1
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode) ?? ""
    }
}

// MARK: - Well-known GTA VI character names

public enum GTAVIPreset {
    public static let luciaNames  = ["Лусия", "Lucia", "Луcия"]
    public static let jasonNames  = ["Джейсон", "Jason", "Джeйсон"]

    // Legacy soft Apple IDs (resolved to concrete AVSpeech identifiers at runtime)
    public static let appleAssignments: [(names: [String], assignment: VoiceAssignment)] = [
        (luciaNames,  VoiceAssignment(providerID: "apple", voiceID: "female_ru", displayName: "Lucia (Apple, Female)", gender: .female)),
        (jasonNames,  VoiceAssignment(providerID: "apple", voiceID: "male_ru",   displayName: "Jason (Apple, Male)", gender: .male)),
    ]
    public static let appleNarrator = VoiceAssignment(
        providerID: "apple", voiceID: "female_ru", displayName: "Narrator (Apple, Female)", gender: .female
    )

    public static let googleAssignments: [(names: [String], assignment: VoiceAssignment)] = [
        (luciaNames,  VoiceAssignment(providerID: "google_cloud", voiceID: "ru-RU-Chirp3-HD-Aoede",  displayName: "Lucia (Google Chirp3-HD Aoede)", gender: .female, qualityRank: 4, languageCode: "ru-RU")),
        (jasonNames,  VoiceAssignment(providerID: "google_cloud", voiceID: "ru-RU-Chirp3-HD-Charon", displayName: "Jason (Google Chirp3-HD Charon)", gender: .male, qualityRank: 4, languageCode: "ru-RU")),
    ]
    public static let googleNarrator = VoiceAssignment(
        providerID: "google_cloud", voiceID: "ru-RU-Chirp3-HD-Kore",
        displayName: "Narrator (Google Chirp3-HD Kore)", gender: .female, qualityRank: 4, languageCode: "ru-RU"
    )

    public static let azureAssignments: [(names: [String], assignment: VoiceAssignment)] = [
        (luciaNames,  VoiceAssignment(providerID: "azure_neural", voiceID: "ru-RU-SvetlanaNeural", displayName: "Lucia (Azure Svetlana)", gender: .female, qualityRank: 3, languageCode: "ru-RU")),
        (jasonNames,  VoiceAssignment(providerID: "azure_neural", voiceID: "ru-RU-DmitryNeural",   displayName: "Jason (Azure Dmitry)", gender: .male, qualityRank: 3, languageCode: "ru-RU")),
    ]
    public static let azureNarrator = VoiceAssignment(
        providerID: "azure_neural", voiceID: "ru-RU-DariyaNeural",
        displayName: "Narrator (Azure Dariya)", gender: .female, qualityRank: 3, languageCode: "ru-RU"
    )
}

// MARK: - Voice mapping table

/// Maps (normalized) speaker names to voice assignments.
/// Thread-safe via NSLock for read/write.
public final class VoiceMapping: @unchecked Sendable {
    public var narrator: VoiceAssignment
    private var table: [String: VoiceAssignment]
    private let lock = NSLock()
    private var _unknownSpeakers: [String] = []

    public init(narrator: VoiceAssignment, initialTable: [String: VoiceAssignment] = [:],
                unknownSpeakers: [String] = []) {
        self.narrator = narrator
        self.table = initialTable
        self._unknownSpeakers = unknownSpeakers
    }

    // MARK: - Lookup

    public func assignment(for speaker: String?) -> VoiceAssignment {
        guard let name = speaker, !name.isEmpty else { return narrator }
        lock.lock(); defer { lock.unlock() }

        let normalized = normalizeCharacterName(name)

        if let hit = table[normalized] { return hit }

        var best: (VoiceAssignment, Double)?
        for (key, assignment) in table {
            let sim = characterNameSimilarity(normalized, key)
            if sim >= 0.80 {
                if best == nil || sim > best!.1 { best = (assignment, sim) }
            }
        }
        if let (assignment, _) = best { return assignment }

        if !_unknownSpeakers.contains(where: { normalizeCharacterName($0) == normalized }) {
            _unknownSpeakers.append(name)
        }
        return narrator
    }

    // MARK: - Table management

    public func setAssignment(_ assignment: VoiceAssignment, for speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        let key = normalizeCharacterName(speakerName)
        if table[key] == assignment { return }
        table[key] = assignment
        _unknownSpeakers.removeAll { normalizeCharacterName($0) == key }
    }

    public func removeAssignment(for speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        table.removeValue(forKey: normalizeCharacterName(speakerName))
    }

    /// Delete an unknown speaker without assigning a voice.
    public func removeUnknown(_ speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        let key = normalizeCharacterName(speakerName)
        _unknownSpeakers.removeAll { normalizeCharacterName($0) == key }
    }

    public var allMappedNames: [(normalizedName: String, assignment: VoiceAssignment)] {
        lock.lock(); defer { lock.unlock() }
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

    /// Seed unknowns (e.g. restore from snapshot). Deduplicates by normalized name.
    public func recordUnknown(_ name: String) {
        lock.lock(); defer { lock.unlock() }
        let normalized = normalizeCharacterName(name)
        guard !normalized.isEmpty else { return }
        if table[normalized] != nil { return }
        if !_unknownSpeakers.contains(where: { normalizeCharacterName($0) == normalized }) {
            _unknownSpeakers.append(name)
        }
    }

    // MARK: - Preset factory

    public static func gtaVIPreset(providerID: TTSProviderID) -> VoiceMapping {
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

    /// Build a GTA VI preset from a live catalog (language-aware, active provider).
    public static func gtaVIPreset(from voices: [CatalogVoice], providerID: String) -> VoiceMapping {
        let preset = VoiceCatalogSort.gtaPreset(voices: voices)
        var tbl: [String: VoiceAssignment] = [:]
        if let lucia = preset.lucia {
            let a = VoiceAssignment(from: lucia, label: "Lucia")
            for name in GTAVIPreset.luciaNames { tbl[normalizeCharacterName(name)] = a }
        }
        if let jason = preset.jason {
            let a = VoiceAssignment(from: jason, label: "Jason")
            for name in GTAVIPreset.jasonNames { tbl[normalizeCharacterName(name)] = a }
        }
        let narrator: VoiceAssignment
        if let n = preset.narrator {
            narrator = VoiceAssignment(from: n, label: "Narrator")
        } else {
            narrator = VoiceAssignment(
                providerID: providerID, voiceID: "default",
                displayName: "Narrator", gender: .unspecified
            )
        }
        return VoiceMapping(narrator: narrator, initialTable: tbl)
    }

    // MARK: - Persistence

    public struct Snapshot: Codable {
        public var narrator: VoiceAssignment
        public var table: [String: VoiceAssignment]
        public var unknownSpeakers: [String]

        public init(narrator: VoiceAssignment, table: [String: VoiceAssignment],
                    unknownSpeakers: [String] = []) {
            self.narrator = narrator
            self.table = table
            self.unknownSpeakers = unknownSpeakers
        }

        private enum CodingKeys: String, CodingKey {
            case narrator, table, unknownSpeakers
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            narrator = try c.decode(VoiceAssignment.self, forKey: .narrator)
            table = try c.decode([String: VoiceAssignment].self, forKey: .table)
            // Legacy snapshots omit unknowns — restore empty rather than drop mapping.
            unknownSpeakers = try c.decodeIfPresent([String].self, forKey: .unknownSpeakers) ?? []
        }
    }

    public func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(narrator: narrator, table: table, unknownSpeakers: _unknownSpeakers)
    }

    public convenience init(snapshot: Snapshot) {
        self.init(
            narrator: snapshot.narrator,
            initialTable: snapshot.table,
            unknownSpeakers: snapshot.unknownSpeakers
        )
    }
}

// MARK: - Language reassignment

public enum VoiceLanguageReassigner {
    public struct Result: Equatable {
        public var narrator: VoiceAssignment
        public var table: [String: VoiceAssignment]
        public var replacedCount: Int
        public var note: String?

        public init(narrator: VoiceAssignment, table: [String: VoiceAssignment],
                    replacedCount: Int, note: String?) {
            self.narrator = narrator
            self.table = table
            self.replacedCount = replacedCount
            self.note = note
        }
    }

    /// Replace assignments whose language no longer matches `wantedLanguage`.
    /// Prefers same provider + same gender; deterministic via VoiceCatalogSort.best.
    public static func reassign(
        mapping: VoiceMapping,
        voicesByProvider: [String: [CatalogVoice]],
        wantedLanguage: String
    ) -> Result {
        let snap = mapping.snapshot()
        var replaced = 0

        func effectiveLang(_ a: VoiceAssignment) -> String {
            if !a.languageCode.isEmpty { return a.languageCode }
            if a.providerID == "apple" { return localeFromAppleID(a.voiceID) ?? "" }
            // Google/Azure: "en-US-Neural2-A" / "ru-RU-DmitryNeural"
            let parts = a.voiceID.split(separator: "-")
            if parts.count >= 2 { return "\(parts[0])-\(parts[1])" }
            return ""
        }

        func fix(_ a: VoiceAssignment) -> VoiceAssignment {
            // Soft Apple gender hints are resolved later by resolveSoftAppleVoiceAssignments.
            if a.providerID == "apple", !AppleVoiceAssigner.isConcreteIdentifier(a.voiceID) {
                return a
            }
            let lang = effectiveLang(a)
            if !lang.isEmpty, VoiceCatalogSort.matchesLanguage(lang, wantedLanguage) {
                return a
            }
            let pool = voicesByProvider[a.providerID] ?? []
            guard let best = VoiceCatalogSort.best(in: pool, preferring: a.gender) else {
                return a
            }
            replaced += 1
            return VoiceAssignment(from: best, label: shortLabel(from: a.displayName))
        }

        let newNarrator = fix(snap.narrator)
        var newTable: [String: VoiceAssignment] = [:]
        for (k, v) in snap.table {
            newTable[k] = fix(v)
        }
        return Result(
            narrator: newNarrator,
            table: newTable,
            replacedCount: replaced,
            note: replaced > 0 ? wantedLanguage : nil
        )
    }

    private static func shortLabel(from displayName: String) -> String? {
        // "Lucia (Chirp3-HD Aoede)" → "Lucia"
        if let idx = displayName.firstIndex(of: "(") {
            let prefix = displayName[..<idx].trimmingCharacters(in: .whitespaces)
            return prefix.isEmpty ? nil : String(prefix)
        }
        return nil
    }

    private static func localeFromAppleID(_ id: String) -> String? {
        // com.apple.voice.compact.ru-RU.Milena
        let parts = id.split(separator: ".")
        for p in parts where p.contains("-") && p.count >= 4 {
            return String(p)
        }
        return nil
    }
}
