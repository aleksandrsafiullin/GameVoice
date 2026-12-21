import Foundation
import XCTest
@testable import GameVoiceCore

final class OpenAIRealtimeTTSProviderTests: XCTestCase {
    func testStreamsPCMBeforeResponseEndsAndReusesVoiceConnection() async throws {
        let socket = StubSocket()
        let provider = OpenAIRealtimeTTSProvider(voice: .cedar) { socket }
        await provider.preconnect()

        for text in ["Exit B-12.", "До выхода 25 секунд."] {
            let wav = try await provider.stream(text: text) { pcm in
                XCTAssertEqual(pcm, Data([0, 1, 2, 3]))
                // The server waits for the playback callback before providing response.done.
                try await socket.state.completeResponse()
            }
            XCTAssertEqual(String(decoding: wav.prefix(12).suffix(4), as: UTF8.self), "WAVE")
            XCTAssertEqual(wav.count, 48)
            XCTAssertEqual(wav.suffix(4), Data([0, 1, 2, 3]))
        }

        let requests = try await socket.state.requests.map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? [String: Any])
        }
        XCTAssertEqual(requests.compactMap { $0["type"] as? String }, ["session.update", "response.create", "response.create"])
        let session = try XCTUnwrap(requests[0]["session"] as? [String: Any])
        let audio = try XCTUnwrap(session["audio"] as? [String: Any])
        let output = try XCTUnwrap(audio["output"] as? [String: Any])
        XCTAssertEqual(output["voice"] as? String, "cedar")
        for (request, text) in zip(requests.dropFirst(), ["Exit B-12.", "До выхода 25 секунд."]) {
            let response = try XCTUnwrap(request["response"] as? [String: Any])
            XCTAssertEqual(response["conversation"] as? String, "none")
            XCTAssertEqual(response["output_modalities"] as? [String], ["audio"])
            let message = try XCTUnwrap((response["input"] as? [[String: Any]])?.first)
            let content = try XCTUnwrap(message["content"] as? [[String: String]])
            XCTAssertEqual(content, [["type": "input_text", "text": text]])
        }
        await provider.close()
    }

    func testFailedResponseDoesNotReturnPartialWAV() async throws {
        let socket = StubSocket()
        let provider = OpenAIRealtimeTTSProvider(voice: .marin) { socket }

        do {
            _ = try await provider.stream(text: "Testing.") { _ in
                try await socket.state.completeResponse(success: false)
            }
            XCTFail("Failed speech should not be returned to the cache")
        } catch let error as OpenAIRealtimeError {
            XCTAssertEqual(error, .usageLimit)
        }
    }
}

private struct StubSocket: OpenAIRealtimeSocket {
    let state = State()
    var isClosed: Bool { false }
    func send(_ data: Data) async throws { try await state.send(data) }
    func receive() async throws -> Data { try await state.receive() }
    func close() {}

    actor State {
        private(set) var requests: [Data] = []
        private var events: [Data] = []
        private var responseNumber = 0

        func send(_ data: Data) throws {
            requests.append(data)
            let request = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if request["type"] as? String == "session.update" {
                try enqueue(["type": "session.updated"])
            } else {
                responseNumber += 1
                try enqueue(["type": "response.created", "response": ["id": "r\(responseNumber)"]])
                try enqueue([
                    "type": "response.output_audio.delta", "response_id": "r\(responseNumber)",
                    "delta": Data([0, 1, 2, 3]).base64EncodedString()
                ])
            }
        }

        func completeResponse(success: Bool = true) throws {
            var response: [String: Any] = ["id": "r\(responseNumber)", "status": success ? "completed" : "failed"]
            if !success { response["status_details"] = ["error": ["code": "insufficient_quota"]] }
            try enqueue(["type": "response.done", "response": response])
        }

        func receive() throws -> Data {
            guard !events.isEmpty else { throw OpenAIRealtimeError.unavailable }
            return events.removeFirst()
        }

        private func enqueue(_ event: [String: Any]) throws {
            events.append(try JSONSerialization.data(withJSONObject: event))
        }
    }
}
