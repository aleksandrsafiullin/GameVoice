import Foundation

// MARK: - Google Cloud voices:list catalog
// GET https://texttospeech.googleapis.com/v1/voices?languageCode=…&key=…

public final class GoogleVoiceCatalog: VoiceCatalog, @unchecked Sendable {
    public let providerID = "google_cloud"
    public var apiKey: String?
    private let http: any HTTPClient
    private var cache: [String: (Date, [CatalogVoice])] = [:]
    private let cacheTTL: TimeInterval = 3600
    private let lock = NSLock()

    public init(http: any HTTPClient, apiKey: String? = nil) {
        self.http = http
        self.apiKey = apiKey
    }

    public var isConfigured: Bool {
        guard let k = apiKey else { return false }
        return !k.isEmpty
    }

    public func voices(languageCode: String) async throws -> [CatalogVoice] {
        lock.lock()
        if let hit = cache[languageCode], Date().timeIntervalSince(hit.0) < cacheTTL {
            let v = hit.1
            lock.unlock()
            return v
        }
        lock.unlock()

        guard isConfigured, let key = apiKey else {
            // Offline fallback from LanguageVoiceTable
            return Self.fallbackVoices(languageCode: languageCode)
        }

        var components = URLComponents(string: "https://texttospeech.googleapis.com/v1/voices")!
        components.queryItems = [
            URLQueryItem(name: "languageCode", value: languageCode),
            URLQueryItem(name: "key", value: key),
        ]
        guard let url = components.url else {
            throw TTSError.networkError(URLError(.badURL))
        }
        let req = HTTPRequest(url: url, method: "GET", headers: [:], body: nil)
        let response: HTTPResponse
        do {
            response = try await http.send(req)
        } catch {
            // Network/key failure → fallback table (still usable offline)
            return Self.fallbackVoices(languageCode: languageCode)
        }
        let parsed = try Self.parseVoicesListJSON(response.data, languageCode: languageCode)
        let filtered = parsed.filter {
            VoiceCatalogSort.matchesLanguage($0.languageCode, languageCode)
        }
        let result = filtered.isEmpty ? Self.fallbackVoices(languageCode: languageCode) : filtered
        lock.lock()
        cache[languageCode] = (Date(), result)
        lock.unlock()
        return result
    }

    /// Parse Google voices:list JSON. Public for unit tests.
    public static func parseVoicesListJSON(_ data: Data, languageCode: String) throws -> [CatalogVoice] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["voices"] as? [[String: Any]] else {
            throw TTSError.synthesisError("Unexpected Google voices:list format")
        }
        var out: [CatalogVoice] = []
        for item in arr {
            guard let name = item["name"] as? String else { continue }
            let codes = item["languageCodes"] as? [String] ?? [languageCode]
            let lang = codes.first ?? languageCode
            let gender = VoiceTier.gender(fromSSML: item["ssmlGender"] as? String)
            // "en-US-Chirp3-HD-Aoede" → "Chirp3-HD-Aoede"; "ru-RU-Wavenet-B" → "Wavenet-B"
            let parts = name.split(separator: "-")
            let display: String
            if parts.count >= 3 {
                display = parts.dropFirst(2).joined(separator: "-")
            } else {
                display = name
            }
            out.append(CatalogVoice(
                providerID: "google_cloud",
                identifier: name,
                name: display,
                languageCode: lang,
                qualityRank: VoiceTier.googleQualityRank(voiceName: name),
                gender: gender
            ))
        }
        return VoiceCatalogSort.sortedByQualityThenName(out)
    }

    public static func fallbackVoices(languageCode: String) -> [CatalogVoice] {
        let lang = SubtitleLanguage.allCases.first {
            $0.googleLanguageCode.lowercased() == languageCode.lowercased()
            || $0.rawValue == languageCode.split(separator: "-").first.map(String.init)
        }
        guard let lang, let entries = LanguageVoiceTable.googleVoices[lang] else { return [] }
        return entries.map { e in
            CatalogVoice(
                providerID: "google_cloud",
                identifier: e.voiceID,
                name: e.displayName,
                languageCode: lang.googleLanguageCode,
                qualityRank: VoiceTier.googleQualityRank(voiceName: e.voiceID),
                gender: e.isFemale ? .female : .male
            )
        }
    }
}
