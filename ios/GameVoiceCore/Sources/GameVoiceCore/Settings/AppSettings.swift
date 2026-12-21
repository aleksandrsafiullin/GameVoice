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
    public static let centered = SubtitleRegion(x: 0.08, y: 0.37, width: 0.84, height: 0.26)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// The next required action survives a trip to Settings, including an iOS restart
/// after changing camera permission. Old installations have no completed setup.
public enum RecognitionSetupStep: String, Codable, CaseIterable {
    case interfaceLanguage, subtitleLanguage, camera, region, voice, complete

    public var needsCamera: Bool {
        self != .interfaceLanguage && self != .subtitleLanguage
    }
}

public struct AppSettings: Codable, Equatable {
    private static let defaultOCRFPS = 5.0
    public static let defaultCooldownMs = 400.0
    public static let defaultDeduplicationWindow = 10.0

    // OCR
    public var ocrFPS: Double = Self.defaultOCRFPS
    public var subtitleRegion: SubtitleRegion = .defaultRegion

    // Stabilizer
    public var settleMs: Double = 250
    public var cooldownMs: Double = Self.defaultCooldownMs
    public var textExpirySec: Double = Self.defaultDeduplicationWindow
    public var stabilityCount: Int = 2

    // Queue — keep short so speech stays current with gameplay (low latency).
    public var dropPolicy: DropPolicy = .natural
    public var maxQueueSize: Int = 2
    public var maxQueueAgeSec: Double = 3.0

    // TTS
    public var selectedProviderID: TTSProviderID = .apple
    /// Apple AVSpeech multiplier (0.5…2.0); `1.0` == system default rate.
    public var appleSpeakingRate: Double = AppleSpeechRate.defaultMultiplier
    /// Global default Google voice name (catalog identifier).
    public var googleVoiceID: String = GoogleCloudTTSProvider.Voice.neural2D.rawValue
    public var googleSpeakingRate: Double = 1.0
    public static let openAISpeakingRateRange = 0.5...2.0
    /// Playback multiplier for OpenAI audio, including cached and preview clips.
    public var openAISpeakingRate: Double = 1.0

    /// Compatibility bridge for older call sites.
    public var googleVoice: GoogleCloudTTSProvider.Voice {
        get { GoogleCloudTTSProvider.Voice(rawValue: googleVoiceID) ?? .neural2D }
        set { googleVoiceID = newValue.rawValue }
    }

    // Audio
    public var outputVolume: Float = 1.0

    // Cache
    public var cacheMaxMB: Int = 100

    // Language
    public var subtitleLanguage: SubtitleLanguage = .russian
    public var setupStep: RecognitionSetupStep = .interfaceLanguage

    // Debug overlay — off by default (even in Debug); enable via Settings toggle.
    public var showDebugOverlay: Bool = false

    /// Last language-reassignment note shown in Character Voices UI.
    public var voiceLanguageNote: String? = nil

    /// Back-camera lens kind raw value (`ultraWide` / `wide` / `telephoto`).
    public var selectedCameraLens: String = "wide"

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case timingDefaultsVersion
        case ocrFPS, subtitleRegion, settleMs, cooldownMs, textExpirySec, stabilityCount
        case dropPolicy, maxQueueSize, maxQueueAgeSec
        case selectedProviderID, appleSpeakingRate, googleVoiceID, googleSpeakingRate, openAISpeakingRate
        case outputVolume, cacheMaxMB, subtitleLanguage, setupStep
        case showDebugOverlay, voiceLanguageNote
        case selectedCameraLens
        // Legacy keys (decoded and discarded — removed cloud provider)
        case googleVoice, azureVoice, azureRegion, azureVoiceID, azureSpeakingRate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ocrFPS = try c.decodeIfPresent(Double.self, forKey: .ocrFPS) ?? Self.defaultOCRFPS
        subtitleRegion = try c.decodeIfPresent(SubtitleRegion.self, forKey: .subtitleRegion) ?? .defaultRegion
        settleMs = try c.decodeIfPresent(Double.self, forKey: .settleMs) ?? 250
        cooldownMs = try c.decodeIfPresent(Double.self, forKey: .cooldownMs) ?? Self.defaultCooldownMs
        textExpirySec = try c.decodeIfPresent(Double.self, forKey: .textExpirySec) ?? Self.defaultDeduplicationWindow
        // Older settings wrote the defaults even if the user never edited them.
        if try c.decodeIfPresent(Int.self, forKey: .timingDefaultsVersion) == nil {
            if ocrFPS == 4 { ocrFPS = Self.defaultOCRFPS }
            if cooldownMs == 200 { cooldownMs = Self.defaultCooldownMs }
            if textExpirySec == 4 { textExpirySec = Self.defaultDeduplicationWindow }
        }
        stabilityCount = try c.decodeIfPresent(Int.self, forKey: .stabilityCount) ?? 2
        dropPolicy = try c.decodeIfPresent(DropPolicy.self, forKey: .dropPolicy) ?? .natural
        maxQueueSize = try c.decodeIfPresent(Int.self, forKey: .maxQueueSize) ?? 2
        maxQueueAgeSec = try c.decodeIfPresent(Double.self, forKey: .maxQueueAgeSec) ?? 3.0
        // TTSProviderID.init(from:) maps legacy removed provider IDs → .apple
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
        let savedRate = try c.decodeIfPresent(Double.self, forKey: .openAISpeakingRate) ?? 1.0
        openAISpeakingRate = min(max(savedRate, Self.openAISpeakingRateRange.lowerBound),
                                 Self.openAISpeakingRateRange.upperBound)
        // Tolerate legacy removed-provider keys without retaining them.
        _ = try c.decodeIfPresent(String.self, forKey: .azureRegion)
        _ = try c.decodeIfPresent(String.self, forKey: .azureVoiceID)
        _ = try c.decodeIfPresent(Double.self, forKey: .azureSpeakingRate)
        _ = try c.decodeIfPresent(String.self, forKey: .azureVoice)
        outputVolume = try c.decodeIfPresent(Float.self, forKey: .outputVolume) ?? 1.0
        cacheMaxMB = try c.decodeIfPresent(Int.self, forKey: .cacheMaxMB) ?? 100
        subtitleLanguage = try c.decodeIfPresent(SubtitleLanguage.self, forKey: .subtitleLanguage) ?? .russian
        setupStep = try c.decodeIfPresent(RecognitionSetupStep.self, forKey: .setupStep) ?? .interfaceLanguage
        showDebugOverlay = try c.decodeIfPresent(Bool.self, forKey: .showDebugOverlay) ?? false
        voiceLanguageNote = try c.decodeIfPresent(String.self, forKey: .voiceLanguageNote)
        selectedCameraLens = try c.decodeIfPresent(String.self, forKey: .selectedCameraLens) ?? "wide"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(1, forKey: .timingDefaultsVersion)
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
        try c.encode(openAISpeakingRate, forKey: .openAISpeakingRate)
        try c.encode(outputVolume, forKey: .outputVolume)
        try c.encode(cacheMaxMB, forKey: .cacheMaxMB)
        try c.encode(subtitleLanguage, forKey: .subtitleLanguage)
        try c.encode(setupStep, forKey: .setupStep)
        try c.encode(showDebugOverlay, forKey: .showDebugOverlay)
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
