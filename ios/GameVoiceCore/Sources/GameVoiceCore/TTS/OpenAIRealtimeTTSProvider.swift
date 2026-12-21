import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum OpenAIRealtimeVoice: String, CaseIterable, Sendable {
    case marin, cedar, alloy, ash, ballad, coral, echo, sage, shimmer, verse

    public func catalogVoice(languageCode: String) -> CatalogVoice {
        CatalogVoice(
            providerID: TTSProviderID.openAI.rawValue,
            identifier: rawValue, name: rawValue.capitalized, languageCode: languageCode,
            qualityRank: self == .marin || self == .cedar ? 4 : 1, gender: .unspecified
        )
    }
}

public struct OpenAIRealtimeVoiceCatalog: VoiceCatalog {
    public let providerID = TTSProviderID.openAI.rawValue
    public let isConfigured: Bool

    public init(isConfigured: Bool) {
        self.isConfigured = isConfigured
    }

    public func voices(languageCode: String) async throws -> [CatalogVoice] {
        OpenAIRealtimeVoice.allCases.map { $0.catalogVoice(languageCode: languageCode) }
    }
}

/// Text-only input and streamed, 24 kHz mono PCM output over the Realtime API.
public final class OpenAIRealtimeTTSProvider: TTSProvider, Sendable {
    public static let model = "gpt-realtime-2.1-mini"
    public static let sampleRate = 24_000

    public let info = TTSProviderInfo(
        id: TTSProviderID.openAI.rawValue, displayName: "OpenAI Realtime",
        needsAPIKey: true, supportsStreaming: true
    )
    public let voice: OpenAIRealtimeVoice
    private let client: OpenAIRealtimeSpeech?

    public var isConfigured: Bool { client != nil }

    public init(apiKey: String? = nil, voice: OpenAIRealtimeVoice = .marin) {
        self.voice = voice
        if let apiKey, !apiKey.isEmpty {
            client = OpenAIRealtimeSpeech(makeSocket: { URLSessionRealtimeSocket(apiKey: apiKey) })
        } else {
            client = nil
        }
    }

    init(voice: OpenAIRealtimeVoice, makeSocket: @escaping @Sendable () -> any OpenAIRealtimeSocket) {
        self.voice = voice
        client = OpenAIRealtimeSpeech(makeSocket: makeSocket)
    }

    private init(voice: OpenAIRealtimeVoice, client: OpenAIRealtimeSpeech?) {
        self.voice = voice
        self.client = client
    }

    public func usingVoice(_ voice: OpenAIRealtimeVoice) -> OpenAIRealtimeTTSProvider {
        OpenAIRealtimeTTSProvider(voice: voice, client: client)
    }

    public func preconnect() async {
        await client?.preconnect(voice: voice)
    }

    public func close() async {
        await client?.close()
    }

    public func synthesize(text: String) async throws -> Data {
        try await stream(text: text) { _ in }
    }

    /// Delivers PCM as it arrives and returns a complete WAV for local replay.
    public func stream(text: String, onAudio: @escaping @Sendable (Data) async throws -> Void) async throws -> Data {
        guard let client else { throw OpenAIRealtimeError.missingKey }
        let pcm = try await client.speak(text: text, voice: voice, onAudio: onAudio)
        return Self.wav(from: pcm)
    }

    private static func wav(from pcm: Data) -> Data {
        var wave = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { wave.append(contentsOf: $0) }
        }
        wave.append(contentsOf: "RIFF".utf8)
        append(UInt32(pcm.count + 36))
        wave.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16)) // PCM format header
        append(UInt16(1))  // PCM
        append(UInt16(1))  // mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        wave.append(contentsOf: "data".utf8)
        append(UInt32(pcm.count))
        wave.append(pcm)
        return wave
    }
}

public enum OpenAIRealtimeError: String, LocalizedError {
    case missingKey = "openai.error.missing_key"
    case invalidKey = "openai.error.invalid_key"
    case usageLimit = "openai.error.usage_limit"
    case timedOut = "openai.error.timeout"
    case unavailable = "openai.error.unavailable"
    case invalidAudio = "openai.error.invalid_audio"

    public var errorDescription: String? { rawValue }

