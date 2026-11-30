import Foundation

#if canImport(AVFoundation)
import AVFoundation

// MARK: - Apple TTS provider using AVSpeechSynthesizer

public final class AppleTTSProvider: NSObject, TTSProvider, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    public let info = TTSProviderInfo(
        id: "apple",
        displayName: "Apple TTS (встроенный)",
        needsAPIKey: false,
        supportsStreaming: false
    )

    private let synthesizer = AVSpeechSynthesizer()
    private var continuation: CheckedContinuation<Data, Error>?
    private var audioBuffers: [AVAudioBuffer] = []
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?

    // Best available ru-RU voice (compact if enhanced not installed)
    public private(set) var selectedVoice: AVSpeechSynthesisVoice?

    public override init() {
        super.init()
        synthesizer.delegate = self
        selectedVoice = bestRussianVoice()
    }

    private func bestRussianVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("ru") }
        // Prefer quality: premium > enhanced > default
        let ranked = voices.sorted { a, b in
            qualityRank(a.quality) > qualityRank(b.quality)
        }
        return ranked.first ?? AVSpeechSynthesisVoice(language: "ru-RU")
    }

    private func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        case .default: return 1
        @unknown default: return 0
        }
    }

    /// Call at app start to verify ru-RU is available.
    public func checkLanguageSupport() throws {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
        guard !voices.isEmpty else { throw TTSError.unsupportedLanguage }
    }

    public func synthesize(text: String) async throws -> Data {
        guard selectedVoice != nil else { throw TTSError.notConfigured("Нет голоса ru-RU") }

        // AVSpeechSynthesizer writes audio to a delegate callback buffer-by-buffer.
        // We collect all PCM buffers and encode them to a WAV in-memory.
        return try await withCheckedThrowingContinuation { [weak self] cont in
            guard let self else { cont.resume(throwing: TTSError.synthesisError("deallocated")); return }
            self.continuation = cont
            self.audioBuffers = []
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = self.selectedVoice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            utterance.pitchMultiplier = 1.0
            utterance.volume = 1.0
            self.synthesizer.write(utterance) { [weak self] buffer in
                guard let self else { return }
                if let pcm = buffer as? AVAudioPCMBuffer {
                    self.audioBuffers.append(pcm)
                }
            }
        }
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                   didFinish utterance: AVSpeechUtterance) {
        guard let cont = continuation else { return }
        continuation = nil
        let data = encodeBuffersToWAV(audioBuffers)
        cont.resume(returning: data)
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                   didCancel utterance: AVSpeechUtterance) {
        continuation?.resume(throwing: TTSError.synthesisError("отменено"))
        continuation = nil
    }

    // MARK: - WAV encoding

    private func encodeBuffersToWAV(_ buffers: [AVAudioBuffer]) -> Data {
        guard let first = buffers.first as? AVAudioPCMBuffer,
              let format = Optional(first.format),
              let floatData = first.floatChannelData else {
            return Data()
        }
        _ = floatData
        _ = format
        // Collect all int16 samples
        var samples: [Int16] = []
        for buffer in buffers {
            guard let pcm = buffer as? AVAudioPCMBuffer,
                  let int16Data = pcm.int16ChannelData else { continue }
            let frameCount = Int(pcm.frameLength)
            for i in 0..<frameCount {
                samples.append(int16Data[0][i])
            }
        }
        guard !samples.isEmpty,
              let refBuf = buffers.first as? AVAudioPCMBuffer else { return Data() }
        let sampleRate = UInt32(refBuf.format.sampleRate)
        let channelCount = UInt16(1)
        let bitsPerSample = UInt16(16)
        return makeWAV(samples: samples, sampleRate: sampleRate, channels: channelCount, bitsPerSample: bitsPerSample)
    }

    private func makeWAV(samples: [Int16], sampleRate: UInt32, channels: UInt16, bitsPerSample: UInt16) -> Data {
        var data = Data()
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample) / 8
        let blockAlign = channels * bitsPerSample / 8
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = 36 + dataSize

        func append<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            data.append(contentsOf: withUnsafeBytes(of: &v, Array.init))
        }

        data.append(contentsOf: "RIFF".utf8)
        append(chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))   // PCM
        append(channels)
        append(sampleRate)
        append(byteRate)
        append(blockAlign)
        append(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        append(dataSize)
        for sample in samples { append(sample) }
        return data
    }
}
#endif
