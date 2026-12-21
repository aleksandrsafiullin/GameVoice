import Foundation

#if canImport(AVFoundation)
import AVFoundation
#endif

/// Apple catalog backed by `AVSpeechSynthesisVoice` (or injectables for tests).
public final class AppleVoiceCatalog: VoiceCatalog, @unchecked Sendable {
    public let providerID = "apple"
    public var isConfigured: Bool { true }

    private let voiceProvider: () -> [CatalogVoice]

    public init(voiceProvider: (() -> [CatalogVoice])? = nil) {
        if let voiceProvider {
            self.voiceProvider = voiceProvider
        } else {
            self.voiceProvider = {
#if canImport(AVFoundation)
                AVSpeechSynthesisVoice.speechVoices().map { v in
                    CatalogVoice(
                        providerID: "apple",
                        identifier: v.identifier,
                        name: v.name,
                        languageCode: v.language,
                        qualityRank: VoiceTier.appleQualityRank(AppleTTSProvider.qualityRank(v.quality)),
                        gender: {
                            switch v.gender {
                            case .female: return .female
                            case .male: return .male
                            default: return .unspecified
                            }
                        }()
                    )
                }
#else
                []
#endif
            }
        }
    }

    public func voices(languageCode: String) async throws -> [CatalogVoice] {
        let prefix = languageCode.split(separator: "-").first.map(String.init) ?? languageCode
        let all = voiceProvider()
        let filtered = all.filter {
            VoiceCatalogSort.matchesLanguage($0.languageCode, languageCode)
            || $0.languageCode.lowercased().hasPrefix(prefix.lowercased())
        }
        return VoiceCatalogSort.sortedByQualityThenName(filtered)
    }
}
