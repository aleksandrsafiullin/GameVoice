import XCTest
@testable import GameVoiceCore

final class VoiceCatalogTests: XCTestCase {

    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    // MARK: - Google JSON parsing

    func testGoogleVoicesListParsing() throws {
        let data = try fixtureData("google_voices_en_us.json")
        let voices = try GoogleVoiceCatalog.parseVoicesListJSON(data, languageCode: "en-US")
        XCTAssertGreaterThanOrEqual(voices.count, 6)
        XCTAssertTrue(voices.allSatisfy { $0.providerID == "google_cloud" })

        let chirp = try XCTUnwrap(voices.first { $0.identifier.contains("Chirp3-HD-Aoede") })
        XCTAssertEqual(chirp.qualityRank, 4)
        XCTAssertEqual(chirp.gender, .female)

        let neural = try XCTUnwrap(voices.first { $0.identifier == "en-US-Neural2-D" })
        XCTAssertEqual(neural.qualityRank, 3)
        XCTAssertEqual(neural.gender, .male)

        let wavenet = try XCTUnwrap(voices.first { $0.identifier.contains("Wavenet") })
        XCTAssertEqual(wavenet.qualityRank, 2)

        let standard = try XCTUnwrap(voices.first { $0.identifier.contains("Standard") })
        XCTAssertEqual(standard.qualityRank, 1)
    }

    func testGoogleTierSorting() throws {
        let data = try fixtureData("google_voices_en_us.json")
        let voices = try GoogleVoiceCatalog.parseVoicesListJSON(data, languageCode: "en-US")
        let sorted = VoiceCatalogSort.sortedByQualityThenName(voices)
        // First should be Chirp (rank 4)
        XCTAssertEqual(sorted.first?.qualityRank, 4)
        // Last among en-US should be Standard (rank 1) when present
        let enUS = sorted.filter { $0.languageCode == "en-US" }
        XCTAssertEqual(enUS.last?.qualityRank, 1)
        for i in 0..<(enUS.count - 1) {
            XCTAssertGreaterThanOrEqual(enUS[i].qualityRank, enUS[i + 1].qualityRank)
        }
    }

    // MARK: - Azure JSON parsing

    func testAzureVoicesListParsing() throws {
        let data = try fixtureData("azure_voices_en_us.json")
        let voices = try AzureVoiceCatalog.parseVoicesListJSON(data)
        XCTAssertEqual(voices.count, 5)

        let jenny = try XCTUnwrap(voices.first { $0.identifier == "en-US-JennyNeural" })
        XCTAssertEqual(jenny.name, "Jenny")
        XCTAssertEqual(jenny.gender, .female)
        XCTAssertEqual(jenny.qualityRank, 3)
        XCTAssertEqual(jenny.providerID, "azure_neural")

        let guy = try XCTUnwrap(voices.first { $0.identifier == "en-US-GuyNeural" })
        XCTAssertEqual(guy.gender, .male)
    }

    // MARK: - GTA preset from catalog

    func testGTAPresetFromCatalog() throws {
        let data = try fixtureData("google_voices_en_us.json")
        let voices = try GoogleVoiceCatalog.parseVoicesListJSON(data, languageCode: "en-US")
            .filter { VoiceCatalogSort.matchesLanguage($0.languageCode, "en-US") }
        let mapping = VoiceMapping.gtaVIPreset(from: voices, providerID: "google_cloud")
        let lucia = mapping.assignment(for: "Lucia")
        let jason = mapping.assignment(for: "Jason")
        XCTAssertEqual(lucia.gender, .female)
        XCTAssertEqual(jason.gender, .male)
        XCTAssertNotEqual(lucia.voiceID, jason.voiceID)
        XCTAssertNotEqual(mapping.narrator.voiceID, lucia.voiceID)
        XCTAssertTrue(lucia.voiceID.contains("Chirp3") || lucia.qualityRank >= 3)
    }

    // MARK: - Language reassignment

