import Foundation

// MARK: - TTS provider protocol

/// Metadata describing a TTS provider.
public struct TTSProviderInfo: Sendable {
    public let id: String
    public let displayName: String
    public let needsAPIKey: Bool
    public let supportsStreaming: Bool

    public init(id: String, displayName: String, needsAPIKey: Bool, supportsStreaming: Bool = false) {
        self.id = id
        self.displayName = displayName
        self.needsAPIKey = needsAPIKey
        self.supportsStreaming = supportsStreaming
    }
}

/// Synthesize text to audio data.
/// New providers: one new file + one line in TTSRegistry.allProviders.
/// @unchecked Sendable: concrete types are configured before concurrent use.
public protocol TTSProvider: AnyObject {
    var info: TTSProviderInfo { get }
    /// Synthesize `text` and return audio data (PCM/AAC/WAV depending on provider).
    func synthesize(text: String) async throws -> Data
}

/// Keeps subtitle punctuation for display while preventing spoken trailing dots.
public func speechSynthesisText(_ text: String) -> String {
    let terminalDots = #"(?:[.．。｡…⋯]\s*)+(?=[»”"'’›」』)\]）】]*\s*\z)"#
    return text.replacingOccurrences(of: terminalDots, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - TTS errors

public enum TTSError: Error, LocalizedError {
    case notConfigured(String)
    case synthesisError(String)
    case unsupportedLanguage
    case networkError(Error)
    case httpError(Int, String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let msg): return "Provider not configured: \(msg)"
        case .synthesisError(let msg): return "Synthesis error: \(msg)"
        case .unsupportedLanguage: return "Language ru-RU is not supported"
        case .networkError(let e): return "Network error: \(e.localizedDescription)"
        case .httpError(let code, let body): return "HTTP \(code): \(body)"
        }
    }
}

// MARK: - Custom HTTP provider stub (extension point)
// To add a custom HTTP provider, create a new file that:
// 1. Implements TTSProvider
// 2. POSTs JSON to your endpoint, decodes audio bytes from the response
// 3. Adds an entry to TTSRegistry.allProviders
//
// Example shell:
//
// public final class CustomHTTPTTSProvider: TTSProvider {
//     public let info = TTSProviderInfo(id: "custom_http",
//                                       displayName: "Custom HTTP TTS",
//                                       needsAPIKey: true)
//     private let http: HTTPClient
//     public var endpointURL: URL?
//     public var apiKey: String?
//
//     public init(http: HTTPClient) { self.http = http }
//
//     public func synthesize(text: String) async throws -> Data {
//         guard let url = endpointURL, let key = apiKey else {
//             throw TTSError.notConfigured("endpoint and api_key required")
//         }
//         // Build your request here
//         let req = HTTPRequest(url: url, method: "POST",
//                               headers: ["Authorization": "Bearer \(key)",
//                                         "Content-Type": "application/json"],
//                               body: try JSONEncoder().encode(["text": text]))
//         let response = try await http.send(req)
//         return response.data
//     }
// }
