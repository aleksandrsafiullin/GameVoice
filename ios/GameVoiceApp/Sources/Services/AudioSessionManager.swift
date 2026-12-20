import Foundation
import AVFoundation
import GameVoiceCore

// MARK: - Audio session + playback manager

final class AudioSessionManager {
    static let shared = AudioSessionManager()

    private var player: AVAudioPlayer?
    private let lock = NSLock()
    @MainActor private var streamingPlayer: StreamingSpeechPlayer?

    func configure() async {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .spokenAudio,
                options: [.duckOthers, .allowBluetooth, .allowBluetoothA2DP]
            )
            try session.setActive(true)
        } catch {
            print("[AudioSession] Failed to configure: \(error)")
        }
    }

    func play(data: Data, rate: Double = 1.0) async throws {
        let player = try AVAudioPlayer(data: data)
        if rate != 1.0 {
            player.enableRate = true
            player.rate = Float(rate)
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                defer { lock.unlock() }
                guard !Task.isCancelled else {
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.player?.stop()
                self.player = player
                player.prepareToPlay()
                DispatchQueue.global(qos: .userInitiated).async { [self] in
                    lock.lock()
                    guard self.player === player else {
                        lock.unlock()
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    player.play()
                    lock.unlock()
                    while player.isPlaying { Thread.sleep(forTimeInterval: 0.02) }
                    stop(ifPlaying: player)
                    cont.resume()
                }
            }
            try Task.checkCancellation()
        } onCancel: { [self] in
            stop(ifPlaying: player)
        }
    }

    func stop(ifPlaying expected: AVAudioPlayer? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let expected, player !== expected { return }
        player?.stop()
        player = nil
    }

    @MainActor
    func prepareStreaming() {
        try? makeStreamingPlayer().prepare()
    }

    @MainActor
    func playStreaming(text: String, provider: OpenAIRealtimeTTSProvider, rate: Double) async throws -> Data {
        try await makeStreamingPlayer().play(text: text, provider: provider, rate: rate)
    }

    @MainActor
    func stopStreaming() {
        streamingPlayer?.stop()
        streamingPlayer = nil
    }

    @MainActor
    private func makeStreamingPlayer() -> StreamingSpeechPlayer {
        if let streamingPlayer { return streamingPlayer }
        let player = StreamingSpeechPlayer()
        streamingPlayer = player
        return player
    }
}
