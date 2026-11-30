import Foundation

// MARK: - Azure Neural TTS provider
// REST API: https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech
// Endpoint: https://<region>.tts.speech.microsoft.com/cognitiveservices/v1

public final class AzureNeuralTTSProvider: TTSProvider, @unchecked Sendable {
    public let info = TTSProviderInfo(
        id: "azure_neural",
        displayName: "Azure Neural TTS",
        needsAPIKey: true,
        supportsStreaming: false
    )

    /// Legacy enum for AppSettings Codable. Prefer `voiceName`.
    public enum Voice: String, CaseIterable, Codable {
        case dmitryNeural  = "ru-RU-DmitryNeural"
        case svetlanaNeural = "ru-RU-SvetlanaNeural"
        case dariyaNeural  = "ru-RU-DariyaNeural"

        public var displayName: String {
            switch self {
            case .dmitryNeural:  return "Dmitry (Male)"
            case .svetlanaNeural: return "Svetlana (Female)"
            case .dariyaNeural:  return "Dariya (Female)"
            }
        }
        public var gender: String {
            switch self {
            case .dmitryNeural: return "Male"
            case .svetlanaNeural, .dariyaNeural: return "Female"
            }
        }
    }

    public var subscriptionKey: String?
    public var region: String
    public var voiceName: String
    public var languageCode: String
    public var speakingRate: String
    public var pitch: String

    public var selectedVoice: Voice {
        get { Voice(rawValue: voiceName) ?? .dmitryNeural }
        set {
            voiceName = newValue.rawValue
            if languageCode.isEmpty || languageCode == "ru-RU" {
                languageCode = Self.localePrefix(from: newValue.rawValue) ?? "ru-RU"
            }
        }
    }

    private let http: any HTTPClient

    public init(
        http: any HTTPClient,
        region: String = "eastus",
        voice: Voice = .dmitryNeural,
        speakingRate: String = "+0%",
        pitch: String = "+0Hz",
        languageCode: String? = nil
    ) {
        self.http = http
        self.region = region
        self.voiceName = voice.rawValue
        self.languageCode = languageCode ?? (Self.localePrefix(from: voice.rawValue) ?? "ru-RU")
        self.speakingRate = speakingRate
        self.pitch = pitch
    }

    public init(
        http: any HTTPClient,
        region: String,
        voiceName: String,
        languageCode: String,
        speakingRate: String = "+0%",
        pitch: String = "+0Hz"
    ) {
        self.http = http
        self.region = region
        self.voiceName = voiceName
        self.languageCode = languageCode
        self.speakingRate = speakingRate
        self.pitch = pitch
    }

    public func synthesize(text: String) async throws -> Data {
        guard let key = subscriptionKey, !key.isEmpty else {
            throw TTSError.notConfigured("Azure subscription key required")
        }
        guard !region.isEmpty else {
            throw TTSError.notConfigured("Azure region required")
        }
        let ssml = buildSSML(text: text)
        let url = endpointURL()
        let req = HTTPRequest(
            url: url,
            method: "POST",
            headers: [
                "Ocp-Apim-Subscription-Key": key,
                "Content-Type": "application/ssml+xml",
                "X-Microsoft-OutputFormat": "audio-24khz-96kbitrate-mono-mp3",
                "User-Agent": "GameVoice-iOS/1.0",
            ],
            body: ssml.data(using: .utf8)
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
        return response.data
    }

    // MARK: - Request building (public for unit testing)

    public func endpointURL() -> URL {
        URL(string: "https://\(region).tts.speech.microsoft.com/cognitiveservices/v1")!
    }

    public func buildSSML(text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return """
        <speak version='1.0' xml:lang='\(languageCode)'>
          <voice name='\(voiceName)'>
            <prosody rate='\(speakingRate)' pitch='\(pitch)'>
              \(escaped)
            </prosody>
          </voice>
        </speak>
        """
    }

    public static func localePrefix(from voiceName: String) -> String? {
        let parts = voiceName.split(separator: "-")
        guard parts.count >= 2 else { return nil }
        return "\(parts[0])-\(parts[1])"
    }
}
