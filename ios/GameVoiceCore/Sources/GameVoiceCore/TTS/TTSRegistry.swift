import Foundation

// MARK: - TTS provider registry
// To add a provider: one new file implementing TTSProvider, plus one entry here.

public enum TTSProviderID: String, CaseIterable, Codable {
    case apple       = "apple"
    case googleCloud = "google_cloud"
    case openAI      = "openai"

    /// Unknown / removed legacy provider IDs decode as `.apple` so old settings migrate safely.
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        self = TTSProviderID(rawValue: raw) ?? .apple
    }
}

#if !os(Linux)
public final class TTSRegistry {
    private let http: any HTTPClient

    public init(http: any HTTPClient) {
        self.http = http
    }

    private lazy var systemProviders: [any TTSProvider] = [
        AppleTTSProvider(),
        GoogleCloudTTSProvider(http: http)
    ]

    public var openAIProvider = OpenAIRealtimeTTSProvider()

    /// All available providers in display order.
    public var allProviders: [any TTSProvider] { systemProviders + [openAIProvider] }

    public func provider(for id: TTSProviderID) -> (any TTSProvider)? {
        allProviders.first { $0.info.id == id.rawValue }
    }
}
#endif
