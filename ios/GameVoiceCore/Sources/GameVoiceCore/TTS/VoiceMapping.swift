import Foundation

// MARK: - Voice assignment

/// A specific voice within a provider.
/// `voiceID` is provider-specific (AVSpeech identifier or Google voice name).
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
        let rawProvider = try c.decode(String.self, forKey: .providerID)
        // Legacy removed provider → Apple (keeps decode crash-free).
        providerID = (rawProvider == "azure_neural") ? "apple" : rawProvider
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

}

// MARK: - Per-provider slice

public struct ProviderVoiceSlice: Codable, Equatable {
    public var narrator: VoiceAssignment
    public var table: [String: VoiceAssignment]

    public init(narrator: VoiceAssignment, table: [String: VoiceAssignment] = [:]) {
        self.narrator = narrator
        self.table = table
    }
}

// MARK: - Voice mapping table (keyed by provider)

/// Maps (normalized) speaker names to voice assignments, **per provider**.
/// Switching providers restores that provider's slice; missing characters are
/// filled by the caller via catalog auto-assign.
public final class VoiceMapping: @unchecked Sendable {
    public private(set) var activeProviderID: String
    private var providers: [String: ProviderVoiceSlice]
    private let lock = NSLock()
    private var _unknownSpeakers: [String] = []

    public var narrator: VoiceAssignment {
        get {
            lock.lock(); defer { lock.unlock() }
            return providers[activeProviderID]?.narrator
                ?? VoiceAssignment(providerID: activeProviderID, voiceID: "default", displayName: "Narrator")
        }
        set {
            lock.lock(); defer { lock.unlock() }
            var slice = providers[activeProviderID]
                ?? ProviderVoiceSlice(narrator: newValue)
            slice.narrator = newValue
            providers[activeProviderID] = slice
        }
    }

    public init(
        narrator: VoiceAssignment,
        initialTable: [String: VoiceAssignment] = [:],
        unknownSpeakers: [String] = [],
        activeProviderID: String? = nil
    ) {
        let pid = activeProviderID ?? narrator.providerID
        self.activeProviderID = pid
        self.providers = [pid: ProviderVoiceSlice(narrator: narrator, table: initialTable)]
        self._unknownSpeakers = unknownSpeakers
    }

    public init(
        providers: [String: ProviderVoiceSlice],
        activeProviderID: String,
        unknownSpeakers: [String] = []
    ) {
        self.providers = providers
        self.activeProviderID = activeProviderID
        self._unknownSpeakers = unknownSpeakers
        if self.providers[activeProviderID] == nil {
            self.providers[activeProviderID] = ProviderVoiceSlice(
                narrator: VoiceAssignment(providerID: activeProviderID, voiceID: "default", displayName: "Narrator")
            )
        }
    }

    // MARK: - Provider switch

    /// Activate `providerID`, keeping other providers' slices intact.
    /// Returns character names (normalized) that need auto-assign on the new slice.
    @discardableResult
    public func activateProvider(_ providerID: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        activeProviderID = providerID
        if providers[providerID] == nil {
            providers[providerID] = ProviderVoiceSlice(
                narrator: VoiceAssignment(providerID: providerID, voiceID: "default", displayName: "Narrator")
            )
        }
        // Names present on ANY other provider but missing here need auto-assign.
        var allNames = Set<String>()
        for (pid, slice) in providers where pid != providerID {
            allNames.formUnion(slice.table.keys)
        }
        let existing = Set((providers[providerID]?.table ?? [:]).keys)
        return allNames.subtracting(existing).sorted()
    }

    public func providerSlice(_ providerID: String) -> ProviderVoiceSlice? {
        lock.lock(); defer { lock.unlock() }
        return providers[providerID]
    }

    public func replaceActiveSlice(_ slice: ProviderVoiceSlice) {
        lock.lock(); defer { lock.unlock() }
        providers[activeProviderID] = slice
    }

    // MARK: - Lookup (active provider only)

    public func assignment(for speaker: String?) -> VoiceAssignment {
        guard let name = speaker, !name.isEmpty else { return narrator }
        lock.lock(); defer { lock.unlock() }

        let normalized = normalizeCharacterName(name)
        let slice = providers[activeProviderID]

        if let hit = slice?.table[normalized] { return hit }

        if let table = slice?.table {
            var best: (VoiceAssignment, Double)?
            for (key, assignment) in table {
                let sim = characterNameSimilarity(normalized, key)
                if sim >= 0.80 {
                    if best == nil || sim > best!.1 { best = (assignment, sim) }
                }
            }
            if let (assignment, _) = best { return assignment }
        }

        if isPlausibleSpeakerName(name),
           !_unknownSpeakers.contains(where: { normalizeCharacterName($0) == normalized }) {
            _unknownSpeakers.append(name)
        }
        return slice?.narrator
            ?? VoiceAssignment(providerID: activeProviderID, voiceID: "default", displayName: "Narrator")
    }

