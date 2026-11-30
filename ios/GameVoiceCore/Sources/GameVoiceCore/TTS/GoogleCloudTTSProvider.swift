import Foundation

// MARK: - Google Cloud Text-to-Speech provider
// REST API: https://cloud.google.com/text-to-speech/docs/reference/rest/v1/text/synthesize
// Voice: Chirp 3 HD Russian (journey/studio voices require allowlisting; fall back to Wavenet/Neural2)

public final class GoogleCloudTTSProvider: TTSProvider, @unchecked Sendable {
    public let info = TTSProviderInfo(
        id: "google_cloud",
        displayName: "Google Cloud TTS (Chirp 3 HD)",
        needsAPIKey: true,
        supportsStreaming: false
    )

    public enum Voice: String, CaseIterable, Codable {
        // Chirp 3 HD voices (requires HD allowlist in GCP project)
        case chirp3HdRuRu = "ru-RU-Chirp3-HD-Charon"
        // Neural2 fallback (generally available)
        case neural2A   = "ru-RU-Neural2-A"
        case neural2B   = "ru-RU-Neural2-B"
        case neural2C   = "ru-RU-Neural2-C"
        case neural2D   = "ru-RU-Neural2-D"
        // Wavenet fallback
        case wavenetA   = "ru-RU-Wavenet-A"
        case wavenetB   = "ru-RU-Wavenet-B"

        public var displayName: String {
            switch self {
            case .chirp3HdRuRu: return "Chirp 3 HD Charon (Russian)"
            case .neural2A: return "Neural2-A (Russian, Female)"
            case .neural2B: return "Neural2-B (Russian, Male)"
            case .neural2C: return "Neural2-C (Russian, Female)"
            case .neural2D: return "Neural2-D (Russian, Male)"
            case .wavenetA: return "Wavenet-A (Russian, Female)"
            case .wavenetB: return "Wavenet-B (Russian, Male)"
            }
        }

        public var audioEncoding: String { "LINEAR16" }
        public var sampleRateHertz: Int { 24000 }
        public var isHD: Bool { self == .chirp3HdRuRu }
    }

    public var apiKey: String?
    public var selectedVoice: Voice
    public var speakingRate: Double
    public var pitch: Double

    private let http: any HTTPClient
    private static let endpoint = URL(string: "https://texttospeech.googleapis.com/v1/text:synthesize")!

    public init(
        http: any HTTPClient,
        voice: Voice = .neural2D,
        speakingRate: Double = 1.0,
        pitch: Double = 0.0
    ) {
        self.http = http
        self.selectedVoice = voice
        self.speakingRate = speakingRate
        self.pitch = pitch
    }

    public func synthesize(text: String) async throws -> Data {
        guard let key = apiKey, !key.isEmpty else {
            throw TTSError.notConfigured("Требуется Google API key")
        }
        let body = try buildRequestBody(text: text)
        var url = Self.endpoint
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "key", value: key)]
        url = components.url!

        let req = HTTPRequest(
            url: url,
            method: "POST",
            headers: ["Content-Type": "application/json; charset=utf-8"],
            body: body
        )
        let response: HTTPResponse
        do {
            response = try await http.send(req)
        } catch let e as HTTPError {
            switch e {
            case .httpStatus(let code, let msg): throw TTSError.httpError(code, msg)
            default: throw TTSError.networkError(e)
            }
        }
        return try decodeResponse(data: response.data)
    }

    // MARK: - Request/response (public for unit testing)

    public func buildRequestBody(text: String) throws -> Data {
        let payload: [String: Any] = [
            "input": ["text": text],
            "voice": [
                "languageCode": "ru-RU",
                "name": selectedVoice.rawValue,
            ],
            "audioConfig": [
                "audioEncoding": selectedVoice.audioEncoding,
                "speakingRate": speakingRate,
                "pitch": pitch,
                "sampleRateHertz": selectedVoice.sampleRateHertz,
            ],
        ]
        return try JSONSerialization.data(withJSONObject: payload)
    }

    public func decodeResponse(data: Data) throws -> Data {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let audioContent = json["audioContent"] as? String,
              let audioData = Data(base64Encoded: audioContent)
        else {
            let preview = String(data: data.prefix(200), encoding: .utf8) ?? "<binary>"
            throw TTSError.synthesisError("Неожиданный формат ответа Google: \(preview)")
        }
        return audioData
    }
}
