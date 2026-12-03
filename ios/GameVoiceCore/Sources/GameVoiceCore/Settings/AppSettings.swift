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

    // Queue — room for multi-sentence growth (partial then full) without dropping the tail.
    public var dropPolicy: DropPolicy = .natural
    public var maxQueueSize: Int = 5
    public var maxQueueAgeSec: Double = 8.0

    // TTS
    public var selectedProviderID: TTSProviderID = .apple
    /// Apple AVSpeech multiplier (0.5…2.0); `1.0` == system default rate.
    public var appleSpeakingRate: Double = AppleSpeechRate.defaultMultiplier
    /// Global default Google voice name (catalog identifier).
    public var googleVoiceID: String = GoogleCloudTTSProvider.Voice.neural2D.rawValue
    public var googleSpeakingRate: Double = 1.0
    public var azureRegion: String = "eastus"
    /// Global default Azure voice ShortName.
    public var azureVoiceID: String = AzureNeuralTTSProvider.Voice.dmitryNeural.rawValue
    public var azureSpeakingRate: String = "+0%"

    /// Compatibility bridge for older call sites.
    public var googleVoice: GoogleCloudTTSProvider.Voice {
        get { GoogleCloudTTSProvider.Voice(rawValue: googleVoiceID) ?? .neural2D }
        set { googleVoiceID = newValue.rawValue }
    }

    public var azureVoice: AzureNeuralTTSProvider.Voice {
        get { AzureNeuralTTSProvider.Voice(rawValue: azureVoiceID) ?? .dmitryNeural }
        set { azureVoiceID = newValue.rawValue }
    }

    // Audio
    public var outputVolume: Float = 1.0

    // Cache
    public var cacheMaxMB: Int = 100

    // Language
    public var subtitleLanguage: SubtitleLanguage = .russian

    // Debug overlay — off by default (even in Debug); enable via Settings toggle.
    public var showDebugOverlay: Bool = false

    // Demo
    public var demoModeEnabled: Bool = false

    /// Last language-reassignment note shown in Character Voices UI.
    public var voiceLanguageNote: String? = nil

    /// Back-camera lens kind raw value (`ultraWide` / `wide` / `telephoto`).
    public var selectedCameraLens: String = "wide"

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case ocrFPS, subtitleRegion, settleMs, cooldownMs, textExpirySec, stabilityCount
        case dropPolicy, maxQueueSize, maxQueueAgeSec
        case selectedProviderID, appleSpeakingRate, googleVoiceID, googleSpeakingRate
        case azureRegion, azureVoiceID, azureSpeakingRate
        case outputVolume, cacheMaxMB, subtitleLanguage
        case showDebugOverlay, demoModeEnabled, voiceLanguageNote
        case selectedCameraLens
        // Legacy keys
        case googleVoice, azureVoice
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ocrFPS = try c.decodeIfPresent(Double.self, forKey: .ocrFPS) ?? 4.0
        subtitleRegion = try c.decodeIfPresent(SubtitleRegion.self, forKey: .subtitleRegion) ?? .defaultRegion
        settleMs = try c.decodeIfPresent(Double.self, forKey: .settleMs) ?? 250
        cooldownMs = try c.decodeIfPresent(Double.self, forKey: .cooldownMs) ?? 200
        textExpirySec = try c.decodeIfPresent(Double.self, forKey: .textExpirySec) ?? 4.0
        stabilityCount = try c.decodeIfPresent(Int.self, forKey: .stabilityCount) ?? 2
        dropPolicy = try c.decodeIfPresent(DropPolicy.self, forKey: .dropPolicy) ?? .natural
        maxQueueSize = try c.decodeIfPresent(Int.self, forKey: .maxQueueSize) ?? 5
        maxQueueAgeSec = try c.decodeIfPresent(Double.self, forKey: .maxQueueAgeSec) ?? 8.0
        selectedProviderID = try c.decodeIfPresent(TTSProviderID.self, forKey: .selectedProviderID) ?? .apple
        appleSpeakingRate = try c.decodeIfPresent(Double.self, forKey: .appleSpeakingRate)
            ?? AppleSpeechRate.defaultMultiplier
        if let id = try c.decodeIfPresent(String.self, forKey: .googleVoiceID) {
            googleVoiceID = id
        } else if let legacy = try c.decodeIfPresent(GoogleCloudTTSProvider.Voice.self, forKey: .googleVoice) {
            googleVoiceID = legacy.rawValue
        } else {
            googleVoiceID = GoogleCloudTTSProvider.Voice.neural2D.rawValue
        }
        googleSpeakingRate = try c.decodeIfPresent(Double.self, forKey: .googleSpeakingRate) ?? 1.0
        azureRegion = try c.decodeIfPresent(String.self, forKey: .azureRegion) ?? "eastus"
        if let id = try c.decodeIfPresent(String.self, forKey: .azureVoiceID) {
            azureVoiceID = id
        } else if let legacy = try c.decodeIfPresent(AzureNeuralTTSProvider.Voice.self, forKey: .azureVoice) {
            azureVoiceID = legacy.rawValue
        } else {
            azureVoiceID = AzureNeuralTTSProvider.Voice.dmitryNeural.rawValue
        }
        azureSpeakingRate = try c.decodeIfPresent(String.self, forKey: .azureSpeakingRate) ?? "+0%"
        outputVolume = try c.decodeIfPresent(Float.self, forKey: .outputVolume) ?? 1.0
        cacheMaxMB = try c.decodeIfPresent(Int.self, forKey: .cacheMaxMB) ?? 100
        subtitleLanguage = try c.decodeIfPresent(SubtitleLanguage.self, forKey: .subtitleLanguage) ?? .russian
        showDebugOverlay = try c.decodeIfPresent(Bool.self, forKey: .showDebugOverlay) ?? false
        demoModeEnabled = try c.decodeIfPresent(Bool.self, forKey: .demoModeEnabled) ?? false
        voiceLanguageNote = try c.decodeIfPresent(String.self, forKey: .voiceLanguageNote)
        selectedCameraLens = try c.decodeIfPresent(String.self, forKey: .selectedCameraLens) ?? "wide"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ocrFPS, forKey: .ocrFPS)
        try c.encode(subtitleRegion, forKey: .subtitleRegion)
        try c.encode(settleMs, forKey: .settleMs)
        try c.encode(cooldownMs, forKey: .cooldownMs)
        try c.encode(textExpirySec, forKey: .textExpirySec)
        try c.encode(stabilityCount, forKey: .stabilityCount)
        try c.encode(dropPolicy, forKey: .dropPolicy)
        try c.encode(maxQueueSize, forKey: .maxQueueSize)
        try c.encode(maxQueueAgeSec, forKey: .maxQueueAgeSec)
        try c.encode(selectedProviderID, forKey: .selectedProviderID)
        try c.encode(appleSpeakingRate, forKey: .appleSpeakingRate)
        try c.encode(googleVoiceID, forKey: .googleVoiceID)
        try c.encode(googleSpeakingRate, forKey: .googleSpeakingRate)
        try c.encode(azureRegion, forKey: .azureRegion)
        try c.encode(azureVoiceID, forKey: .azureVoiceID)
        try c.encode(azureSpeakingRate, forKey: .azureSpeakingRate)
        try c.encode(outputVolume, forKey: .outputVolume)
        try c.encode(cacheMaxMB, forKey: .cacheMaxMB)
        try c.encode(subtitleLanguage, forKey: .subtitleLanguage)
        try c.encode(showDebugOverlay, forKey: .showDebugOverlay)
        try c.encode(demoModeEnabled, forKey: .demoModeEnabled)
        try c.encodeIfPresent(voiceLanguageNote, forKey: .voiceLanguageNote)
        try c.encode(selectedCameraLens, forKey: .selectedCameraLens)
    }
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
