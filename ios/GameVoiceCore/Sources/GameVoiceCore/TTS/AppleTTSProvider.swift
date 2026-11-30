import Foundation

#if canImport(AVFoundation)
import AVFoundation
import os

private let ttsLog = Logger(subsystem: "com.gamevoice", category: "tts")

// MARK: - Apple TTS provider using AVSpeechSynthesizer

public final class AppleTTSProvider: NSObject, TTSProvider, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    public let info = TTSProviderInfo(
        id: "apple",
        displayName: "Apple TTS (built-in)",
        needsAPIKey: false,
        supportsStreaming: false
    )

    // Strong reference — synthesizer must stay alive for the entire write() call.
    private let synthesizer = AVSpeechSynthesizer()
    private var pendingContinuation: CheckedContinuation<Data, Error>?
    private var audioFile: AVAudioFile?
    private var tempFileURL: URL?

    public var selectedVoice: AVSpeechSynthesisVoice?

    /// Identifier of the currently selected voice (for debug overlay / persistence).
    public var selectedVoiceIdentifier: String? { selectedVoice?.identifier }

    public override init() {
        super.init()
        synthesizer.delegate = self
        selectedVoice = bestVoice(language: "ru")
        ttsLog.info("AppleTTSProvider init, selected voice: \(self.selectedVoice?.name ?? "none") id=\(self.selectedVoice?.identifier ?? "nil")")
    }

    // MARK: - Voice selection

    public func bestVoice(language: String) -> AVSpeechSynthesisVoice? {
        let voices = Self.installedVoices(languagePrefix: language)
        let ranked = voices.sorted { qualityRank($0.quality) > qualityRank($1.quality) }
        ttsLog.debug("Available \(language) voices: \(voices.map(\.name).joined(separator: ", "))")
        return ranked.first ?? AVSpeechSynthesisVoice(language: "\(language)-\(language.uppercased())")
    }

    /// Select by concrete AVSpeechSynthesisVoice.identifier. Returns false if not installed.
    @discardableResult
    public func selectVoice(identifier: String) -> Bool {
        guard let voice = AVSpeechSynthesisVoice(identifier: identifier) else {
            ttsLog.warning("Voice identifier not installed: \(identifier)")
            return false
        }
        selectedVoice = voice
        return true
    }

    public static func installedVoices(languagePrefix: String) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(languagePrefix) }
    }

    public static func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        case .default: return 1
        @unknown default: return 0
        }
    }

    private func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        Self.qualityRank(quality)
    }

    public static func voiceInfo(from voice: AVSpeechSynthesisVoice) -> AppleVoiceInfo {
        let gender: AppleVoiceGenderHint
        switch voice.gender {
        case .female: gender = .female
        case .male: gender = .male
        case .unspecified: gender = .unspecified
        @unknown default: gender = .unspecified
        }
        return AppleVoiceInfo(
            identifier: voice.identifier,
            name: voice.name,
            language: voice.language,
            qualityRank: qualityRank(voice.quality),
            gender: gender
        )
    }

    public func checkLanguageSupport() throws {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
        guard !voices.isEmpty else { throw TTSError.unsupportedLanguage }
    }

    // MARK: - Synthesize via write() with AVAudioFile

    public func synthesize(text: String) async throws -> Data {
        guard selectedVoice != nil else {
            throw TTSError.notConfigured("No voice for selected language")
        }

        // Cancel any in-flight synthesis (e.g. called from two tasks simultaneously)
        synthesizer.stopSpeaking(at: .immediate)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("caf")
        ttsLog.info("synthesize: '\(text.prefix(40))' → \(url.lastPathComponent)")

        return try await withCheckedThrowingContinuation { [weak self] cont in
            guard let self else {
                cont.resume(throwing: TTSError.synthesisError("provider deallocated"))
                return
            }
            self.pendingContinuation = cont
            self.tempFileURL = url
            self.audioFile = nil   // created lazily on first buffer

            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = self.selectedVoice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            utterance.pitchMultiplier = 1.0
            utterance.volume = 1.0

            // The write() callback is called on an arbitrary background thread.
            // `self` is captured strongly via the closure to prevent premature deallocation.
            self.synthesizer.write(utterance) { [self] buffer in
                self.handleWriteBuffer(buffer)
            }
        }
    }

    // MARK: - Buffer callback

    private func handleWriteBuffer(_ buffer: AVAudioBuffer) {
        guard let pcm = buffer as? AVAudioPCMBuffer else {
            ttsLog.warning("write() delivered non-PCM buffer — ignoring")
            return
        }

        // End-marker: frameLength == 0 signals synthesis is complete.
        if pcm.frameLength == 0 {
            ttsLog.info("End-marker buffer received, finalizing audio file")
            finalizeAudio()
            return
        }

        // Create the CAF file on the first real buffer using the buffer's own format.
        // This avoids format mismatch — write() delivers float32 PCM, NOT int16.
        if audioFile == nil, let url = tempFileURL {
            do {
                audioFile = try AVAudioFile(
                    forWriting: url,
                    settings: pcm.format.settings,
                    commonFormat: pcm.format.commonFormat,
                    interleaved: pcm.format.isInterleaved
                )
                ttsLog.debug("Audio file created: sr=\(pcm.format.sampleRate) ch=\(pcm.format.channelCount)")
            } catch {
                ttsLog.error("Failed to create audio file: \(error)")
                fail(TTSError.synthesisError("Cannot create temp audio file: \(error.localizedDescription)"))
                return
            }
        }

        do {
            try audioFile?.write(from: pcm)
        } catch {
            ttsLog.error("Failed to write buffer (frameLength=\(pcm.frameLength)): \(error)")
            fail(TTSError.synthesisError("Audio file write failed: \(error.localizedDescription)"))
        }
    }

    private func finalizeAudio() {
        audioFile = nil   // closing AVAudioFile flushes and finalizes the file

        guard let url = tempFileURL else {
            fail(TTSError.synthesisError("No temp file URL"))
            return
        }
        tempFileURL = nil

        do {
            let data = try Data(contentsOf: url)
            try? FileManager.default.removeItem(at: url)
            guard !data.isEmpty else {
                fail(TTSError.synthesisError("Empty audio data after synthesis"))
                return
            }
            ttsLog.info("Audio ready: \(data.count) bytes")
            pendingContinuation?.resume(returning: data)
            pendingContinuation = nil
        } catch {
            try? FileManager.default.removeItem(at: url)
            fail(TTSError.synthesisError("Cannot read audio file: \(error.localizedDescription)"))
        }
    }

    private func fail(_ error: Error) {
        pendingContinuation?.resume(throwing: error)
        pendingContinuation = nil
        audioFile = nil
        if let url = tempFileURL { try? FileManager.default.removeItem(at: url) }
        tempFileURL = nil
    }

    // MARK: - AVSpeechSynthesizerDelegate
    // On iOS 17+ (our minimum), write() always delivers the frameLength==0 end-marker,
    // so didFinish is not needed as a completion signal.
    // We use didCancel to surface explicit cancellations only.
    //
    // We do NOT call finalizeAudio() from didFinish because it races with the next
    // synthesize() call: didFinish for utterance N can fire after synthesize(N+1)
    // has already set pendingContinuation, causing premature completion of N+1.

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                   didFinish utterance: AVSpeechUtterance) {
        ttsLog.debug("speechSynthesizer didFinish (no action needed — end-marker handles completion)")
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                   didCancel utterance: AVSpeechUtterance) {
        ttsLog.info("speechSynthesizer didCancel")
        fail(TTSError.synthesisError("synthesis cancelled"))
    }
}
#endif