    // MARK: - Table management (active provider)

    public func setAssignment(_ assignment: VoiceAssignment, for speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        let key = normalizeCharacterName(speakerName)
        var slice = providers[activeProviderID]
            ?? ProviderVoiceSlice(narrator: assignment)
        if slice.table[key] == assignment {
            _unknownSpeakers.removeAll { normalizeCharacterName($0) == key }
            return
        }
        slice.table[key] = assignment
        providers[activeProviderID] = slice
        _unknownSpeakers.removeAll { normalizeCharacterName($0) == key }
    }

    public func removeAssignment(for speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        guard var slice = providers[activeProviderID] else { return }
        slice.table.removeValue(forKey: normalizeCharacterName(speakerName))
        providers[activeProviderID] = slice
    }

    public func removeUnknown(_ speakerName: String) {
        lock.lock(); defer { lock.unlock() }
        let key = normalizeCharacterName(speakerName)
        _unknownSpeakers.removeAll { normalizeCharacterName($0) == key }
    }

    /// Active-provider mapped names only.
    public var allMappedNames: [(normalizedName: String, assignment: VoiceAssignment)] {
        lock.lock(); defer { lock.unlock() }
        guard let table = providers[activeProviderID]?.table else { return [] }
        var byAssignment: [VoiceAssignment: String] = [:]
        for (name, assignment) in table.sorted(by: { $0.key < $1.key }) {
            if byAssignment[assignment] == nil { byAssignment[assignment] = name }
        }
        return byAssignment.map { ($0.value, $0.key) }.sorted { $0.0 < $1.0 }
    }

    public var unknownSpeakers: [String] {
        lock.lock(); defer { lock.unlock() }
        return _unknownSpeakers
    }

    public func clearUnknown() {
        lock.lock(); defer { lock.unlock() }
        _unknownSpeakers.removeAll()
    }

