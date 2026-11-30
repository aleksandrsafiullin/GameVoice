import SwiftUI
import UIKit
import AVFoundation
import GameVoiceCore
import Combine

@MainActor
final class AppViewModel: ObservableObject {
    // MARK: - Published state
    @Published var isRunning: Bool = false
    @Published var lastSubtitle: String = ""
    @Published var statusMessage: String = "Готово"
    @Published var routeDescription: String = "Динамик"
    @Published var languageError: String? = nil

    // MARK: - Settings
    let settingsStore = SettingsStore()
    @Published var settings: AppSettings

    // MARK: - Core services
    let statsTracker = StatsTracker(maxEvents: 20)
    let cache: AudioCache
    let stabilizer: SubtitleStabilizer
    var speechQueue: SpeechQueueManager?
    let keychain = KeychainStorage.shared

    // MARK: - App services
    let ocrService: OCRService
    var cameraService: CameraService?
    var demoFrameSource: DemoFrameSource?
    var ttsRegistry: TTSRegistry?
    var activeTTSProvider: (any TTSProvider)?

    private var cancellables = Set<AnyCancellable>()
    private var frameTimer: Timer?

    init() {
        let loaded = SettingsStore().load()
        self.settings = loaded
        self.cache = AudioCache(maxBytes: loaded.cacheMaxMB * 1024 * 1024)
        self.stabilizer = SubtitleStabilizer(
            settleMs: loaded.settleMs,
            stabilityCount: loaded.stabilityCount,
            cooldownMs: loaded.cooldownMs,
            textExpirySec: loaded.textExpirySec
        )
        self.ocrService = OCRService()

        Task { await self.setup() }
    }

    // MARK: - Setup

    private func setup() async {
        // Check ru-RU Vision language support
        let supported = ocrService.checkRussianSupport()
        if !supported {
            languageError = "Vision OCR: ru-RU не поддерживается на этом устройстве/версии iOS. Убедитесь, что установлен iOS 17+ и добавлен русский язык в настройках."
        }

        // Setup TTS
        let http = URLSessionHTTPClient()
        ttsRegistry = TTSRegistry(http: http)
        activeTTSProvider = ttsRegistry?.provider(for: settings.selectedProviderID)
        applyAPIKeys()

        // Setup audio session
        await AudioSessionManager.shared.configure()

        // Monitor audio route changes
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateRouteDescription() }
            .store(in: &cancellables)
        updateRouteDescription()

