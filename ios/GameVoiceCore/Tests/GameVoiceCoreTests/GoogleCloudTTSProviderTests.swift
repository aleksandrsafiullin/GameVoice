import XCTest
@testable import GameVoiceCore

// MARK: - Fake HTTP client for testing

final class FakeHTTPClient: HTTPClient {
    var stubbedResponse: HTTPResponse?
    var stubbedError: Error?
    var capturedRequests: [HTTPRequest] = []

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        capturedRequests.append(request)
        if let error = stubbedError { throw error }
        return stubbedResponse ?? HTTPResponse(statusCode: 200, data: Data())
    }
}

final class GoogleCloudTTSProviderTests: XCTestCase {

    // MARK: - Request building

    func testRequestBodyContainsText() throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        let body = try provider.buildRequestBody(text: "Привет мир")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let input = try XCTUnwrap(json["input"] as? [String: Any])
        XCTAssertEqual(input["text"] as? String, "Привет мир")
    }

    func testRequestBodyOmitsOnlyTrailingDots() throws {
        let provider = GoogleCloudTTSProvider(http: FakeHTTPClient())
        let examples = [
            ("Готово.", "Готово"),
            ("Подожди..", "Подожди"),
            ("Время 3.5 секунды...  ", "Время 3.5 секунды"),
            ("Я думал... ты ушёл…", "Я думал... ты ушёл"),
            ("Он сказал: «Подожди...»", "Он сказал: «Подожди»"),
            ("等一等。", "等一等"),
            ("Правда?!", "Правда?!"),
            ("Wait . . .\n", "Wait"),
        ]
        for (original, expected) in examples {
            let body = try provider.buildRequestBody(text: original)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let input = try XCTUnwrap(json["input"] as? [String: Any])
            XCTAssertEqual(input["text"] as? String, expected, original)
        }
        XCTAssertThrowsError(try provider.buildRequestBody(text: " ... … "))
    }

    func testRequestBodyContainsVoice() throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http, voice: .dmitryNeural2)
        let body = try provider.buildRequestBody(text: "Тест")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let voice = try XCTUnwrap(json["voice"] as? [String: Any])
        XCTAssertEqual(voice["languageCode"] as? String, "ru-RU")
        XCTAssertEqual(voice["name"] as? String, GoogleCloudTTSProvider.Voice.dmitryNeural2.rawValue)
    }

    func testRequestBodyContainsAudioConfig() throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        let body = try provider.buildRequestBody(text: "Тест")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let audioConfig = try XCTUnwrap(json["audioConfig"] as? [String: Any])
        XCTAssertEqual(audioConfig["audioEncoding"] as? String, "LINEAR16")
    }

    func testRequestBodySpeakingRate() throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http, speakingRate: 1.25)
        let body = try provider.buildRequestBody(text: "Тест")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let audioConfig = try XCTUnwrap(json["audioConfig"] as? [String: Any])
        XCTAssertEqual(audioConfig["speakingRate"] as? Double ?? 0, 1.25, accuracy: 0.001)
    }

    // MARK: - Response parsing

    func testDecodeValidResponse() throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        let fakeAudio = Data("fake_audio_bytes".utf8)
        let encoded = fakeAudio.base64EncodedString()
        let jsonData = try JSONSerialization.data(withJSONObject: ["audioContent": encoded])
        let result = try provider.decodeResponse(data: jsonData)
        XCTAssertEqual(result, fakeAudio)
    }

    func testDecodeInvalidResponseThrows() {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        let badJSON = Data("{}".utf8)
        XCTAssertThrowsError(try provider.decodeResponse(data: badJSON))
    }

    // MARK: - synthesize requires API key

    func testSynthesizeWithoutKeyThrows() async {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        provider.apiKey = nil
        do {
            _ = try await provider.synthesize(text: "Тест")
            XCTFail("Should have thrown")
        } catch let e as TTSError {
            if case .notConfigured = e { /* expected */ } else { XCTFail("Wrong error: \(e)") }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testSynthesizeCallsHTTPWithKey() async throws {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        provider.apiKey = "test-key-123"

        let fakeAudio = Data("audio".utf8)
        let jsonData = try JSONSerialization.data(withJSONObject: ["audioContent": fakeAudio.base64EncodedString()])
        http.stubbedResponse = HTTPResponse(statusCode: 200, data: jsonData)

        let result = try await provider.synthesize(text: "Привет")
        XCTAssertEqual(result, fakeAudio)
        XCTAssertEqual(http.capturedRequests.count, 1)
        let url = http.capturedRequests[0].url.absoluteString
        XCTAssertTrue(url.contains("key=test-key-123"))
    }

    func testHTTPErrorPropagated() async {
        let http = FakeHTTPClient()
        let provider = GoogleCloudTTSProvider(http: http)
        provider.apiKey = "k"
        http.stubbedError = HTTPError.httpStatus(401, "Unauthorized")
        do {
            _ = try await provider.synthesize(text: "Тест")
            XCTFail("Should throw")
        } catch let e as TTSError {
            if case .httpError(401, _) = e { /* expected */ } else { XCTFail("Wrong error: \(e)") }
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }
}

// Extend Voice for testability
extension GoogleCloudTTSProvider.Voice {
    static var dmitryNeural2: GoogleCloudTTSProvider.Voice { .neural2D }
}
