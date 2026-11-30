import XCTest
@testable import GameVoiceCore

final class AzureNeuralTTSProviderTests: XCTestCase {

    // MARK: - SSML building

    func testSSMLContainsText() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http)
        let ssml = provider.buildSSML(text: "Добрый вечер")
        XCTAssertTrue(ssml.contains("Добрый вечер"))
    }

    func testSSMLContainsVoiceName() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, voice: .dmitryNeural)
        let ssml = provider.buildSSML(text: "Тест")
        XCTAssertTrue(ssml.contains("ru-RU-DmitryNeural"))
    }

    func testSSMLContainsSvetlanaVoice() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, voice: .svetlanaNeural)
        let ssml = provider.buildSSML(text: "Тест")
        XCTAssertTrue(ssml.contains("ru-RU-SvetlanaNeural"))
    }

    func testSSMLEscapesAmpersand() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http)
        let ssml = provider.buildSSML(text: "Иван & Мария")
        XCTAssertTrue(ssml.contains("&amp;"))
        XCTAssertFalse(ssml.contains(" & "))
    }

    func testSSMLEscapesAngleBrackets() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http)
        let ssml = provider.buildSSML(text: "<тег>")
        XCTAssertTrue(ssml.contains("&lt;"))
        XCTAssertTrue(ssml.contains("&gt;"))
    }

    func testSSMLContainsSpeakingRate() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, speakingRate: "+10%")
        let ssml = provider.buildSSML(text: "Тест")
        XCTAssertTrue(ssml.contains("+10%"))
    }

    // MARK: - Endpoint URL

    func testEndpointURLContainsRegion() {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, region: "westeurope")
        let url = provider.endpointURL()
        XCTAssertTrue(url.absoluteString.contains("westeurope"))
        XCTAssertTrue(url.absoluteString.contains("tts.speech.microsoft.com"))
    }

    // MARK: - synthesize error handling

    func testSynthesizeWithoutKeyThrows() async {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http)
        provider.subscriptionKey = nil
        do {
            _ = try await provider.synthesize(text: "Тест")
            XCTFail("Should throw")
        } catch let e as TTSError {
            if case .notConfigured = e { /* expected */ } else { XCTFail("Wrong error") }
        } catch {
            XCTFail("Unexpected error type")
        }
    }

    func testSynthesizeWithEmptyRegionThrows() async {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, region: "")
        provider.subscriptionKey = "key"
        do {
            _ = try await provider.synthesize(text: "Тест")
            XCTFail("Should throw")
        } catch let e as TTSError {
            if case .notConfigured = e { /* expected */ } else { XCTFail("Wrong error") }
        } catch {
            XCTFail("Unexpected error type")
        }
    }

    func testSynthesizeCallsHTTPWithKey() async throws {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, region: "eastus")
        provider.subscriptionKey = "azure-key-456"
        let fakeAudio = Data("mp3_audio".utf8)
        http.stubbedResponse = HTTPResponse(statusCode: 200, data: fakeAudio)

        let result = try await provider.synthesize(text: "Привет")
        XCTAssertEqual(result, fakeAudio)
        XCTAssertEqual(http.capturedRequests.count, 1)
        let headers = http.capturedRequests[0].headers
        XCTAssertEqual(headers["Ocp-Apim-Subscription-Key"], "azure-key-456")
        XCTAssertEqual(headers["X-Microsoft-OutputFormat"], "audio-24khz-96kbitrate-mono-mp3")
    }

    func testSynthesizeHTTPErrorPropagated() async {
        let http = FakeHTTPClient()
        let provider = AzureNeuralTTSProvider(http: http, region: "eastus")
        provider.subscriptionKey = "k"
        http.stubbedError = HTTPError.httpStatus(403, "Forbidden")
        do {
            _ = try await provider.synthesize(text: "Тест")
            XCTFail("Should throw")
        } catch let e as TTSError {
            if case .httpError(403, _) = e { /* expected */ } else { XCTFail("Wrong error: \(e)") }
        } catch {
            XCTFail("Unexpected error type")
        }
    }
}