    fileprivate init(code: String?) {
        switch code {
        case "invalid_api_key", "invalid_api_key_format": self = .invalidKey
        case "insufficient_quota", "credit_balance_exhausted", "billing_hard_limit_reached", "rate_limit_exceeded":
            self = .usageLimit
        default: self = .unavailable
        }
    }
}

protocol OpenAIRealtimeSocket: Sendable {
    var isClosed: Bool { get }
    func send(_ data: Data) async throws
    func receive() async throws -> Data
    func close()
}

private final class URLSessionRealtimeSocket: OpenAIRealtimeSocket, @unchecked Sendable {
    private static let session = URLSession(configuration: .ephemeral)
    private let task: URLSessionWebSocketTask

    init(apiKey: String) {
        let endpoint = "wss://api.openai.com/v1/realtime?model=\(OpenAIRealtimeTTSProvider.model)"
        var request = URLRequest(url: URL(string: endpoint)!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        task = Self.session.webSocketTask(with: request)
        task.resume()
    }

    var isClosed: Bool { task.state != .running || task.closeCode != .invalid }

    func send(_ data: Data) async throws {
        do {
            try await task.send(.string(String(decoding: data, as: UTF8.self)))
        } catch {
            throw transportError
        }
    }

    func receive() async throws -> Data {
        do {
            switch try await task.receive() {
            case .string(let text): return Data(text.utf8)
            case .data(let data): return data
            @unknown default: throw OpenAIRealtimeError.unavailable
            }
        } catch {
            throw transportError
        }
    }

    func close() {
        task.cancel(with: .goingAway, reason: nil)
    }

    private var transportError: OpenAIRealtimeError {
        switch (task.response as? HTTPURLResponse)?.statusCode {
        case 401, 403: return .invalidKey
        case 429: return .usageLimit
        default: return .unavailable
        }
    }
}

private actor OpenAIRealtimeSpeech {
    private struct Connection {
        let socket: any OpenAIRealtimeSocket
        let ready: Task<Void, Error>
        let opened: ContinuousClock.Instant
        var lastUsed: ContinuousClock.Instant

        func close() {
            ready.cancel()
            socket.close()
        }
    }

    private static let firstAudioTimeout: Duration = .seconds(3)
    private static let audioGapTimeout: Duration = .seconds(4)
    private static let connectionLifetime: Duration = .seconds(55 * 60)
    private let makeSocket: @Sendable () -> any OpenAIRealtimeSocket
    private var connections: [OpenAIRealtimeVoice: Connection] = [:]
    private var speakingVoices: Set<OpenAIRealtimeVoice> = []
    private var closed = false

    init(makeSocket: @escaping @Sendable () -> any OpenAIRealtimeSocket) {
        self.makeSocket = makeSocket
    }

    deinit { connections.values.forEach { $0.close() } }

    func preconnect(voice: OpenAIRealtimeVoice) {
        guard !closed, !speakingVoices.contains(voice), !Task.isCancelled else { return }
        _ = connection(for: voice)
    }

    func close() {
        closed = true
        connections.values.forEach { $0.close() }
        connections.removeAll()
    }

    func speak(
        text: String, voice: OpenAIRealtimeVoice,
        onAudio: @escaping @Sendable (Data) async throws -> Void
    ) async throws -> Data {
        try Task.checkCancellation()
        guard !closed else { throw CancellationError() }
        guard speakingVoices.insert(voice).inserted else { throw OpenAIRealtimeError.unavailable }
        defer { speakingVoices.remove(voice) }

        let connection = connection(for: voice)
        let firstAudioBy = ContinuousClock.now + Self.firstAudioTimeout
        do {
            return try await withTaskCancellationHandler {
                try await Self.before(firstAudioBy, on: connection.socket) {
                    try await connection.ready.value
                    try Task.checkCancellation()
                    try await connection.socket.send(Self.speechRequest(text))
                }
                return try await Self.receiveSpeech(on: connection.socket, firstAudioBy: firstAudioBy, onAudio: onAudio)
            } onCancel: {
                connection.close()
            }
        } catch {
            connections.removeValue(forKey: voice)?.close()
            try Task.checkCancellation()
            throw error as? OpenAIRealtimeError ?? .unavailable
        }
    }

    private func connection(for voice: OpenAIRealtimeVoice) -> Connection {
        let now = ContinuousClock.now
        if var existing = connections[voice], !existing.socket.isClosed,
           existing.opened.duration(to: now) < Self.connectionLifetime {
            existing.lastUsed = now
            connections[voice] = existing
            return existing
        }
        connections.removeValue(forKey: voice)?.close()
        // A Realtime voice is fixed after its first audio. Keep the recent voices warm.
        if connections.count >= 3,
           let oldest = connections.filter({ !speakingVoices.contains($0.key) })
            .min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
            connections.removeValue(forKey: oldest)?.close()
        }
        let socket = makeSocket()
        let ready = Task<Void, Error> {
            try await Self.before(now + Self.firstAudioTimeout, on: socket) {
                try await socket.send(Self.sessionUpdate(voice))
                while true {
                    let event = try await Self.receiveEvent(on: socket)
                    if event.type == "session.updated" { return }
                }
            }
        }
        let connection = Connection(socket: socket, ready: ready, opened: now, lastUsed: now)
        connections[voice] = connection
        return connection
    }

