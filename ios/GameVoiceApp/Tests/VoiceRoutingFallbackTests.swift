import XCTest
import GameVoiceCore
@testable import GameVoiceApp

/// Per-character provider routing + Apple fallback on cloud error.
final class VoiceRoutingFallbackTests: XCTestCase {

    func testVoiceAssignmentProviderHonoredInKey() {
        let google = VoiceAssignment(
            providerID: "google_cloud",
            voiceID: "en-US-Neural2-D",
            displayName: "Jason",
            gender: .male,
            qualityRank: 3,
            languageCode: "en-US"
        )
        let apple = VoiceAssignment(
            providerID: "apple",
            voiceID: "com.apple.voice.compact.en-US.Samantha",
            displayName: "Narrator",
            gender: .female,
            qualityRank: 1,
            languageCode: "en-US"
        )
        let gKey = VoiceProviderKey(providerID: google.providerID, voiceID: google.voiceID)
        let aKey = VoiceProviderKey(providerID: apple.providerID, voiceID: apple.voiceID)
        XCTAssertNotEqual(gKey, aKey)
        XCTAssertEqual(gKey.providerID, "google_cloud")
        XCTAssertEqual(aKey.providerID, "apple")
    }

    func testGoogleProviderErrorIsNotSilent() async throws {
        let http = ThrowingHTTPClient()
        let google = GoogleCloudTTSProvider(
            http: http,
            voiceName: "en-US-Neural2-A",
            languageCode: "en-US"
        )
        google.apiKey = "fake"
        do {
            _ = try await google.synthesize(text: "hello")
            XCTFail("expected error")
        } catch {
            // Fallback path is owned by AppViewModel synthesize closure;
            // here we only assert the cloud provider surfaces the failure.
            XCTAssertNotNil(error)
        }
        // Apple still synthesizes (never mute)
        let apple = AppleTTSProvider()
        apple.selectedVoice = apple.bestVoice(language: "en")
        let data = try await apple.synthesize(text: "hello")
        XCTAssertFalse(data.isEmpty)
    }
}

private final class ThrowingHTTPClient: HTTPClient, @unchecked Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw HTTPError.httpStatus(401, "Unauthorized")
    }
}
