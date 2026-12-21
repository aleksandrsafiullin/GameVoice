import Foundation

// MARK: - Supported subtitle OCR + TTS languages (GTA set + Arabic)

/// Recognition / speech language for subtitles — not UI localization.
///
/// Target set: ru, en, fr, de, it, es-ES, es-MX, pt-BR, pl, ja, ko, zh-Hans, zh-Hant, ar.
/// Picker must be gated at runtime via `VNRecognizeTextRequest.supportedRecognitionLanguages`.
public enum SubtitleLanguage: String, Codable, CaseIterable, Identifiable {
    case russian = "ru"
    case english = "en"
    case french = "fr"
    case german = "de"
    case italian = "it"
    /// Spain Spanish (legacy raw value `"es"`).
    case spanishSpain = "es"
    /// Mexican / LatAm Spanish (es-419 family).
    case spanishMexico = "es-MX"
    case portugueseBrazil = "pt-BR"
    case polish = "pl"
    case japanese = "ja"
    case korean = "ko"
    /// Simplified Chinese (legacy raw value `"zh"`).
    case chineseSimplified = "zh"
    case chineseTraditional = "zh-Hant"
    case arabic = "ar"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .russian: return "Русский"
        case .english: return "English"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .italian: return "Italiano"
        case .spanishSpain: return "Español (ES)"
        case .spanishMexico: return "Español (MX)"
        case .portugueseBrazil: return "Português (BR)"
        case .polish: return "Polski"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .chineseSimplified: return "中文（简体）"
        case .chineseTraditional: return "中文（繁體）"
        case .arabic: return "العربية"
        }
    }

    public var isRTL: Bool { self == .arabic }

    /// Speech preview follows the selected subtitles, even when the menus
    /// use a different language.
    public var sampleLine: String {
        switch self {
        case .russian: return "Я буду читать игровые субтитры вслух."
        case .english: return "I'll read the game subtitles aloud."
        case .french: return "Je lirai les sous-titres du jeu à voix haute."
        case .german: return "Ich lese die Untertitel im Spiel vor."
        case .italian: return "Leggerò i sottotitoli del gioco ad alta voce."
        case .spanishSpain, .spanishMexico: return "Leeré en voz alta los subtítulos del juego."
        case .portugueseBrazil: return "Vou ler as legendas do jogo em voz alta."
        case .polish: return "Będę czytać napisy w grze na głos."
        case .japanese: return "ゲームの字幕を読み上げます。"
        case .korean: return "게임 자막을 소리 내어 읽어 드릴게요."
        case .chineseSimplified: return "我会为你朗读游戏字幕。"
        case .chineseTraditional: return "我會為你朗讀遊戲字幕。"
        case .arabic: return "سأقرأ ترجمة اللعبة بصوت عالٍ."
        }
    }

    /// Preferred Vision language tag (may be unavailable on device — use candidates).
    public var visionLanguage: String { visionLanguageCandidates[0] }

    /// Ordered Vision tags to try against `supportedRecognitionLanguages`.
    public var visionLanguageCandidates: [String] {
        switch self {
        case .russian: return ["ru-RU", "ru"]
        case .english: return ["en-US", "en-GB", "en"]
        case .french: return ["fr-FR", "fr"]
        case .german: return ["de-DE", "de"]
        case .italian: return ["it-IT", "it"]
        case .spanishSpain: return ["es-ES", "es"]
        case .spanishMexico: return ["es-MX", "es-ES", "es"]
        case .portugueseBrazil: return ["pt-BR", "pt-PT", "pt"]
        case .polish: return ["pl-PL", "pl"]
        case .japanese: return ["ja-JP", "ja"]
        case .korean: return ["ko-KR", "ko"]
        case .chineseSimplified: return ["zh-Hans", "zh-CN", "zh"]
        case .chineseTraditional: return ["zh-Hant", "zh-TW", "zh-HK"]
        case .arabic: return ["ar-SA", "ar"]
        }
    }

    /// First candidate present in `supported`, else `nil` (do not offer in picker).
    public func resolvedVisionLanguage(supported: [String]) -> String? {
        let set = Set(supported)
        for code in visionLanguageCandidates {
            if set.contains(code) { return code }
        }
        // Prefix match: supported "en-US" vs candidate "en"
        for code in visionLanguageCandidates {
            if let hit = supported.first(where: {
                $0 == code
                    || $0.hasPrefix(code + "-")
                    || code.hasPrefix($0 + "-")
                    || $0.split(separator: "-").first.map(String.init) == code
            }) {
                return hit
            }
        }
        return nil
    }

    public var avSpeechLanguage: String {
        switch self {
        case .russian: return "ru-RU"
        case .english: return "en-US"
        case .french: return "fr-FR"
        case .german: return "de-DE"
        case .italian: return "it-IT"
        case .spanishSpain: return "es-ES"
        case .spanishMexico: return "es-MX"
        case .portugueseBrazil: return "pt-BR"
        case .polish: return "pl-PL"
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        case .chineseSimplified: return "zh-CN"
        case .chineseTraditional: return "zh-TW"
        case .arabic: return "ar-SA"
        }
    }

    public var googleLanguageCode: String {
        switch self {
        case .russian: return "ru-RU"
        case .english: return "en-US"
        case .french: return "fr-FR"
        case .german: return "de-DE"
        case .italian: return "it-IT"
        case .spanishSpain: return "es-ES"
        case .spanishMexico: return "es-US"
        case .portugueseBrazil: return "pt-BR"
        case .polish: return "pl-PL"
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        case .chineseSimplified: return "cmn-CN"
        case .chineseTraditional: return "cmn-TW"
        case .arabic: return "ar-XA"
        }
    }

}

