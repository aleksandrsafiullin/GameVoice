import Foundation

// MARK: - TTS provider registry
// To add a provider: one new file implementing TTSProvider, plus one entry here.

public enum TTSProviderID: String, CaseIterable, Codable {
    case apple       = "apple"
    case googleCloud = "google_cloud"

    /// Unknown / removed legacy provider IDs decode as `.apple` so old settings migrate safely.
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        switch raw {
        case TTSProviderID.apple.rawValue:
            self = .apple
        case TTSProviderID.googleCloud.rawValue:
            self = .googleCloud
        case "azure_neural": // legacy removed provider → Apple
            self = .apple
        default:
            self = .apple
        }
    }
}

#if !os(Linux)
public final class TTSRegistry {
    private let http: any HTTPClient

    public init(http: any HTTPClient) {
        self.http = http
    }

    /// All available providers in display order.
    public lazy var allProviders: [any TTSProvider] = [
        AppleTTSProvider(),
        GoogleCloudTTSProvider(http: http),
        // Register new providers here
    ]

    public func provider(for id: TTSProviderID) -> (any TTSProvider)? {
        allProviders.first { $0.info.id == id.rawValue }
    }
}
#endif
