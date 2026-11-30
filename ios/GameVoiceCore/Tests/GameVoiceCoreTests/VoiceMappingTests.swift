import XCTest
@testable import GameVoiceCore

final class VoiceMappingTests: XCTestCase {

    private func makeMapping() -> VoiceMapping {
        let narrator = VoiceAssignment(providerID: "apple", voiceID: "female_ru", displayName: "Нарратор")
        let mapping = VoiceMapping(narrator: narrator)
        mapping.setAssignment(
            VoiceAssignment(providerID: "apple", voiceID: "female_ru", displayName: "Лусия"),
            for: "Лусия"
        )
        mapping.setAssignment(
            VoiceAssignment(providerID: "apple", voiceID: "male_ru", displayName: "Джейсон"),
            for: "Джейсон"
        )
        return mapping
    }

    // MARK: - Exact lookup

    func testExactLookupLucia() {
        let mapping = makeMapping()
        let a = mapping.assignment(for: "Лусия")
        XCTAssertEqual(a.voiceID, "female_ru")
        XCTAssertEqual(a.displayName, "Лусия")
    }

    func testExactLookupJason() {
        let mapping = makeMapping()
        let a = mapping.assignment(for: "Джейсон")
        XCTAssertEqual(a.voiceID, "male_ru")
    }

    // MARK: - Nil speaker falls back to narrator

    func testNilSpeakerIsNarrator() {
        let mapping = makeMapping()
        let a = mapping.assignment(for: nil)
        XCTAssertEqual(a.displayName, "Нарратор")
    }

    // MARK: - Unknown speaker falls back to narrator and recorded

    func testUnknownSpeakerFallback() {
        let mapping = makeMapping()
        let a = mapping.assignment(for: "Незнакомец")
        XCTAssertEqual(a.displayName, "Нарратор")
        XCTAssertTrue(mapping.unknownSpeakers.contains("Незнакомец"))
    }

    func testUnknownNotDuplicated() {
        let mapping = makeMapping()
        mapping.assignment(for: "Незнакомец")
        mapping.assignment(for: "Незнакомец")
        XCTAssertEqual(mapping.unknownSpeakers.filter { $0 == "Незнакомец" }.count, 1)
    }

    // MARK: - Fuzzy match

    func testFuzzyMatchOCRJitter() {
        let mapping = makeMapping()
        // "Луcия" (Latin c instead of Cyrillic с) should fuzzy-match "Лусия"
        let a = mapping.assignment(for: "Луcия")
        XCTAssertEqual(a.voiceID, "female_ru")
        // Should NOT be recorded as unknown
        XCTAssertFalse(mapping.unknownSpeakers.contains("Луcия"))
    }

    func testFuzzyMatchUpperCase() {
        let mapping = makeMapping()
        let a = mapping.assignment(for: "ЛУСИЯ")
        XCTAssertEqual(a.voiceID, "female_ru")
    }

    func testFuzzyMatchYo() {
        let narrator = VoiceAssignment(providerID: "apple", voiceID: "female_ru", displayName: "Нарратор")
        let mapping = VoiceMapping(narrator: narrator)
        let voice = VoiceAssignment(providerID: "apple", voiceID: "male_ru", displayName: "Алексей")
        mapping.setAssignment(voice, for: "Алексей")
        // "Алёксей" (ё instead of е) should still match via normalization
        let a = mapping.assignment(for: "Алёксей")
        XCTAssertEqual(a.voiceID, "male_ru")
    }

    // MARK: - Remove assignment

    func testRemoveAssignment() {
        let mapping = makeMapping()
        mapping.removeAssignment(for: "Лусия")
        let a = mapping.assignment(for: "Лусия")
        XCTAssertEqual(a.displayName, "Нарратор")
    }

    // MARK: - GTA VI preset factory

    func testGTAVIPresetApple() {
        let mapping = VoiceMapping.gtaVIPreset(providerID: .apple)
        XCTAssertEqual(mapping.assignment(for: "Лусия").voiceID, "female_ru")
        XCTAssertEqual(mapping.assignment(for: "Jason").voiceID, "male_ru")
        XCTAssertEqual(mapping.assignment(for: nil).displayName, GTAVIPreset.appleNarrator.displayName)
    }

    func testGTAVIPresetGoogle() {
        let mapping = VoiceMapping.gtaVIPreset(providerID: .googleCloud)
        // ru-RU has NO Neural2 voices; Chirp 3 HD is the correct choice.
        XCTAssertEqual(mapping.assignment(for: "Лусия").voiceID, "ru-RU-Chirp3-HD-Aoede")
        XCTAssertEqual(mapping.assignment(for: "Джейсон").voiceID, "ru-RU-Chirp3-HD-Charon")
        XCTAssertEqual(mapping.narrator.voiceID, "ru-RU-Chirp3-HD-Kore")
    }

