import Foundation

// MARK: - Google Cloud Text-to-Speech provider
// REST API: https://cloud.google.com/text-to-speech/docs/reference/rest/v1/text:synthesize
// Voice names come from voices:list (or LanguageVoiceTable offline fallback) — not hardcoded.

public final class GoogleCloudTTSProvider: TTSProvider, @unchecked Sendable {
    public let info = TTSProviderInfo(
        id: "google_cloud",
        displayName: "Google Cloud TTS",
        needsAPIKey: true,
        supportsStreaming: false
    )

    /// Legacy enum kept for AppSettings Codable / older UI. Prefer `voiceName`.
    public enum Voice: String, CaseIterable, Codable {
        case chirp3HdRuRu = "ru-RU-Chirp3-HD-Charon"
        case neural2A   = "ru-RU-Neural2-A"
        case neural2B   = "ru-RU-Neural2-B"
        case neural2C   = "ru-RU-Neural2-C"
        case neural2D   = "ru-RU-Neural2-D"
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
    }

    public var apiKey: String?
    /// Concrete Google voice name, e.g. "en-US-Neural2-A".
    public var voiceName: String
    /// BCP-47 language code sent in the synthesize request.
    public var languageCode: String
    public var speakingRate: Double
    public var pitch: Double
    public var audioEncoding: String = "LINEAR16"
    public var sampleRateHertz: Int = 24000

    /// Bridge for older call sites that still set `selectedVoice`.
    public var selectedVoice: Voice {
        get { Voice(rawValue: voiceName) ?? .neural2D }
        set {
            voiceName = newValue.rawValue
            if languageCode.isEmpty || languageCode == "ru-RU" {
                languageCode = Self.localePrefix(from: newValue.rawValue) ?? "ru-RU"
            }
        }
    }

    private let http: any HTTPClient
    private static let endpoint = URL(string: "https://texttospeech.googleapis.com/v1/text:synthesize")!

    public init(
        http: any HTTPClient,
        voice: Voice = .neural2D,
        speakingRate: Double = 1.0,
        pitch: Double = 0.0,
        languageCode: String? = nil
    ) {
        self.http = http
        self.voiceName = voice.rawValue
        self.languageCode = languageCode ?? (Self.localePrefix(from: voice.rawValue) ?? "ru-RU")
        self.speakingRate = speakingRate
        self.pitch = pitch
    }

    public init(
        http: any HTTPClient,
        voiceName: String,
        languageCode: String,
        speakingRate: Double = 1.0,
        pitch: Double = 0.0
    ) {
        self.http = http
        self.voiceName = voiceName
        self.languageCode = languageCode
        self.speakingRate = speakingRate
        self.pitch = pitch
    }

    public func synthesize(text: String) async throws -> Data {
        guard let key = apiKey, !key.isEmpty else {
            throw TTSError.notConfigured("Google API key required")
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
        let spokenText = speechSynthesisText(text)
        guard !spokenText.isEmpty else {
            throw TTSError.synthesisError("No text to synthesize")
        }
        let payload: [String: Any] = [
            "input": ["text": spokenText],
            "voice": [
                "languageCode": languageCode,
                "name": voiceName,
            ],
            "audioConfig": [
                "audioEncoding": audioEncoding,
                "speakingRate": speakingRate,
                "pitch": pitch,
                "sampleRateHertz": sampleRateHertz,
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
            throw TTSError.synthesisError("Unexpected Google response format: \(preview)")
        }
        return audioData
    }

    public static func localePrefix(from voiceName: String) -> String? {
        // "en-US-Neural2-A" → "en-US"; "cmn-CN-Wavenet-A" → "cmn-CN"
        let parts = voiceName.split(separator: "-")
        guard parts.count >= 2 else { return nil }
        return "\(parts[0])-\(parts[1])"
    }
}