    func testLanguageChangeReassignment() throws {
        let enData = try fixtureData("google_voices_en_us.json")
        let enVoices = try GoogleVoiceCatalog.parseVoicesListJSON(enData, languageCode: "en-US")
            .filter { VoiceCatalogSort.matchesLanguage($0.languageCode, "en-US") }

        // Start with Russian Google assignments
        let mapping = VoiceMapping.gtaVIPreset(providerID: .googleCloud)
        XCTAssertTrue(mapping.narrator.voiceID.hasPrefix("ru-RU"))

        let result = VoiceLanguageReassigner.reassign(
            mapping: mapping,
            voicesByProvider: ["google_cloud": enVoices],
            wantedLanguage: "en-US"
        )
        XCTAssertGreaterThan(result.replacedCount, 0)
        XCTAssertTrue(result.narrator.voiceID.hasPrefix("en-US"))
        XCTAssertTrue(result.table.values.contains { $0.gender == .female })
        XCTAssertTrue(result.table.values.contains { $0.gender == .male })
        // Gender preserved for Lucia/Jason
        let luciaKey = normalizeCharacterName("Lucia")
        let jasonKey = normalizeCharacterName("Jason")
        if let lucia = result.table[luciaKey] {
            XCTAssertEqual(lucia.gender, .female)
        }
        if let jason = result.table[jasonKey] {
            XCTAssertEqual(jason.gender, .male)
        }
    }

    // MARK: - Unknown speakers persistence

    func testUnknownSpeakersPersistInSnapshot() throws {
        let narrator = VoiceAssignment(
            providerID: "google_cloud",
            voiceID: "en-US-Neural2-A",
            displayName: "Narrator",
            gender: .female,
            qualityRank: 3,
            languageCode: "en-US"
        )
        let mapping = VoiceMapping(narrator: narrator)
        _ = mapping.assignment(for: "Mandy")
        _ = mapping.assignment(for: "Hank")
        _ = mapping.assignment(for: "Bert")
        XCTAssertEqual(Set(mapping.unknownSpeakers), Set(["Mandy", "Hank", "Bert"]))

        let snap = mapping.snapshot()
        let data = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(VoiceMapping.Snapshot.self, from: data)
        XCTAssertEqual(Set(decoded.unknownSpeakers), Set(["Mandy", "Hank", "Bert"]))

        let restored = VoiceMapping(snapshot: decoded)
        XCTAssertEqual(Set(restored.unknownSpeakers), Set(["Mandy", "Hank", "Bert"]))
    }

    func testLegacySnapshotWithoutUnknownsDecodes() throws {
        let json = """
        {
          "narrator": {
            "providerID": "apple",
            "voiceID": "female_ru",
            "displayName": "Narrator"
          },
          "table": {}
        }
        """.data(using: .utf8)!
        let snap = try JSONDecoder().decode(VoiceMapping.Snapshot.self, from: json)
        XCTAssertTrue(snap.unknownSpeakers.isEmpty)
    }

    // MARK: - Per-character provider in assignment routing key

    func testVoiceAssignmentCarriesProvider() {
        let a = VoiceAssignment(
            providerID: "azure_neural",
            voiceID: "en-US-GuyNeural",
            displayName: "Jason (Guy)",
            gender: .male,
            qualityRank: 3,
            languageCode: "en-US"
        )
        XCTAssertEqual(a.providerID, "azure_neural")
        XCTAssertNotEqual(a.providerID, "apple")
    }

    // MARK: - Google synthesize uses languageCode from voice

    func testGoogleRequestUsesVoiceLanguage() throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(
            http: http,
            voiceName: "en-US-Neural2-A",
            languageCode: "en-US"
        )
        let body = try provider.buildRequestBody(text: "Hello")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let voice = try XCTUnwrap(json["voice"] as? [String: Any])
        XCTAssertEqual(voice["languageCode"] as? String, "en-US")
        XCTAssertEqual(voice["name"] as? String, "en-US-Neural2-A")
    }

    func testAzureSSMLUsesVoiceLanguage() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(
            http: http,
            region: "eastus",
            voiceName: "en-US-JennyNeural",
            languageCode: "en-US"
        )
        let ssml = provider.buildSSML(text: "Hi")
        XCTAssertTrue(ssml.contains("xml:lang='en-US'"))
        XCTAssertTrue(ssml.contains("name='en-US-JennyNeural'"))
    }

    // MARK: - Gender filter

    func testGenderFilter() throws {
        let data = try fixtureData("google_voices_en_us.json")
        let voices = try GoogleVoiceCatalog.parseVoicesListJSON(data, languageCode: "en-US")
        let males = VoiceCatalogSort.filter(voices, by: .male)
        let females = VoiceCatalogSort.filter(voices, by: .female)
        XCTAssertTrue(males.allSatisfy { $0.gender == .male })
        XCTAssertTrue(females.allSatisfy { $0.gender == .female })
        XCTAssertFalse(males.isEmpty)
        XCTAssertFalse(females.isEmpty)
    }
}
