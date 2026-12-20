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
    @Published var statusMessage: String = L10n.t("Ready")
    @Published var routeDescription: String = L10n.t("Speaker")

    // MARK: - Settings
    let settingsStore = SettingsStore()
    @Published var settings: AppSettings
    @Published var cameraState: CameraReadiness = .waiting
    @Published private(set) var speechReady = false
    /// A one-shot intent per process, never re-armed by a view appearing or a
    /// return from the background after the user pressed Stop.
    var pendingAutomaticStart = false
    private var captureGeneration = 0

    // MARK: - Core services
    let statsTracker = StatsTracker(maxEvents: 20)
    let cache: AudioCache
    private var subtitleStabilizers: [SubtitleStabilizer] = []
    var speechQueue: SpeechQueueManager?
    let keychain = KeychainStorage.shared

    // MARK: - Character voices
    @Published var voiceMapping: VoiceMapping
    // Per-(providerID, voiceID) provider instances for per-character synthesis
    var voiceProviders: [VoiceProviderKey: any TTSProvider] = [:]

    // MARK: - App services
    let tipStore = TipStore()
    let adFree = AdFreeEntitlement.shared
    let adProvider: any AdProvider
    let ocrService: OCRService
    var cameraService: CameraService?
    // Published so CameraPreviewView.updateUIView fires when the session is ready.
    @Published var cameraPreviewLayer: AVCaptureVideoPreviewLayer? = nil
    /// Back-camera lenses present on this device (0.5× / 1× / 3× …).
    @Published private(set) var availableLenses: [CameraLensOption] = []
    @Published private(set) var isSwitchingLens = false
    @Published var lensSwitchFailed = false
    let usesDemoFrames: Bool
    var demoFrameSource: DemoFrameSource?
    // Debug pipeline info
    let debugInfo = DebugInfo()
    var ttsRegistry: TTSRegistry?
    var activeTTSProvider: (any TTSProvider)?
    private var captureOpenAIProvider: OpenAIRealtimeTTSProvider?
#if DEBUG
    /// True when launched with `-ScreenshotMode YES` (DEBUG only).
    let screenshotModeEnabled: Bool
    private var screenshotSimulation: ScreenshotSimulation?
    var setupTestImage: UIImage?
