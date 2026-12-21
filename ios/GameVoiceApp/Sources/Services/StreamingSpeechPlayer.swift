import AVFoundation
import Foundation
import GameVoiceCore

struct StreamingSpeechError: Error {
    let cause: Error
    let startedPlaying: Bool
}

func speechErrorDescription(_ error: Error) -> String {
    guard let realtimeError = error as? OpenAIRealtimeError else { return error.localizedDescription }
    return L10n.t(realtimeError.rawValue)
}

@MainActor
final class StreamingSpeechPlayer {
    private final class Playback {
        let id = UUID()
        var pendingBuffers = 0
        var queuedFrames = 0
        var firstByte: UInt8?
        var started = false
        var interrupted = false
        var drain: CheckedContinuation<Void, Error>?
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let format = AVAudioFormat(
        standardFormatWithSampleRate: Double(OpenAIRealtimeTTSProvider.sampleRate), channels: 1
    )!
    private var current: Playback?
    private var configurationObserver: NSObjectProtocol?

    init() {
        engine.attach(node)
        engine.attach(timePitch)
        timePitch.bypass = true
        engine.connect(node, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.engine.isRunning else { return }
                self.interruptCurrentPlayback()
            }
        }
    }

    deinit {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
    }

    func prepare() throws {
        guard !engine.isRunning else { return }
        engine.prepare()
        try engine.start()
    }

    func play(text: String, provider: OpenAIRealtimeTTSProvider, rate: Double) async throws -> Data {
        try Task.checkCancellation()
        interruptCurrentPlayback()
        timePitch.rate = Float(rate)
        timePitch.bypass = rate == 1.0
        let playback = Playback()
        let id = playback.id
        current = playback

        return try await withTaskCancellationHandler {
            do {
                try prepare()
                let wav = try await provider.stream(text: text) { [weak self] pcm in
                    guard let self else { throw CancellationError() }
                    try await self.append(pcm, to: id)
                }
                try Task.checkCancellation()
                guard !playback.interrupted else { throw CancellationError() }
                startIfReady(playback, isLastChunk: true)
                if playback.pendingBuffers > 0 {
                    try await withCheckedThrowingContinuation { playback.drain = $0 }
                }
                try Task.checkCancellation()
                finish(playback)
                return wav
            } catch {
                finish(playback)
                try Task.checkCancellation()
                throw StreamingSpeechError(cause: error, startedPlaying: playback.started)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.current?.id == id { self?.interruptCurrentPlayback() }
            }
        }
    }

    func stop() {
        interruptCurrentPlayback()
        engine.stop()
    }

    private func append(_ pcm: Data, to id: UUID) throws {
        try Task.checkCancellation()
        guard let current, current.id == id else { throw CancellationError() }
        guard engine.isRunning else { throw OpenAIRealtimeError.unavailable }

        var bytes = pcm
        if let firstByte = current.firstByte { bytes.insert(firstByte, at: bytes.startIndex) }
        current.firstByte = bytes.count.isMultiple(of: 2) ? nil : bytes.removeLast()
        let frames = AVAudioFrameCount(bytes.count / 2)
        guard frames > 0 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let samples = buffer.floatChannelData?[0] else {
            throw OpenAIRealtimeError.invalidAudio
        }
        buffer.frameLength = frames
        bytes.withUnsafeBytes { raw in
            for index in 0..<Int(frames) {
                let sample = raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                samples[index] = Float(Int16(littleEndian: sample)) / 32_768
            }
        }

        current.pendingBuffers += 1
        current.queuedFrames += Int(frames)
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.playedBuffer(for: id) }
        }
        startIfReady(current)
    }

    private func startIfReady(_ playback: Playback, isLastChunk: Bool = false) {
        // Prime 40 ms of playback at the current rate to tolerate a late packet.
        let initialFrames = Int(Double(OpenAIRealtimeTTSProvider.sampleRate) * Double(timePitch.rate) / 25)
        guard !playback.started, playback.pendingBuffers > 0,
              isLastChunk || playback.queuedFrames >= initialFrames else { return }
        playback.started = true
        node.play()
    }

    private func playedBuffer(for id: UUID) {
        guard let current, current.id == id else { return }
        current.pendingBuffers -= 1
        if current.pendingBuffers == 0 {
            let drain = current.drain
            current.drain = nil
            drain?.resume()
        }
    }

    private func interruptCurrentPlayback() {
        guard let current else { return }
        current.interrupted = true
        finish(current)
    }

    private func finish(_ playback: Playback) {
        guard current === playback else { return }
        current = nil
        node.stop()
        let drain = playback.drain
        playback.drain = nil
        drain?.resume(throwing: CancellationError())
    }
}
