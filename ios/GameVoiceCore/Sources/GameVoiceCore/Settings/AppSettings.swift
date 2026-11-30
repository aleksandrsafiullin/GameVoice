import Foundation

// MARK: - Application settings model
// Stored in UserDefaults for non-sensitive values.
// API keys go to KeychainStorage.

public struct SubtitleRegion: Codable, Equatable {
    /// Normalized coordinates [0,1] relative to frame size.
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let defaultRegion = SubtitleRegion(x: 0.1, y: 0.75, width: 0.8, height: 0.2)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct AppSettings: Codable, Equatable {
    // OCR
    public var ocrFPS: Double = 4.0
    public var subtitleRegion: SubtitleRegion = .defaultRegion

    // Stabilizer
    public var settleMs: Double = 250
    public var cooldownMs: Double = 200
    public var textExpirySec: Double = 4.0
    public var stabilityCount: Int = 2

    // Queue
    public var dropPolicy: DropPolicy = .natural
    public var maxQueueSize: Int = 2
    public var maxQueueAgeSec: Double = 3.0

    // TTS
    public var selectedProviderID: TTSProviderID = .apple
    public var googleVoice: GoogleCloudTTSProvider.Voice = .neural2D
    public var googleSpeakingRate: Double = 1.0
    public var azureRegion: String = "eastus"
    public var azureVoice: AzureNeuralTTSProvider.Voice = .dmitryNeural
    public var azureSpeakingRate: String = "+0%"

    // Audio
    public var outputVolume: Float = 1.0

    // Cache
    public var cacheMaxMB: Int = 100

    // Language
    public var subtitleLanguage: SubtitleLanguage = .russian

    // Debug overlay (on by default in Debug builds, off in Release)
    #if DEBUG
    public var showDebugOverlay: Bool = true
    #else
    public var showDebugOverlay: Bool = false
    #endif

    // Demo
    public var demoModeEnabled: Bool = false

    public init() {}
}

// MARK: - UserDefaults persistence

public final class SettingsStore {
    private let defaults: UserDefaults
    private let key = "AppSettings_v1"

    public init(suiteName: String? = nil) {
        self.defaults = suiteName.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    public func load() -> AppSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    public func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}