#endif

    private var cancellables = Set<AnyCancellable>()
    private var frameTimer: Timer?

    init() {
        var loaded = SettingsStore().load()
        let uiTest = UITestMode.isEnabled
#if DEBUG
        let screenshot = ScreenshotMode.isEnabled
        self.screenshotModeEnabled = screenshot
        self.usesDemoFrames = uiTest || screenshot
        // UITestMode wins when both are set — idle main screen for hit-testing.
        if uiTest {
            UITestMode.applyLaunchOverrides(to: &loaded)
        } else if screenshot {
            ScreenshotMode.applyLaunchOverrides(to: &loaded)
        }
#else
        self.usesDemoFrames = false
#endif
        self.settings = loaded
        self.pendingAutomaticStart = loaded.setupStep == .complete && (!usesDemoFrames || UITestMode.setupScenario != nil)
        if usesDemoFrames, UITestMode.setupScenario == nil { self.cameraState = .ready }
        self.cache = AudioCache(maxBytes: loaded.cacheMaxMB * 1024 * 1024)
        self.ocrService = OCRService()
        // StoreKit and consent are checked before any ad request.
#if canImport(GoogleMobileAds)
        if !usesDemoFrames, let config = AdMobConfiguration.current {
            self.adProvider = AdMobProvider(unitID: config.bannerUnitID)
        } else {
            self.adProvider = NoOpAdProvider()
        }
#else
        self.adProvider = NoOpAdProvider()
#endif
#if DEBUG
        if screenshotModeEnabled {
            self.voiceMapping = ScreenshotMode.voicePreset(providerID: loaded.selectedProviderID)
        } else if let snapData = UserDefaults.standard.data(forKey: "VoiceMapping_v1"),
                  let snap = try? JSONDecoder().decode(VoiceMapping.Snapshot.self, from: snapData) {
            self.voiceMapping = VoiceMapping(snapshot: snap)
            if self.voiceMapping.activeProviderID != loaded.selectedProviderID.rawValue {
                _ = self.voiceMapping.activateProvider(loaded.selectedProviderID.rawValue)
            }
        } else {
            self.voiceMapping = VoiceMapping.gtaVIPreset(providerID: loaded.selectedProviderID)
        }
#else
        // Load persisted voice mapping or start with GTA VI preset
        if let snapData = UserDefaults.standard.data(forKey: "VoiceMapping_v1"),
           let snap = try? JSONDecoder().decode(VoiceMapping.Snapshot.self, from: snapData) {
            self.voiceMapping = VoiceMapping(snapshot: snap)
            // Align active slice with Settings provider (keeps other providers intact).
            if self.voiceMapping.activeProviderID != loaded.selectedProviderID.rawValue {
                _ = self.voiceMapping.activateProvider(loaded.selectedProviderID.rawValue)
            }
        } else {
            self.voiceMapping = VoiceMapping.gtaVIPreset(providerID: loaded.selectedProviderID)
        }
#endif
        // Prepare the service without requesting access until both languages are chosen.
        if !usesDemoFrames {
            let camera = CameraService()
            if let kind = CameraLensKind(rawValue: loaded.selectedCameraLens) {
                camera.setPreferredLens(kind)
            }
            self.cameraService = camera
            camera.onPreviewLayerReady = { [weak self] layer in
                self?.cameraPreviewLayer = layer   // triggers CameraPreviewView.updateUIView
            }
        }
        if uiTest {
            self.availableLenses = UITestMode.mockLenses
        } else if usesDemoFrames {
            self.availableLenses = CameraLensCatalog.discoverBackLenses()
        }
        // Mirror StoreKit tip diagnostics into the debug overlay.
        self.tipStore.onDiagnostics = { [weak self] requested, count, error, note in
            guard let self else { return }
            self.debugInfo.tipRequestedIDs = requested
            self.debugInfo.tipReturnedCount = count
            self.debugInfo.tipLoadError = error
            self.debugInfo.tipLoadNote = note
        }
        Task { await self.setup() }
    }

    // MARK: - Setup

    /// Subtitle OCR languages Vision can recognize on this device (GTA set ∩ VN).
    var availableSubtitleLanguages: [SubtitleLanguage] {
        ocrService.availableSubtitleLanguages()
    }

    private func setup() async {
        // A restored device can support a different set of Vision languages.
        // Ask again instead of silently reading in the first supported language.
        if settings.setupStep.needsCamera, !usesDemoFrames,
           !ocrService.checkLanguageSupport(settings.subtitleLanguage) {
            pendingAutomaticStart = false
            setSetupStep(.subtitleLanguage)
        }
        // Restore ad-free from transaction history (also covers new device same Apple ID)
        Task { await adFree.loadIfNeeded() }

        // Setup TTS
        let http = URLSessionHTTPClient()
        ttsRegistry = TTSRegistry(http: http)
        applyAPIKeys()

        // Setup audio session
        await AudioSessionManager.shared.configure()

        // Monitor audio route changes
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateRouteDescription() }
            .store(in: &cancellables)
        updateRouteDescription()

        // Build per-voice provider pool
        lastSavedLanguage = settings.subtitleLanguage
        if settings.setupStep == .complete { rebuildVoiceProviders() }

        // Demo frame source (non-camera path for Simulator/CI)
        if usesDemoFrames && UITestMode.setupScenario == nil {
            setupDemoFrameSource()
        }
#if DEBUG
        if screenshotModeEnabled {
            let sim = ScreenshotSimulation(vm: self)
            screenshotSimulation = sim
            // Brief delay so first frame of UI is laid out before HUD text appears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                sim.start()
            }
        }