    public func recordUnknown(_ name: String) {
        lock.lock(); defer { lock.unlock() }
        guard isPlausibleSpeakerName(name) else { return }
        let normalized = normalizeCharacterName(name)
        guard !normalized.isEmpty else { return }
        if providers[activeProviderID]?.table[normalized] != nil { return }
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
            return VoiceMapping(narrator: GTAVIPreset.appleNarrator, initialTable: tbl, activeProviderID: "apple")
        case .googleCloud:
            var tbl: [String: VoiceAssignment] = [:]
            for (names, assignment) in GTAVIPreset.googleAssignments {
                for name in names { tbl[normalizeCharacterName(name)] = assignment }
            }
            return VoiceMapping(narrator: GTAVIPreset.googleNarrator, initialTable: tbl, activeProviderID: "google_cloud")
        case .openAI:
            let assignments: [([String], OpenAIRealtimeVoice, String)] = [
                (GTAVIPreset.luciaNames, .marin, "Lucia"),
                (GTAVIPreset.jasonNames, .cedar, "Jason")
            ]
            var table: [String: VoiceAssignment] = [:]
            for (names, voice, label) in assignments {
                let assignment = VoiceAssignment(from: voice.catalogVoice(languageCode: ""), label: label)
                for name in names { table[normalizeCharacterName(name)] = assignment }
            }
            let narrator = VoiceAssignment(from: OpenAIRealtimeVoice.marin.catalogVoice(languageCode: ""), label: "Narrator")
            return VoiceMapping(narrator: narrator, initialTable: table, activeProviderID: providerID.rawValue)
        }
    }

    public static func gtaVIPreset(from voices: [CatalogVoice], providerID: String) -> VoiceMapping {
        if providerID == TTSProviderID.openAI.rawValue {
            return gtaVIPreset(providerID: .openAI)
        }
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
        return VoiceMapping(narrator: narrator, initialTable: tbl, activeProviderID: providerID)
    }

    // MARK: - Persistence

    public struct Snapshot: Codable {
        public var providers: [String: ProviderVoiceSlice]
        public var activeProviderID: String
        public var unknownSpeakers: [String]

        public init(
            providers: [String: ProviderVoiceSlice],
            activeProviderID: String,
            unknownSpeakers: [String] = []
        ) {
            self.providers = providers
            self.activeProviderID = activeProviderID
            self.unknownSpeakers = unknownSpeakers
        }

        /// Active-provider table (call-site convenience; empty if missing).
        public var table: [String: VoiceAssignment] {
            providers[activeProviderID]?.table ?? [:]
        }

        /// Active-provider narrator (call-site convenience).
        public var narrator: VoiceAssignment {
            providers[activeProviderID]?.narrator
                ?? VoiceAssignment(providerID: activeProviderID, voiceID: "default", displayName: "Narrator")
        }

        private enum CodingKeys: String, CodingKey {
            case providers, activeProviderID, unknownSpeakers, narrator, table
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            unknownSpeakers = try c.decodeIfPresent([String].self, forKey: .unknownSpeakers) ?? []
            if var providers = try c.decodeIfPresent([String: ProviderVoiceSlice].self, forKey: .providers),
               let active = try c.decodeIfPresent(String.self, forKey: .activeProviderID) {
                // Drop removed-provider slices; migrate active provider to Apple.
                providers.removeValue(forKey: "azure_neural")
                self.providers = providers
                self.activeProviderID = (active == "azure_neural") ? "apple" : active
            } else {
                // Legacy v1: single narrator + table
                let narr = try c.decode(VoiceAssignment.self, forKey: .narrator)
                let tbl = try c.decodeIfPresent([String: VoiceAssignment].self, forKey: .table) ?? [:]
                var pid = narr.providerID
                if pid == "azure_neural" { pid = "apple" } // legacy removed provider
                self.providers = [pid: ProviderVoiceSlice(narrator: narr, table: tbl)]
                self.activeProviderID = pid
            }
            if self.providers[self.activeProviderID] == nil {
                self.providers[self.activeProviderID] = ProviderVoiceSlice(
                    narrator: VoiceAssignment(
                        providerID: self.activeProviderID,
                        voiceID: "default",
                        displayName: "Narrator"
                    )
                )
            }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(providers, forKey: .providers)
            try c.encode(activeProviderID, forKey: .activeProviderID)
            try c.encode(unknownSpeakers, forKey: .unknownSpeakers)
        }
    }

    public func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(
            providers: providers,
            activeProviderID: activeProviderID,
            unknownSpeakers: _unknownSpeakers
        )
    }

    public convenience init(snapshot: Snapshot) {
        self.init(
            providers: snapshot.providers,
            activeProviderID: snapshot.activeProviderID,
            unknownSpeakers: snapshot.unknownSpeakers
        )
    }
}

// MARK: - Language reassignment (active provider slice)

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

    public static func reassign(
        mapping: VoiceMapping,
        voicesByProvider: [String: [CatalogVoice]],
        wantedLanguage: String
    ) -> Result {
        let snap = mapping.snapshot()
        let pid = snap.activeProviderID
        let slice = snap.providers[pid] ?? ProviderVoiceSlice(
            narrator: VoiceAssignment(providerID: pid, voiceID: "default", displayName: "Narrator")
        )
        var replaced = 0

        func effectiveLang(_ a: VoiceAssignment) -> String {
            if !a.languageCode.isEmpty { return a.languageCode }
            if a.providerID == "apple" { return localeFromAppleID(a.voiceID) ?? "" }
            let parts = a.voiceID.split(separator: "-")
            if parts.count >= 2 { return "\(parts[0])-\(parts[1])" }
            return ""
        }

        func fix(_ a: VoiceAssignment) -> VoiceAssignment {
            if a.providerID == "apple", !AppleVoiceAssigner.isConcreteIdentifier(a.voiceID) {
                return a
            }
            let lang = effectiveLang(a)
            if !lang.isEmpty, VoiceCatalogSort.matchesLanguage(lang, wantedLanguage) {
                return a
            }
            let pool = voicesByProvider[a.providerID] ?? voicesByProvider[pid] ?? []
            guard let best = VoiceCatalogSort.best(in: pool, preferring: a.gender) else {
                return a
            }
            replaced += 1
            return VoiceAssignment(from: best, label: shortLabel(from: a.displayName))
        }

        let newNarrator = fix(slice.narrator)
        var newTable: [String: VoiceAssignment] = [:]
        for (k, v) in slice.table {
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
        if let idx = displayName.firstIndex(of: "(") {
            let prefix = displayName[..<idx].trimmingCharacters(in: .whitespaces)
            return prefix.isEmpty ? nil : String(prefix)
        }
        return nil
    }

    private static func localeFromAppleID(_ id: String) -> String? {
        let parts = id.split(separator: ".")
        for p in parts where p.contains("-") && p.count >= 4 {
            return String(p)
        }
        return nil
    }
}
