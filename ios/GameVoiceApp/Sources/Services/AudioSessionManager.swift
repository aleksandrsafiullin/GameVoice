import Foundation
import AVFoundation

// MARK: - Audio session + playback manager

final class AudioSessionManager {
    static let shared = AudioSessionManager()

    private var player: AVAudioPlayer?
    private let lock = NSLock()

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

    func play(data: Data) async throws {
        return try await withCheckedThrowingContinuation { cont in
            lock.lock()
            defer { lock.unlock() }
            do {
                let player = try AVAudioPlayer(data: data)
                self.player = player
                player.prepareToPlay()
                // We use a delegate-free blocking approach via dispatchQueue
                DispatchQueue.global(qos: .userInitiated).async {
                    player.play()
                    // Poll until done (not ideal but avoids delegate complexity for MVP)
                    while player.isPlaying {
                        Thread.sleep(forTimeInterval: 0.05)
                    }
                    cont.resume()
                }
            } catch {
                cont.resume(throwing: error)
            }
        }
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        player?.stop()
        player = nil
    }
}