#endif
        speechReady = true
        startIfReady()
    }

    private func setupDemoFrameSource() {
#if DEBUG
        if screenshotModeEnabled,
           let url = Bundle.main.url(forResource: ScreenshotMode.sceneImageName, withExtension: "png"),
           let data = try? Data(contentsOf: url) {
            let frame = DemoFrame(
                imageName: ScreenshotMode.sceneImageName,
                imageData: data,
                expectedText: "Mira: We need to move — now."
            )
            demoFrameSource = DemoFrameSource(frames: [frame], repeatFrames: true)
            return
        }
#endif
        // Load bundled test PNGs from app bundle (when present).
        let entries: [(String, String)] = [
            ("subtitle_01", "Привет, я здесь."),
            ("subtitle_02", "Осторожно, стреляют!"),
            ("subtitle_03", "Нам нужно убираться отсюда прямо сейчас."),
            ("subtitle_04", "Деньги уже в машине."),
            ("subtitle_05", "Следи за ним."),
        ]
        demoFrameSource = DemoFrameSource.fromBundle(.main, fileNames: entries.map { ($0.0, $0.1) })
    }

#if DEBUG
    /// Background still used by `CameraPreviewView` in screenshot / demo visuals.
    var screenshotBackgroundImage: UIImage? {
        guard usesDemoFrames else { return nil }
        return setupTestImage ?? ScreenshotMode.loadSceneImage()
    }