// MARK: - Language-specific voice tables
// Google names verified from cloud docs. Apple voices are discovered
// at runtime via AVSpeechSynthesisVoice.

public struct LanguageVoiceTable {
    public struct Entry {
        public let voiceID: String
        public let displayName: String
        public let isFemale: Bool
        public let providerID: String
    }

    public static let googleVoices: [SubtitleLanguage: [Entry]] = [
        .russian: [
            Entry(voiceID: "ru-RU-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ru-RU-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .english: [
            Entry(voiceID: "en-US-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "en-US-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .french: [
            Entry(voiceID: "fr-FR-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "fr-FR-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "fr-FR-Neural2-F", displayName: "Neural2-F (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "fr-FR-Neural2-G", displayName: "Neural2-G (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .german: [
            Entry(voiceID: "de-DE-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "de-DE-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "de-DE-Neural2-A", displayName: "Neural2-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "de-DE-Neural2-B", displayName: "Neural2-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .italian: [
            Entry(voiceID: "it-IT-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "it-IT-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "it-IT-Neural2-A", displayName: "Neural2-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "it-IT-Neural2-C", displayName: "Neural2-C (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .spanishSpain: [
            Entry(voiceID: "es-ES-Chirp3-HD-Zephyr", displayName: "Chirp3-HD Zephyr (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "es-ES-Chirp3-HD-Zubenelgenubi", displayName: "Chirp3-HD Zubenelgenubi (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "es-ES-Neural2-A", displayName: "Neural2-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "es-ES-Neural2-F", displayName: "Neural2-F (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .spanishMexico: [
            Entry(voiceID: "es-US-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "es-US-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "es-US-Neural2-A", displayName: "Neural2-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "es-US-Neural2-B", displayName: "Neural2-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .portugueseBrazil: [
            Entry(voiceID: "pt-BR-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "pt-BR-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "pt-BR-Neural2-A", displayName: "Neural2-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "pt-BR-Neural2-B", displayName: "Neural2-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .polish: [
            Entry(voiceID: "pl-PL-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "pl-PL-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "pl-PL-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "pl-PL-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .japanese: [
            Entry(voiceID: "ja-JP-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ja-JP-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "ja-JP-Neural2-B", displayName: "Neural2-B (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ja-JP-Neural2-C", displayName: "Neural2-C (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .korean: [
            Entry(voiceID: "ko-KR-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ko-KR-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "ko-KR-Neural2-A", displayName: "Neural2-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ko-KR-Neural2-C", displayName: "Neural2-C (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .chineseSimplified: [
            Entry(voiceID: "cmn-CN-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "cmn-CN-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "cmn-CN-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "cmn-CN-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .chineseTraditional: [
            Entry(voiceID: "cmn-TW-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "cmn-TW-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "cmn-TW-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "cmn-TW-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
        .arabic: [
            Entry(voiceID: "ar-XA-Chirp3-HD-Aoede", displayName: "Chirp3-HD Aoede (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ar-XA-Chirp3-HD-Charon", displayName: "Chirp3-HD Charon (M)", isFemale: false, providerID: "google_cloud"),
            Entry(voiceID: "ar-XA-Wavenet-A", displayName: "Wavenet-A (F)", isFemale: true, providerID: "google_cloud"),
            Entry(voiceID: "ar-XA-Wavenet-B", displayName: "Wavenet-B (M)", isFemale: false, providerID: "google_cloud"),
        ],
    ]
}
