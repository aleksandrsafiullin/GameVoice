import Foundation

// MARK: - Supported subtitle OCR + TTS languages

public enum SubtitleLanguage: String, Codable, CaseIterable, Identifiable {
    case russian    = "ru"
    case english    = "en"
    case spanish    = "es"
    case french     = "fr"
    case chinese    = "zh"
    case arabic     = "ar"

    public var id: String { rawValue }

    // MARK: - Display

    public var displayName: String {
        switch self {
        case .russian:  return "Русский"
        case .english:  return "English"
        case .spanish:  return "Español"
        case .french:   return "Français"
        case .chinese:  return "中文（简体）"
        case .arabic:   return "العربية"
        }
    }

    public var isRTL: Bool { self == .arabic }

    // MARK: - Vision OCR recognition language

    /// BCP-47 tag passed to VNRecognizeTextRequest.recognitionLanguages.
    public var visionLanguage: String {
        switch self {
        case .russian:  return "ru-RU"
        case .english:  return "en-US"
        case .spanish:  return "es-ES"
        case .french:   return "fr-FR"
        case .chinese:  return "zh-Hans"
        case .arabic:   return "ar-SA"
        }
    }

    // MARK: - Apple AVSpeechSynthesizer BCP-47 tag

    public var avSpeechLanguage: String {
        switch self {
        case .russian:  return "ru-RU"
        case .english:  return "en-US"
        case .spanish:  return "es-ES"
        case .french:   return "fr-FR"
        case .chinese:  return "zh-CN"
        case .arabic:   return "ar-SA"
        }
    }

    // MARK: - Google Cloud TTS language code

    /// Used in VoiceAssignment.voiceID patterns for Google.
    public var googleLanguageCode: String {
        switch self {
        case .russian:  return "ru-RU"
        case .english:  return "en-US"
        case .spanish:  return "es-ES"
        case .french:   return "fr-FR"
        case .chinese:  return "cmn-CN"
        case .arabic:   return "ar-XA"
        }
    }

    // MARK: - Azure Neural TTS language code

    public var azureLanguageCode: String {
        switch self {
        case .russian:  return "ru-RU"
        case .english:  return "en-US"
        case .spanish:  return "es-ES"
        case .french:   return "fr-FR"
        case .chinese:  return "zh-CN"
        case .arabic:   return "ar-SA"
        }
    }
}

// MARK: - Language-specific voice tables (verified from official docs)
// Sources:
// Google: https://cloud.google.com/text-to-speech/docs/voices
// Azure:  https://learn.microsoft.com/en-us/azure/ai-services/speech-service/language-support#text-to-speech

public struct LanguageVoiceTable {
    public struct Entry {
        public let voiceID: String
        public let displayName: String
        public let isFemale: Bool
        public let providerID: String
    }

    // MARK: Google Cloud TTS (Neural2 / Wavenet; Chirp 3 HD English-only as of 2026)

    public static let googleVoices: [SubtitleLanguage: [Entry]] = [
        .russian: [
            Entry(voiceID: "ru-RU-Neural2-A", displayName: "Neural2-A (F)", isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Neural2-C", displayName: "Neural2-C (F)", isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Neural2-D", displayName: "Neural2-D (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .english: [
            // Chirp 3 HD available for en-US
            Entry(voiceID: "en-US-Chirp3-HD-Aoede",  displayName: "Chirp3-HD Aoede (F)",  isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "en-US-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "en-US-Neural2-A",         displayName: "Neural2-A (F)",         isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "en-US-Neural2-D",         displayName: "Neural2-D (M)",         isFemale: false, providerID: "google_cloud"),
        ],
        .spanish: [
            // Chirp 3 HD NOT confirmed for es-ES as of this writing; using Neural2
            Entry(voiceID: "es-ES-Neural2-A", displayName: "Neural2-A (F)", isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "es-ES-Neural2-B", displayName: "Neural2-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .french: [
            // Chirp 3 HD NOT confirmed for fr-FR; using Neural2
            Entry(voiceID: "fr-FR-Neural2-A", displayName: "Neural2-A (F)", isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "fr-FR-Neural2-B", displayName: "Neural2-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .chinese: [
            // Chirp 3 HD NOT confirmed for cmn-CN; Wavenet available
            Entry(voiceID: "cmn-CN-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "cmn-CN-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .arabic: [
            // Chirp 3 HD NOT confirmed for ar-XA; Wavenet available
            Entry(voiceID: "ar-XA-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ar-XA-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
    ]

    // MARK: Azure Neural TTS
    // All voices verified from Microsoft docs (see DECISIONS.md for URL)

    public static let azureVoices: [SubtitleLanguage: [Entry]] = [
        .russian: [
            Entry(voiceID: "ru-RU-SvetlanaNeural", displayName: "Svetlana (F)", isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "ru-RU-DariyaNeural",   displayName: "Dariya (F)",   isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "ru-RU-DmitryNeural",   displayName: "Dmitry (M)",   isFemale: false, providerID: "azure_neural"),
        ],
        .english: [
            Entry(voiceID: "en-US-JennyNeural", displayName: "Jenny (F)", isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "en-US-AriaNeural",  displayName: "Aria (F)",  isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "en-US-GuyNeural",   displayName: "Guy (M)",   isFemale: false, providerID: "azure_neural"),
        ],
        .spanish: [
            Entry(voiceID: "es-ES-ElviraNeural", displayName: "Elvira (F)", isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "es-ES-AlvaroNeural", displayName: "Alvaro (M)", isFemale: false, providerID: "azure_neural"),
        ],
        .french: [
            Entry(voiceID: "fr-FR-DeniseNeural", displayName: "Denise (F)", isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "fr-FR-HenriNeural",  displayName: "Henri (M)",  isFemale: false, providerID: "azure_neural"),
        ],
        .chinese: [
            Entry(voiceID: "zh-CN-XiaoxiaoNeural", displayName: "Xiaoxiao (F)", isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "zh-CN-YunxiNeural",    displayName: "Yunxi (M)",    isFemale: false, providerID: "azure_neural"),
        ],
        .arabic: [
            Entry(voiceID: "ar-SA-ZariyahNeural", displayName: "Zariyah (F)", isFemale: true,  providerID: "azure_neural"),
            Entry(voiceID: "ar-SA-HamedNeural",   displayName: "Hamed (M)",   isFemale: false, providerID: "azure_neural"),
        ],
    ]
}
