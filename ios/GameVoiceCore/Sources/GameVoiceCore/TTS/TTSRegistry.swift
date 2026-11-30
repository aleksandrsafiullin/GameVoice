import Foundation

// MARK: - TTS provider registry
// To add a provider: one new file implementing TTSProvider, plus one entry here.

public enum TTSProviderID: String, CaseIterable, Codable {
    case apple       = "apple"
    case googleCloud = "google_cloud"
    case azureNeural = "azure_neural"
    // Add new provider IDs here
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
        AzureNeuralTTSProvider(http: http),
        // Register new providers here
    ]

    public func provider(for id: TTSProviderID) -> (any TTSProvider)? {
        allProviders.first { $0.info.id == id.rawValue }
    }
}
#endif
