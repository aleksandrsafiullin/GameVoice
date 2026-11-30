import Foundation

// MARK: - Azure Cognitive Services voices/list catalog
// GET https://{region}.tts.speech.microsoft.com/cognitiveservices/voices/list

public final class AzureVoiceCatalog: VoiceCatalog, @unchecked Sendable {
    public let providerID = "azure_neural"
    public var subscriptionKey: String?
    public var region: String
    private let http: any HTTPClient
    private var cache: [String: (Date, [CatalogVoice])] = [:]
    private let cacheTTL: TimeInterval = 3600
    private let lock = NSLock()

    public init(http: any HTTPClient, subscriptionKey: String? = nil, region: String = "eastus") {
        self.http = http
        self.subscriptionKey = subscriptionKey
        self.region = region
    }

    public var isConfigured: Bool {
        guard let k = subscriptionKey else { return false }
        return !k.isEmpty && !region.isEmpty
    }

    public func voices(languageCode: String) async throws -> [CatalogVoice] {
        let cacheKey = "\(region)|\(languageCode)"
        lock.lock()
        if let hit = cache[cacheKey], Date().timeIntervalSince(hit.0) < cacheTTL {
            let v = hit.1
            lock.unlock()
            return v
        }
        lock.unlock()

        guard isConfigured, let key = subscriptionKey else {
            return Self.fallbackVoices(languageCode: languageCode)
        }

        guard let url = URL(string: "https://\(region).tts.speech.microsoft.com/cognitiveservices/voices/list") else {
            throw TTSError.networkError(URLError(.badURL))
        }
        let req = HTTPRequest(
            url: url,
            method: "GET",
            headers: ["Ocp-Apim-Subscription-Key": key],
            body: nil
        )
        let response: HTTPResponse
        do {
            response = try await http.send(req)
        } catch {
            return Self.fallbackVoices(languageCode: languageCode)
        }
        let parsed = try Self.parseVoicesListJSON(response.data)
        let filtered = parsed.filter {
            VoiceCatalogSort.matchesLanguage($0.languageCode, languageCode)
        }
        let result = filtered.isEmpty ? Self.fallbackVoices(languageCode: languageCode) : filtered
        lock.lock()
        cache[cacheKey] = (Date(), result)
        lock.unlock()
        return result
    }

    /// Parse Azure voices/list JSON array. Public for unit tests.
    public static func parseVoicesListJSON(_ data: Data) throws -> [CatalogVoice] {
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw TTSError.synthesisError("Unexpected Azure voices/list format")
        }
        var out: [CatalogVoice] = []
        for item in arr {
            guard let short = item["ShortName"] as? String else { continue }
            let locale = (item["Locale"] as? String) ?? ""
            let display = (item["LocalName"] as? String)
                ?? (item["DisplayName"] as? String)
                ?? short
            let gender = VoiceTier.gender(fromAzure: item["Gender"] as? String)
            let voiceType = item["VoiceType"] as? String
            out.append(CatalogVoice(
                providerID: "azure_neural",
                identifier: short,
                name: display,
                languageCode: locale,
                qualityRank: VoiceTier.azureQualityRank(voiceType: voiceType, shortName: short),
                gender: gender
            ))
        }
        return VoiceCatalogSort.sortedByQualityThenName(out)
    }

    public static func fallbackVoices(languageCode: String) -> [CatalogVoice] {
        let lang = SubtitleLanguage.allCases.first {
            $0.azureLanguageCode.lowercased() == languageCode.lowercased()
            || $0.rawValue == languageCode.split(separator: "-").first.map(String.init)
        }
        guard let lang, let entries = LanguageVoiceTable.azureVoices[lang] else { return [] }
        return entries.map { e in
            CatalogVoice(
                providerID: "azure_neural",
                identifier: e.voiceID,
                name: e.displayName,
                languageCode: lang.azureLanguageCode,
                qualityRank: VoiceTier.azureQualityRank(voiceType: "Neural", shortName: e.voiceID),
                gender: e.isFemale ? .female : .male
            )
        }
    }
}