    func testGTAVIPresetAzure() {
        let mapping = VoiceMapping.gtaVIPreset(providerID: .azureNeural)
        XCTAssertEqual(mapping.assignment(for: "Лусия").voiceID, "ru-RU-SvetlanaNeural")
        XCTAssertEqual(mapping.assignment(for: "Jason").voiceID, "ru-RU-DmitryNeural")
        XCTAssertEqual(mapping.narrator.voiceID, "ru-RU-DariyaNeural")
    }

    func testGTAVIPresetLuciaLatinName() {
        let mapping = VoiceMapping.gtaVIPreset(providerID: .azureNeural)
        // "Lucia" (Latin) should also match Lusia preset
        let a = mapping.assignment(for: "Lucia")
        XCTAssertEqual(a.voiceID, "ru-RU-SvetlanaNeural")
    }

    // MARK: - Snapshot persistence

    func testSnapshotRoundtrip() throws {
        let mapping = makeMapping()
        let snap = mapping.snapshot()
        let data = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(VoiceMapping.Snapshot.self, from: data)
        let restored = VoiceMapping(snapshot: decoded)
        XCTAssertEqual(restored.assignment(for: "Лусия").voiceID,
                       mapping.assignment(for: "Лусия").voiceID)
    }

    // MARK: - Cache key separation

    func testDifferentVoicesSeparateCacheEntries() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("VoiceMappingCacheTest_\(UUID().uuidString)")
        let cache = AudioCache(directory: dir)
        defer { try? FileManager.default.removeItem(at: dir) }

        let text = "Деньги уже в машине."
        let d1 = Data("audio_lucia".utf8)
        let d2 = Data("audio_jason".utf8)

        cache.set(provider: "apple", voice: "female_ru", text: text, data: d1)
        cache.set(provider: "apple", voice: "male_ru",   text: text, data: d2)

        // Same text, different voices → different cache slots
        XCTAssertEqual(cache.get(provider: "apple", voice: "female_ru", text: text), d1)
        XCTAssertEqual(cache.get(provider: "apple", voice: "male_ru",   text: text), d2)
        XCTAssertNotEqual(
            cache.get(provider: "apple", voice: "female_ru", text: text),
            cache.get(provider: "apple", voice: "male_ru", text: text)
        )
    }

    // MARK: - allMappedNames

    func testAllMappedNames() {
        let mapping = makeMapping()
        let names = mapping.allMappedNames.map { $0.normalizedName }
        XCTAssertTrue(names.contains("лусия"))
        XCTAssertTrue(names.contains("джейсон"))
    }

    // MARK: - Preset deduplication

    func testGTAVIPresetNoDuplicates() {
        // Loading the GTA VI preset must not create multiple entries per character.
        // Previously, all alias names (Лусия, Lucia, Луcия) were stored separately,
        // producing 3 entries where 1 was expected.
        let mapping = VoiceMapping.gtaVIPreset(providerID: .apple)
        let names = mapping.allMappedNames.map { $0.normalizedName }

        // Should have exactly 2 entries: one for Lucia and one for Jason
        XCTAssertEqual(names.count, 2, "Expected 2 entries (Lucia + Jason), got: \(names)")

        // Fuzzy match should still find both by their Latin and Cyrillic names
        XCTAssertFalse(mapping.assignment(for: "Lucia").providerID.isEmpty)
        XCTAssertFalse(mapping.assignment(for: "Лусия").providerID.isEmpty)
        XCTAssertFalse(mapping.assignment(for: "Jason").providerID.isEmpty)
        XCTAssertFalse(mapping.assignment(for: "Джейсон").providerID.isEmpty)
    }

    func testLoadPresetTwiceNoDuplicates() {
        // Loading the preset twice (e.g. user taps Load GTA VI preset twice) must
        // not double the entry count.
        let mapping = VoiceMapping.gtaVIPreset(providerID: .azureNeural)
        let countBefore = mapping.allMappedNames.count

        // Simulate a second "Load GTA VI Preset" press by setAssignment on each entry
        for (_, assignment) in GTAVIPreset.azureAssignments {
            if let canonical = GTAVIPreset.azureAssignments.first(where: { $0.assignment == assignment })?.names.first {
                mapping.setAssignment(assignment, for: canonical)
            }
        }

        let countAfter = mapping.allMappedNames.count
        XCTAssertEqual(countBefore, countAfter,
                       "Second Load GTA VI Preset must not add new entries; before=\(countBefore) after=\(countAfter)")
    }
}
