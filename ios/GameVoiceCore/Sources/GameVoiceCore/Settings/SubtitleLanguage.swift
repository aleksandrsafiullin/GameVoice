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

// MARK: - Language-specific voice tables
// All Google voice names verified from:
//   https://cloud.google.com/text-to-speech/docs/list-voices-and-types
//   https://cloud.google.com/text-to-speech/docs/chirp3-hd
// All Azure voice names verified from:
//   https://learn.microsoft.com/en-us/azure/ai-services/speech-service/language-support#text-to-speech

public struct LanguageVoiceTable {
    public struct Entry {
        public let voiceID: String
        public let displayName: String
        public let isFemale: Bool
        public let providerID: String
    }

    // MARK: Google Cloud TTS — Chirp 3 HD primary, Neural2/Wavenet fallback
    // Chirp 3 HD is available for ALL 6 target languages (confirmed from docs).
    // Note: ru-RU has NO Neural2 voices; only Chirp 3 HD and Wavenet exist for Russian.

    public static let googleVoices: [SubtitleLanguage: [Entry]] = [
        .russian: [
            // Chirp 3 HD — 8 voices confirmed for ru-RU (Aoede, Charon, Fenrir, Kore, Leda, Orus, Puck, Zephyr)
            Entry(voiceID: "ru-RU-Chirp3-HD-Aoede",  displayName: "Chirp3-HD Aoede (F)",  isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Chirp3-HD-Kore",   displayName: "Chirp3-HD Kore (F)",   isFemale: true,  providerID: "google_cloud"),
            // Wavenet fallback (no Neural2 exists for ru-RU)
            Entry(voiceID: "ru-RU-Wavenet-A",         displayName: "Wavenet-A (F)",         isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Wavenet-B",         displayName: "Wavenet-B (M)",         isFemale: false, providerID: "google_cloud"),
        ],
        .english: [
            Entry(voiceID: "en-US-Chirp3-HD-Aoede",  displayName: "Chirp3-HD Aoede (F)",  isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "en-US-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .spanish: [
            // Chirp 3 HD confirmed for es-ES (Zephyr F, Zubenelgenubi M)
            Entry(voiceID: "es-ES-Chirp3-HD-Zephyr",          displayName: "Chirp3-HD Zephyr (F)",       isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "es-ES-Chirp3-HD-Zubenelgenubi",   displayName: "Chirp3-HD Zubenelgenubi (M)",isFemale: false, providerID: "google_cloud"),
            // Neural2 confirmed for es-ES (Neural2-A F, Neural2-F M — not A/B)
            Entry(voiceID: "es-ES-Neural2-A",                 displayName: "Neural2-A (F)",              isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "es-ES-Neural2-F",                 displayName: "Neural2-F (M)",              isFemale: false, providerID: "google_cloud"),
        ],
        .french: [
            // Chirp 3 HD confirmed for fr-FR
            Entry(voiceID: "fr-FR-Chirp3-HD-Aoede",  displayName: "Chirp3-HD Aoede (F)",  isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "fr-FR-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            // Neural2 confirmed for fr-FR (only F and G exist — not A/B)
            Entry(voiceID: "fr-FR-Neural2-F",         displayName: "Neural2-F (F)",         isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "fr-FR-Neural2-G",         displayName: "Neural2-G (M)",         isFemale: false, providerID: "google_cloud"),
        ],
        .chinese: [
            // Chirp 3 HD confirmed for cmn-CN
            Entry(voiceID: "cmn-CN-Chirp3-HD-Aoede",  displayName: "Chirp3-HD Aoede (F)",  isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "cmn-CN-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            // Wavenet fallback (no Neural2 for cmn-CN)
            Entry(voiceID: "cmn-CN-Wavenet-A",         displayName: "Wavenet-A (F)",         isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "cmn-CN-Wavenet-B",         displayName: "Wavenet-B (M)",         isFemale: false, providerID: "google_cloud"),
        ],
        .arabic: [
            // Chirp 3 HD confirmed for ar-XA
            Entry(voiceID: "ar-XA-Chirp3-HD-Aoede",  displayName: "Chirp3-HD Aoede (F)",  isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ar-XA-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            // Wavenet fallback (no Neural2 for ar-XA)
            Entry(voiceID: "ar-XA-Wavenet-A",         displayName: "Wavenet-A (F)",         isFemale: true,  providerID: "google_cloud"),
            Entry(voiceID: "ar-XA-Wavenet-B",         displayName: "Wavenet-B (M)",         isFemale: false, providerID: "google_cloud"),
        ],
    ]

    // MARK: Azure Neural TTS — all names verified from Microsoft docs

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