#endif

    func applyAPIKeys() {
        guard let registry = ttsRegistry else { return }

        // Apple
        if let apple = registry.provider(for: .apple) as? AppleTTSProvider {
            apple.speakingRateMultiplier = settings.appleSpeakingRate
        }
        // Google
        if let google = registry.provider(for: .googleCloud) as? GoogleCloudTTSProvider {
            google.apiKey = try? keychain.get(.googleAPIKey)
            google.voiceName = settings.googleVoiceID
            google.languageCode = settings.subtitleLanguage.googleLanguageCode
            google.speakingRate = settings.googleSpeakingRate
        }
        registry.openAIProvider = makeOpenAIProvider(
            voice: OpenAIRealtimeVoice(rawValue: voiceMapping.narrator.voiceID) ?? .marin
        )
        activeTTSProvider = registry.provider(for: settings.selectedProviderID)
    }

    func makeOpenAIProvider(voice: OpenAIRealtimeVoice = .marin) -> OpenAIRealtimeTTSProvider {
        OpenAIRealtimeTTSProvider(apiKey: try? keychain.get(.openAIAPIKey), voice: voice)
    }

    func updateAPIKey(_ value: String?, for key: KeychainKey) throws {
        if let value {
            try keychain.set(value, for: key)
        } else {
            try keychain.remove(key)
        }
        // Running sessions keep their own provider instances.
        if (key == .openAIAPIKey && captureOpenAIProvider != nil)
            || (key == .googleAPIKey && isRunning && settings.selectedProviderID == .googleCloud) {
            stop()
        }
        applyAPIKeys()
        rebuildVoiceProviders()
    }

    func selectTTSProvider(_ id: TTSProviderID) {
        guard id != settings.selectedProviderID else { return }
        if isRunning, id == .openAI || captureOpenAIProvider != nil { stop() }
        settings.selectedProviderID = id
        voiceMapping.activateProvider(id.rawValue)
        applyAPIKeys()
    }

    // MARK: - Start / Stop

    func start() {
        guard !isRunning, settings.setupStep == .complete, speechReady, cameraState == .ready,
              activeTTSProvider != nil else { return }
        pendingAutomaticStart = false
        captureGeneration &+= 1
        let generation = captureGeneration
        lastSubtitle = ""
        subtitleStabilizers.removeAll()
        statsTracker.reset()

        let provider = activeTTSProvider
        let cache = self.cache
        let stats = self.statsTracker
        let language = settings.subtitleLanguage.avSpeechLanguage
        let narratorVoice = OpenAIRealtimeVoice(rawValue: voiceMapping.narrator.voiceID) ?? .marin
        let openAI = settings.selectedProviderID == .openAI ? makeOpenAIProvider(voice: narratorVoice) : nil
        captureOpenAIProvider = openAI
        if let openAI, openAI.isConfigured {
            Task.detached(priority: .userInitiated) { await openAI.preconnect() }
            AudioSessionManager.shared.prepareStreaming()
        }

        var callbacks = SpeechQueueCallbacks()
        callbacks.onDropped = { [weak self] item, reason in
            stats.record(PipelineEvent(kind: .dropped, text: item.text, detail: reason))
            Task { @MainActor in _ = self }
        }
        callbacks.onError = { [weak self] item, error in
            let detail = speechErrorDescription(error)
            stats.record(PipelineEvent(kind: .error, text: item.text, detail: detail))
            Task { @MainActor in
                guard self?.captureGeneration == generation else { return }
                self?.subtitleStabilizers.first { $0.episodeID == item.subtitleID }?.unmarkSpoken(item.normalized)
                self?.statusMessage = String(format: L10n.t("TTS Error: %@"), detail)
            }
        }

        let voiceProviderSnapshot = voiceProviders
        let appleFallback: AppleTTSProvider = {
            if let existing = ttsRegistry?.provider(for: .apple) as? AppleTTSProvider {
                existing.speakingRateMultiplier = settings.appleSpeakingRate
                return existing
            }
            let fresh = AppleTTSProvider()
            fresh.speakingRateMultiplier = settings.appleSpeakingRate
            return fresh
        }()
        speechQueue = SpeechQueueManager(
            dropPolicy: settings.dropPolicy,
            maxQueueSize: settings.maxQueueSize,
            maxAgeSec: settings.maxQueueAgeSec,
            speak: { [weak self] item in
                // Resolve provider: use per-voice provider if available, else default
                let prov: (any TTSProvider)?
                if let openAI {
                    let voiceID = item.voiceAssignment?.voiceID ?? ""
                    prov = openAI.usingVoice(OpenAIRealtimeVoice(rawValue: voiceID) ?? narratorVoice)
                } else if let assignment = item.voiceAssignment {
                    let key = VoiceProviderKey(providerID: assignment.providerID, voiceID: assignment.voiceID)
                    prov = voiceProviderSnapshot[key] ?? provider
                } else {
                    prov = provider
                }
                guard let prov else { throw TTSError.notConfigured(L10n.t("No TTS provider")) }
                // Report the actual Apple voice identifier used
                let resolvedID: String
                if let apple = prov as? AppleTTSProvider {
                    resolvedID = apple.selectedVoiceIdentifier ?? item.voiceAssignment?.voiceID ?? "default"
                } else {
                    resolvedID = (prov as? OpenAIRealtimeTTSProvider)?.voice.rawValue
                        ?? item.voiceAssignment?.voiceID ?? "default"
                }
                Task { @MainActor in self?.debugInfo.lastTTSVoiceID = resolvedID }
                let spokenText = speechSynthesisText(item.text)
                let openAIVoice = prov as? OpenAIRealtimeTTSProvider
                let playbackRate = openAIVoice == nil ? 1.0 : (await self?.settings.openAISpeakingRate ?? 1.0)
                let voiceID = openAIVoice?.voice.rawValue ?? item.voiceAssignment?.voiceID ?? "default"
                let cacheProvider = openAIVoice == nil ? prov.info.id : "\(prov.info.id):\(OpenAIRealtimeTTSProvider.model)"
                if let cached = cache.get(provider: cacheProvider, voice: voiceID, text: spokenText) {
                    try await AudioSessionManager.shared.play(data: cached, rate: playbackRate)
                    return
                }
                let data: Data
                do {
                    if let openAIVoice {
                        let wav = try await AudioSessionManager.shared.playStreaming(
                            text: spokenText, provider: openAIVoice, rate: playbackRate
                        )
                        cache.set(provider: cacheProvider, voice: voiceID, text: spokenText, data: wav)
                        return
                    }
                    data = try await prov.synthesize(text: spokenText)
                    cache.set(provider: cacheProvider, voice: voiceID, text: spokenText, data: data)
                } catch {
                    try Task.checkCancellation()
                    let streamError = error as? StreamingSpeechError
                    let cause = streamError?.cause ?? error
                    // Fallback only while the subtitle can still be spoken without repeating it.
                    guard !(cause is CancellationError), prov.info.id != TTSProviderID.apple.rawValue,
                          streamError?.startedPlaying != true else { throw cause }
                    let detail = speechErrorDescription(cause)
                    stats.record(PipelineEvent(kind: .error, text: item.text,
                                               detail: "TTS fallback to Apple: \(detail)"))
                    Task { @MainActor in
                        guard self?.captureGeneration == generation else { return }
                        self?.statusMessage = String(format: L10n.t("TTS Error: %@"), detail)
                        self?.debugInfo.lastTTSVoiceID = appleFallback.selectedVoiceIdentifier ?? "apple-fallback"
                    }
                    let code = item.voiceAssignment?.languageCode ?? ""
                    let lang = String((code.isEmpty ? language : code).prefix(2))
                    appleFallback.selectedVoice = appleFallback.bestVoice(language: lang)
                    data = try await appleFallback.synthesize(text: spokenText)
                    cache.set(provider: "apple", voice: "fallback:\(voiceID)", text: spokenText, data: data)
                }
                try Task.checkCancellation()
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
        IdleTimerController.shared.updateSession(running: true)
        statusMessage = L10n.t("capture.waiting")
    }

    func stop() {
        pendingAutomaticStart = false
        captureGeneration &+= 1
        frameTimer?.invalidate()
        frameTimer = nil
        speechQueue?.stop()
        speechQueue = nil
        AudioSessionManager.shared.stop()
        if let captureOpenAIProvider {
            self.captureOpenAIProvider = nil
            AudioSessionManager.shared.stopStreaming()
            Task { await captureOpenAIProvider.close() }
        }
#if DEBUG
        screenshotSimulation?.stop()
#endif
        isRunning = false
        IdleTimerController.shared.updateSession(running: false)
        statusMessage = L10n.t("Stopped")
    }

    // MARK: - Frame processing

    private func processNextFrame() {
        if usesDemoFrames {
            processDemoFrame()
        } else {
            processCameraFrame()
        }
    }

    private func processCameraFrame() {
        guard let camera = cameraService else { return }

        // ── COORDINATE CONVERSION ───────────────────────────────────────────────
        // Capture buffers stay raw (sensor landscape). Preview rotates via
        // RotationCoordinator. Vision orientation + ROI track interface orientation
        // (refreshed mid-session without restarting the capture session).
        // Snapshot orientation once with ROI — re-reading after requestFrame can
        // desync ROI space from VNImageRequestHandler orientation mid-rotation.
        let frameOrientation = camera.bufferOrientation
        let rawROI: CGRect
        if let previewLayer = cameraPreviewLayer, previewLayer.bounds.width > 0 {
            let layerBounds = previewLayer.bounds
            let region = settings.subtitleRegion
            let layerRect = CGRect(
                x: region.x * layerBounds.width,
                y: region.y * layerBounds.height,
                width: region.width * layerBounds.width,
                height: region.height * layerBounds.height
            )
            let sensorRect = previewLayer.metadataOutputRectConverted(fromLayerRect: layerRect)
            rawROI = OCRService.visionROI(fromSensorRect: sensorRect, orientation: frameOrientation)
        } else if camera.lastBufferWidth > 0, camera.lastBufferHeight > 0 {
            // Aspect-fill aware fallback (same contract as unit tests).
            let iface = CameraService.currentInterfaceOrientation()
            let viewSize: CGSize = {
                switch iface {
                case .landscapeLeft, .landscapeRight:
                    return CGSize(width: 852, height: 393)
                default:
                    return CGSize(width: 393, height: 852)
                }
            }()
            rawROI = VisionRegionMapper.mapAspectFill(
                screenRegion: settings.subtitleRegion,
                viewSize: viewSize,
                bufferSize: CGSize(width: camera.lastBufferWidth, height: camera.lastBufferHeight),
                interfaceOrientation: iface,
                cameraPosition: .back
            ).normalizedROI
        } else {
            // No live preview / buffer — idealized mapper.
            rawROI = VisionRegionMapper.map(
                screenRegion: settings.subtitleRegion,
                interfaceOrientation: CameraService.currentInterfaceOrientation(),
                cameraPosition: .back
            ).normalizedROI
        }
        // Never hand Vision an empty ROI (it would scan the full frame).
        let visionROI = OCRObservationFilter.sanitizedROI(rawROI)
        guard !visionROI.isNull else { return }
        let language = settings.subtitleLanguage.resolvedVisionLanguage(
            supported: ocrService.supportedLanguages()
        ) ?? settings.subtitleLanguage.visionLanguage

        debugInfo.visionROI = visionROI
        debugInfo.framesRequested += 1
        refreshOrientationDiagnostics(camera: camera, visionOrientation: frameOrientation)

        let generation = captureGeneration
        camera.requestFrame { [weak self] pixelBuffer in
            guard let self, let pixelBuffer else { return }
            self.debugInfo.framesReceived += 1
            self.debugInfo.bufferWidth = camera.lastBufferWidth
            self.debugInfo.bufferHeight = camera.lastBufferHeight
            self.debugInfo.videoRotationAngle = camera.lastVideoRotationAngle
            self.debugInfo.videoOrientationRaw = camera.lastVideoOrientationRaw
            self.debugInfo.connectionRotationExplicitlySet = camera.connectionRotationExplicitlySet
            self.refreshOrientationDiagnostics(camera: camera, visionOrientation: frameOrientation)
            let token = LatencyToken()
            Task {
                await self.ocrService.recognize(
                    pixelBuffer: pixelBuffer,
                    visionROI: visionROI,
                    orientation: frameOrientation,
                    language: language,
                    debugCropHandler: { [weak self] crop in
                        Task { @MainActor in self?.debugInfo.lastROICrop = crop }
                    }
                ) { [weak self] result in
                    guard let self else { return }
                    var t = token
                    t.ocrDoneTime = ProcessInfo.processInfo.systemUptime
                    await MainActor.run { self.handleOCRResult(result, token: t, generation: generation) }
                }
            }
        }
    }

    private func refreshOrientationDiagnostics(
        camera: CameraService,
        visionOrientation: CGImagePropertyOrientation
    ) {
        debugInfo.interfaceOrientationRaw = Int(CameraService.currentInterfaceOrientation().rawValue)
        debugInfo.deviceOrientationRaw = Int(CameraService.currentDeviceOrientation().rawValue)
        debugInfo.visionOrientationRaw = visionOrientation.rawValue
        debugInfo.recommendedCaptureAngle = camera.recommendedCaptureAngle
        if let match = availableLenses.first(where: { $0.kind == camera.currentLens }) {
            debugInfo.lensLabel = match.label
        }
    }

    // MARK: - Camera lenses

    /// Discover after authorization. A restored preference may not be present
    /// on this phone, in which case the capture session falls back to wide.
    func syncCameraLenses() {
        guard let cameraService else { return }
        availableLenses = CameraLensCatalog.discoverBackLenses()
        rememberLens(cameraService.currentLens)
    }

    func selectLens(_ kind: CameraLensKind) {
        guard cameraState == .ready, !isSwitchingLens, selectedLensKind != kind,
              availableLenses.contains(where: { $0.kind == kind }) else { return }
        if usesDemoFrames {
            rememberLens(kind)
            return
        }
        guard let cameraService else { return }
        isSwitchingLens = true
        cameraService.switchLens(kind) { [weak self] ok in
            guard let self else { return }
            self.isSwitchingLens = false
            if ok { self.rememberLens(kind) }
            else { self.lensSwitchFailed = true }
        }
    }

    private func rememberLens(_ kind: CameraLensKind) {
        if let match = availableLenses.first(where: { $0.kind == kind }) {
            debugInfo.lensLabel = match.label
        }
        if settings.selectedCameraLens != kind.rawValue {
            settings.selectedCameraLens = kind.rawValue
            settingsStore.save(settings)
        }
    }

    var selectedLensKind: CameraLensKind {
        CameraLensKind(rawValue: settings.selectedCameraLens) ?? .wide
    }

    private func processDemoFrame() {
        let generation = captureGeneration
        guard let frameData = demoFrameSource?.nextFrame() else { return }
        guard let uiImage = UIImage(data: frameData), let cgImage = uiImage.cgImage else { return }
        let language = settings.subtitleLanguage.resolvedVisionLanguage(
            supported: ocrService.supportedLanguages()
        ) ?? settings.subtitleLanguage.visionLanguage
        debugInfo.framesRequested += 1
        let token = LatencyToken()
        Task {
            // CGImage (natural orientation): OCRService flips Y internally
            await self.ocrService.recognize(
                cgImage: cgImage,
                region: self.settings.subtitleRegion,
                language: language
            ) { [weak self] result in
                guard let self else { return }
                var t = token
                t.ocrDoneTime = ProcessInfo.processInfo.systemUptime
                await MainActor.run {
                    self.debugInfo.framesReceived += 1
                    self.handleOCRResult(result, token: t, generation: generation)
                }
            }
        }
    }

    private func handleOCRResult(_ result: OCRResult?, token: LatencyToken, generation: Int) {
        guard isRunning, generation == captureGeneration else { return }
        debugInfo.framesOCRd += 1

        guard let result else {
            debugInfo.lastOCRText = "<empty>"
            debugInfo.lastOCRConfidence = 0
            debugInfo.lastOCRObservationCount = 0
            statsTracker.record(PipelineEvent(kind: .ocrEmpty, text: "", detail: "OCR empty"))
            subtitleStabilizers.forEach { $0.clear() }
            return
        }

        debugInfo.lastOCRObservationCount = result.observationCount
        guard !result.text.isEmpty else {
            debugInfo.lastOCRText = "<empty obs=\(result.observationCount)>"
            debugInfo.lastOCRConfidence = 0
            statsTracker.record(PipelineEvent(kind: .ocrEmpty, text: "", detail: "OCR empty"))
            subtitleStabilizers.forEach { $0.clear() }
            return
        }

        debugInfo.lastOCRText = result.text
        debugInfo.lastOCRConfidence = result.confidence

        // Split multi-line OCR: drop garbage HUD lines, parse each speaker line separately.
        let requireCyrillic = settings.subtitleLanguage == .russian
        let lines = parseSubtitleLines(result.text, requireCyrillic: requireCyrillic)
        guard !lines.isEmpty else {
            debugInfo.lastParsedSpeaker = nil
            debugInfo.lastParsedText = "<all garbage>"
            subtitleStabilizers.forEach { $0.clear() }
            return
        }

        let recognizedSubtitle = lines.map(\.text).joined(separator: "\n")
        if lastSubtitle.isEmpty { statusMessage = L10n.t("Capturing subtitles\u{2026}") }
        if lastSubtitle != recognizedSubtitle {
            lastSubtitle = recognizedSubtitle
        }

        // Count each frame once per visible speaker block. Sharing a single
        // stabilizer made two blocks in one frame look like alternating episodes.
        while subtitleStabilizers.count < lines.count {
            subtitleStabilizers.append(SubtitleStabilizer(
                settleMs: settings.settleMs,
                stabilityCount: settings.stabilityCount,
                cooldownMs: settings.cooldownMs,
                textExpirySec: settings.textExpirySec,
                requireCyrillic: requireCyrillic,
                speaksWholeBlock: true
            ))
        }
        subtitleStabilizers.dropFirst(lines.count).forEach { $0.clear() }

        var t = token
        var dropPending = false
        var readyItems: [SpeechItem] = []
        for (index, parsed) in lines.enumerated() {
            let stabilizer = subtitleStabilizers[index]
            debugInfo.lastParsedSpeaker = parsed.speaker
            debugInfo.lastParsedText = parsed.text

            let stabResult = stabilizer.update(rawText: parsed.text)
            debugInfo.stabilizerState = stabResult.state
            debugInfo.stabilizerSkipReason = stabResult.skipReason
            debugInfo.queueDepth = speechQueue?.queueDepth ?? 0

            dropPending = dropPending || stabResult.dropPendingQueue

            guard stabResult.shouldSpeak, !speechSynthesisText(stabResult.text).isEmpty else {
                if stabResult.state == .spoken {
                    statsTracker.record(PipelineEvent(kind: .deduped, text: stabResult.text, speaker: parsed.speaker))
                } else if !stabResult.skipReason.isEmpty {
                    statsTracker.record(PipelineEvent(kind: .ocrJitter, text: stabResult.text,
                                                       detail: stabResult.skipReason))
                }
                continue
            }
            stabilizer.markSpoken(stabResult.normalized)
            t.synthStartTime = ProcessInfo.processInfo.systemUptime
            debugInfo.lastEnqueuedText = stabResult.text
            let assignment = voiceMapping.assignment(for: parsed.speaker)
            let item = SpeechItem(
                text: stabResult.text,
                normalized: stabResult.normalized,
                speaker: parsed.speaker,
                voiceAssignment: assignment,
                subtitleID: stabilizer.episodeID
            )
            readyItems.append(item)
            statsTracker.record(PipelineEvent(
                kind: .spoken,
                text: stabResult.text,
                speaker: parsed.speaker,
                captureToOCRMs: t.captureToOCRMs,
                ocrToSynthMs: t.ocrToSynthMs
            ))
        }
        if dropPending {
            speechQueue?.dropPending(reason: "episode replaced")
        }
        for item in readyItems {
            speechQueue?.enqueue(item)
        }
        debugInfo.queueDepth = speechQueue?.queueDepth ?? 0
        if !voiceMapping.unknownSpeakers.isEmpty {
            // Persist discovered speakers across launches (Unknown Characters).
            persistVoiceMappingOnly()
            objectWillChange.send()
        }
    }

    // MARK: - Settings updates

    var lastSavedLanguage: SubtitleLanguage?

    /// DEBUG: how many times the subtitle ROI was committed (one per gesture end).
    private(set) var subtitleRegionCommitCount: Int = 0

    /// Commit OCR subtitle region once (gesture end). Does **not** rebuild TTS/voices.
    func commitSubtitleRegion(_ region: SubtitleRegion) {
        settings.subtitleRegion = region
        settingsStore.save(settings)
        subtitleRegionCommitCount += 1
#if DEBUG
        print("[ROI] AppViewModel.commitSubtitleRegion #\(subtitleRegionCommitCount)")
#endif
    }

    func saveSettings() {
        let languageChanged = lastSavedLanguage != nil && lastSavedLanguage != settings.subtitleLanguage
        lastSavedLanguage = settings.subtitleLanguage
        settingsStore.save(settings)
        for stabilizer in subtitleStabilizers {
            stabilizer.settleMs = settings.settleMs
            stabilizer.cooldownMs = settings.cooldownMs
            stabilizer.textExpirySec = settings.textExpirySec
            stabilizer.stabilityCount = settings.stabilityCount
            stabilizer.requireCyrillic = (settings.subtitleLanguage == .russian)
        }
        applyAPIKeys()
        rebuildVoiceProviders()
        if languageChanged {
            Task { await reassignVoicesForCurrentLanguage() }
        }
    }

    // MARK: - Audio route

    private func updateRouteDescription() {
        let route = AVAudioSession.sharedInstance().currentRoute
        let outputs = route.outputs.map { $0.portName }.joined(separator: ", ")
        routeDescription = outputs.isEmpty ? L10n.t("No audio output") : outputs
    }

    /// Re-resolve strings that were baked at assignment time (status / route).
    /// Called when the in-app UI language changes (Bundle override already applied).
    func relocalizeUserFacingStrings() {
        if !isRunning {
            statusMessage = L10n.t("Ready")
        }
        updateRouteDescription()
    }
}
