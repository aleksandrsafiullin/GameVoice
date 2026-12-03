import XCTest
@testable import GameVoiceCore

/// Sole remaining Azure mention in ios/ — verifies old saved settings migrate to Apple.
final class AzureProviderMigrationTests: XCTestCase {

    func testTTSProviderIDMapsAzureNeuralToApple() throws {
        let data = Data(#""azure_neural""#.utf8)
        let id = try JSONDecoder().decode(TTSProviderID.self, from: data)
        XCTAssertEqual(id, .apple)
        XCTAssertEqual(id.rawValue, "apple")
    }

    func testAppSettingsDropsAzureFieldsAndMigratesProvider() throws {
        let json = """
        {
          "selectedProviderID": "azure_neural",
          "azureRegion": "eastus",
          "azureVoiceID": "ru-RU-DmitryNeural",
          "azureSpeakingRate": 1.1,
          "azureVoice": "dmitry",
          "googleVoiceID": "ru-RU-Chirp3-HD-Charon",
          "googleSpeakingRate": 1.0
        }
        """.data(using: .utf8)!

        let settings = try JSONDecoder().decode(AppSettings.self, from: json)
        XCTAssertEqual(settings.selectedProviderID, .apple)
        XCTAssertEqual(settings.googleVoiceID, "ru-RU-Chirp3-HD-Charon")

        let encoded = try JSONEncoder().encode(settings)
        let roundTrip = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        XCTAssertEqual(roundTrip?["selectedProviderID"] as? String, "apple")
        XCTAssertNil(roundTrip?["azureRegion"])
        XCTAssertNil(roundTrip?["azureVoiceID"])
        XCTAssertNil(roundTrip?["azureSpeakingRate"])
        XCTAssertNil(roundTrip?["azureVoice"])
    }

    func testVoiceMappingSnapshotMigratesAzureSliceToApple() throws {
        let json = """
        {
          "activeProviderID": "azure_neural",
          "unknownSpeakers": [],
          "providers": {
            "azure_neural": {
              "narrator": {
                "providerID": "azure_neural",
                "voiceID": "ru-RU-DariyaNeural",
                "displayName": "Narrator",
                "gender": "female",
                "qualityRank": 3,
                "languageCode": "ru-RU"
              },
              "table": {
                "лусия": {
                  "providerID": "azure_neural",
                  "voiceID": "ru-RU-SvetlanaNeural",
                  "displayName": "Lucia",
                  "gender": "female",
                  "qualityRank": 3,
                  "languageCode": "ru-RU"
                }
              }
            },
            "apple": {
              "narrator": {
                "providerID": "apple",
                "voiceID": "default",
                "displayName": "Narrator",
                "gender": "unspecified",
                "qualityRank": 0,
                "languageCode": "ru-RU"
              },
              "table": {}
            }
          }
        }
        """.data(using: .utf8)!

        let snap = try JSONDecoder().decode(VoiceMapping.Snapshot.self, from: json)
        XCTAssertEqual(snap.activeProviderID, "apple")
        XCTAssertNil(snap.providers["azure_neural"])
        XCTAssertNotNil(snap.providers["apple"])
        XCTAssertEqual(snap.providers["apple"]?.narrator.providerID, "apple")
    }

    func testLegacyV1AzureSnapshotMigratesProviderID() throws {
        let json = """
        {
          "narrator": {
            "providerID": "azure_neural",
            "voiceID": "ru-RU-DariyaNeural",
            "displayName": "Narrator"
          },
          "table": {}
        }
        """.data(using: .utf8)!

        let snap = try JSONDecoder().decode(VoiceMapping.Snapshot.self, from: json)
        XCTAssertEqual(snap.activeProviderID, "apple")
        XCTAssertEqual(snap.providers["apple"]?.narrator.providerID, "apple")
        XCTAssertNil(snap.providers["azure_neural"])
    }

    func testVoiceAssignmentProviderIDMigratesToApple() throws {
        let json = """
        {
          "providerID": "azure_neural",
          "voiceID": "ru-RU-SvetlanaNeural",
          "displayName": "Lucia"
        }
        """.data(using: .utf8)!
        let assignment = try JSONDecoder().decode(VoiceAssignment.self, from: json)
        XCTAssertEqual(assignment.providerID, "apple")
        XCTAssertEqual(assignment.voiceID, "ru-RU-SvetlanaNeural")
    }
}