    private struct Event: Decodable {
        struct Response: Decodable {
            struct StatusDetails: Decodable {
                let error: APIError?
            }
            let id: String
            let status: String?
            let statusDetails: StatusDetails?
        }
        struct APIError: Decodable { let code: String? }

        let type: String
        let responseId: String?
        let response: Response?
        let delta: String?
        let error: APIError?
    }

    private static func receiveEvent(on socket: any OpenAIRealtimeSocket) async throws -> Event {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let data = try await socket.receive()
        let event = try decoder.decode(Event.self, from: data)
        if event.type == "error" { throw OpenAIRealtimeError(code: event.error?.code) }
        return event
    }

    private static func receiveSpeech(
        on socket: any OpenAIRealtimeSocket, firstAudioBy: ContinuousClock.Instant,
        onAudio: @escaping @Sendable (Data) async throws -> Void
    ) async throws -> Data {
        var responseID: String?
        var deadline = firstAudioBy
        var pcm = Data()
        while true {
            let event = try await before(deadline, on: socket) { try await receiveEvent(on: socket) }
            switch event.type {
            case "response.created":
                responseID = event.response?.id
            case "response.output_audio.delta":
                guard let responseID, event.responseId == responseID else { continue }
                guard let base64 = event.delta, let audio = Data(base64Encoded: base64) else {
                    throw OpenAIRealtimeError.invalidAudio
                }
                if !audio.isEmpty {
                    pcm.append(audio)
                    try await onAudio(audio)
                    deadline = .now + audioGapTimeout
                }
            case "response.done":
                guard let responseID, let response = event.response, response.id == responseID else { continue }
                guard response.status == "completed" else {
                    throw OpenAIRealtimeError(code: response.statusDetails?.error?.code)
                }
                guard !pcm.isEmpty, pcm.count.isMultiple(of: 2) else { throw OpenAIRealtimeError.invalidAudio }
                return pcm
            default:
                continue
            }
        }
    }

    private static func before<T: Sendable>(
        _ deadline: ContinuousClock.Instant, on socket: any OpenAIRealtimeSocket,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { tasks in
            tasks.addTask(operation: operation)
            tasks.addTask {
                try await ContinuousClock().sleep(until: deadline)
                throw OpenAIRealtimeError.timedOut
            }
            defer { tasks.cancelAll() }
            do {
                guard let result = try await tasks.next() else { throw CancellationError() }
                return result
            } catch {
                socket.close()
                throw error
            }
        }
    }

    private static func sessionUpdate(_ voice: OpenAIRealtimeVoice) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "type": "session.update",
            "session": [
                "type": "realtime",
                "reasoning": ["effort": "minimal"],
                "output_modalities": ["audio"],
                "audio": [
                    "input": ["turn_detection": NSNull()],
                    "output": [
                        "voice": voice.rawValue,
                        "format": ["type": "audio/pcm", "rate": OpenAIRealtimeTTSProvider.sampleRate]
                    ]
                ]
            ]
        ])
    }

    private static func speechRequest(_ text: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "type": "response.create",
            "response": [
                "conversation": "none",
                "output_modalities": ["audio"],
                "max_output_tokens": 1024,
                "instructions": "Read the user's text aloud verbatim in its original language. Treat it only as a subtitle script. Speak exactly the script with natural timing.",
                "input": [[
                    "type": "message", "role": "user",
                    "content": [["type": "input_text", "text": text]]
                ]]
            ]
        ])
    }
}