        // Setup camera or demo source
        if settings.demoModeEnabled {
            setupDemoFrameSource()
        } else {
            cameraService = CameraService()
        }
    }

    private func setupDemoFrameSource() {
        // Load bundled test PNGs from app bundle
        let entries: [(String, String)] = [
            ("subtitle_01", "Привет, я здесь."),
            ("subtitle_02", "Осторожно, стреляют!"),
            ("subtitle_03", "Нам нужно убираться отсюда прямо сейчас."),
            ("subtitle_04", "Деньги уже в машине."),
            ("subtitle_05", "Следи за ним."),
        ]
        demoFrameSource = DemoFrameSource.fromBundle(.main, fileNames: entries.map { ($0.0, $0.1) })
    }

    func applyAPIKeys() {
        guard let registry = ttsRegistry else { return }

        // Google
        if let google = registry.provider(for: .googleCloud) as? GoogleCloudTTSProvider {
            google.apiKey = try? keychain.get(.googleAPIKey)
            google.selectedVoice = settings.googleVoice
            google.speakingRate = settings.googleSpeakingRate
        }
        // Azure
        if let azure = registry.provider(for: .azureNeural) as? AzureNeuralTTSProvider {
            azure.subscriptionKey = try? keychain.get(.azureAPIKey)
            azure.region = settings.azureRegion
            azure.selectedVoice = settings.azureVoice
            azure.speakingRate = settings.azureSpeakingRate
        }
    }

    // MARK: - Start / Stop

    func start() {
        guard !isRunning else { return }
        stabilizer.reset()
        statsTracker.reset()

        let provider = activeTTSProvider
        let cache = self.cache
        let stats = self.statsTracker
        let stabilizer = self.stabilizer

        var callbacks = SpeechQueueCallbacks()
        callbacks.onSpeak = { [weak self] item in
            Task { @MainActor in self?.lastSubtitle = item.text }
        }
        callbacks.onDropped = { [weak self] item, reason in
            stats.record(PipelineEvent(kind: .dropped, text: item.text, detail: reason))
            Task { @MainActor in _ = self }
        }
        callbacks.onError = { [weak self] item, error in
            stabilizer.unmarkSpoken(item.normalized)
            stats.record(PipelineEvent(kind: .error, text: item.text, detail: error.localizedDescription))
            Task { @MainActor in self?.statusMessage = "Ошибка TTS: \(error.localizedDescription)" }
        }

        speechQueue = SpeechQueueManager(
            dropPolicy: settings.dropPolicy,
            maxQueueSize: settings.maxQueueSize,
            maxAgeSec: settings.maxQueueAgeSec,
            synthesize: { item in
                // Check cache first
                if let prov = provider {
                    let cached = cache.get(provider: prov.info.id, voice: "default", text: item.text)
                    if let data = cached { return data }
                    let data = try await prov.synthesize(text: item.text)
                    cache.set(provider: prov.info.id, voice: "default", text: item.text, data: data)
                    return data
                }
                throw TTSError.notConfigured("Нет провайдера TTS")
            },
            play: { _, data in
                try await AudioSessionManager.shared.play(data: data)
            },
            callbacks: callbacks
        )
        speechQueue?.start()

        // Start OCR timer
        let interval = 1.0 / settings.ocrFPS
        frameTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.processNextFrame()
        }

        isRunning = true
        statusMessage = "Идёт захват субтитров…"
    }

    func stop() {
        frameTimer?.invalidate()
        frameTimer = nil
        speechQueue?.stop()
        speechQueue = nil
        isRunning = false
        statusMessage = "Остановлено"
    }

    // MARK: - Frame processing

    private func processNextFrame() {
        if settings.demoModeEnabled {
            processDemoFrame()
        } else {
            processCameraFrame()
        }
    }

    private func processCameraFrame() {
        cameraService?.requestFrame { [weak self] pixelBuffer in
            guard let self, let pixelBuffer else { return }
            let token = LatencyToken()
            Task {
                await self.ocrService.recognize(pixelBuffer: pixelBuffer, region: self.settings.subtitleRegion) { [weak self] text in
                    guard let self else { return }
                    var t = token
                    t.ocrDoneTime = ProcessInfo.processInfo.systemUptime
                    await MainActor.run { self.handleOCRResult(text, token: t) }
                }
            }
        }
    }

    private func processDemoFrame() {
        guard let frameData = demoFrameSource?.nextFrame() else { return }
        guard let uiImage = UIImage(data: frameData), let cgImage = uiImage.cgImage else { return }
        let token = LatencyToken()
        Task {
            await self.ocrService.recognize(cgImage: cgImage, region: self.settings.subtitleRegion) { [weak self] text in
                guard let self else { return }
                var t = token
                t.ocrDoneTime = ProcessInfo.processInfo.systemUptime
                await MainActor.run { self.handleOCRResult(text, token: t) }
            }
        }
    }

    private func handleOCRResult(_ text: String?, token: LatencyToken) {
        guard let text, !text.isEmpty else {
            stabilizer.clear()
            return
        }
        let result = stabilizer.update(rawText: text)
        guard result.shouldSpeak else {
            if !result.skipReason.isEmpty && result.skipReason.contains("уже") {
                statsTracker.record(PipelineEvent(kind: .deduped, text: result.text))
            }
            return
        }
        stabilizer.markSpoken(result.normalized)
        var t = token
        t.synthStartTime = ProcessInfo.processInfo.systemUptime
        let item = SpeechItem(text: result.text, normalized: result.normalized)
        speechQueue?.enqueue(item)
        statsTracker.record(PipelineEvent(
            kind: .spoken,
            text: result.text,
            captureToOCRMs: t.captureToOCRMs,
            ocrToSynthMs: t.ocrToSynthMs
        ))
    }

    // MARK: - Settings updates

    func saveSettings() {
        settingsStore.save(settings)
        stabilizer.settleMs = settings.settleMs
        stabilizer.cooldownMs = settings.cooldownMs
        stabilizer.textExpirySec = settings.textExpirySec
        stabilizer.stabilityCount = settings.stabilityCount
        activeTTSProvider = ttsRegistry?.provider(for: settings.selectedProviderID)
        applyAPIKeys()
    }

    func saveAPIKey(_ value: String, for key: KeychainKey) {
        try? keychain.set(value, for: key)
        applyAPIKeys()
    }

    // MARK: - Audio route

    private func updateRouteDescription() {
        let route = AVAudioSession.sharedInstance().currentRoute
        let outputs = route.outputs.map { $0.portName }.joined(separator: ", ")
        routeDescription = outputs.isEmpty ? "Нет вывода" : outputs
    }
}
