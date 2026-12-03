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
    var demoFrameSource: DemoFrameSource?
    // Debug pipeline info
    let debugInfo = DebugInfo()
    var ttsRegistry: TTSRegistry?
    var activeTTSProvider: (any TTSProvider)?
#if DEBUG
    /// True when launched with `-ScreenshotMode YES` (DEBUG only).
    let screenshotModeEnabled: Bool
    private var screenshotSimulation: ScreenshotSimulation?
#endif

    private var cancellables = Set<AnyCancellable>()
    private var frameTimer: Timer?

    init() {
        var loaded = SettingsStore().load()
        let uiTest = UITestMode.isEnabled
#if DEBUG
        let screenshot = ScreenshotMode.isEnabled
        self.screenshotModeEnabled = screenshot
        // UITestMode wins when both are set — idle main screen for hit-testing.
        if uiTest {
            UITestMode.applyLaunchOverrides(to: &loaded)
        } else if screenshot {
            ScreenshotMode.applyLaunchOverrides(to: &loaded)
        }
#else
        // Release: screenshot harness is compiled out; UITestMode still works for CI.
        if uiTest {
            UITestMode.applyLaunchOverrides(to: &loaded)
        }
#endif
        self.settings = loaded
        self.cache = AudioCache(maxBytes: loaded.cacheMaxMB * 1024 * 1024)
        self.stabilizer = SubtitleStabilizer(
            settleMs: loaded.settleMs,
            stabilityCount: loaded.stabilityCount,
            cooldownMs: loaded.cooldownMs,
            textExpirySec: loaded.textExpirySec,
            requireCyrillic: loaded.subtitleLanguage == .russian
        )
        self.ocrService = OCRService()
        // AdMob: use real provider only when NOT adFree (and never in screenshot/UITest mode).
        let isAdFreeNow = AdFreeEntitlement.shared.readAny()
#if DEBUG
        let hideAdsForScreenshot = screenshotModeEnabled || uiTest
#else
        let hideAdsForScreenshot = uiTest
#endif
#if canImport(GoogleMobileAds)
        if isAdFreeNow || hideAdsForScreenshot {
            self.adProvider = NoOpAdProvider()
        } else {
            let bannerID = Bundle.main.infoDictionary?["GAD_BANNER_AD_UNIT_ID"] as? String
                           ?? "ca-app-pub-3940256099942544/2934735716"
            self.adProvider = AdMobProvider(unitID: bannerID)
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
        // Initialize CameraService eagerly — after all stored properties are set,
        // so [weak self] is legal. Session not started yet; that happens in makeUIView.
        if !loaded.demoModeEnabled {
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
        } else {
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
        // Check selected language Vision support (candidate tags).
        if !ocrService.checkLanguageSupport(settings.subtitleLanguage) {
            let langCode = settings.subtitleLanguage.visionLanguage
            languageError = String(format: L10n.t("Vision OCR: %@ not supported on this device."), langCode)
            // Fall back to first supported language when possible.
            if let fallback = availableSubtitleLanguages.first {
                var next = settings
                next.subtitleLanguage = fallback
                settings = next
                settingsStore.save(settings)
                languageError = nil
            }
        }
        // Request ATT only if not ad-free (no ads = no tracking needed)
        if !adFree.isAdFree {
            Task { await ATTManager.shared.requestIfNeeded() }
        }
        // Restore ad-free from transaction history (also covers new device same Apple ID)
        Task { await adFree.restoreFromTransactionHistory() }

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

        // Build per-voice provider pool
        lastSavedLanguage = settings.subtitleLanguage
        rebuildVoiceProviders()

        // Demo frame source (non-camera path for Simulator/CI)
        if settings.demoModeEnabled {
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
        // CameraService is initialized synchronously in init() so the preview
        // layer is available as soon as the view appears.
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
        guard screenshotModeEnabled || settings.demoModeEnabled else { return nil }
        return ScreenshotMode.loadSceneImage()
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
        // Azure
        if let azure = registry.provider(for: .azureNeural) as? AzureNeuralTTSProvider {
            azure.subscriptionKey = try? keychain.get(.azureAPIKey)
            azure.region = settings.azureRegion
            azure.voiceName = settings.azureVoiceID
            azure.languageCode = settings.subtitleLanguage.azureLanguageCode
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
            Task { @MainActor in
                self?.statusMessage = String(format: L10n.t("TTS Error: %@"), error.localizedDescription)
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
            synthesize: { [weak self] item in
                // Resolve provider: use per-voice provider if available, else default
                let prov: (any TTSProvider)?
                if let assignment = item.voiceAssignment {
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
                    resolvedID = item.voiceAssignment?.voiceID ?? "default"
                }
                Task { @MainActor in self?.debugInfo.lastTTSVoiceID = resolvedID }
                // Cache key includes voice ID for per-character separation
                let voiceID = item.voiceAssignment?.voiceID ?? "default"
                if let cached = cache.get(provider: prov.info.id, voice: voiceID, text: item.text) {
                    return cached
                }
                do {
                    let data = try await prov.synthesize(text: item.text)
                    cache.set(provider: prov.info.id, voice: voiceID, text: item.text, data: data)
                    return data
                } catch {
                    // Cloud failure → Apple fallback so we never go mute.
                    guard prov.info.id != "apple" else { throw error }
                    let detail = error.localizedDescription
                    stats.record(PipelineEvent(kind: .error, text: item.text,
                                               detail: "TTS fallback to Apple: \(detail)"))
                    Task { @MainActor in
                        self?.statusMessage = String(format: L10n.t("TTS Error: %@"), detail)
                        self?.debugInfo.lastTTSVoiceID = appleFallback.selectedVoiceIdentifier ?? "apple-fallback"
                    }
                    let lang = String((item.voiceAssignment?.languageCode.isEmpty == false
                                       ? item.voiceAssignment!.languageCode
                                       : "en").prefix(2))
                    appleFallback.selectedVoice = appleFallback.bestVoice(language: lang)
                    let data = try await appleFallback.synthesize(text: item.text)
                    cache.set(provider: "apple", voice: "fallback:\(voiceID)", text: item.text, data: data)
                    return data
                }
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
        IdleTimerController.shared.updateSession(running: true)
        statusMessage = L10n.t("Capturing subtitles\u{2026}")
    }

    func stop() {
        frameTimer?.invalidate()
        frameTimer = nil
        speechQueue?.stop()
        speechQueue = nil
#if DEBUG
        screenshotSimulation?.stop()
#endif
        isRunning = false
        IdleTimerController.shared.updateSession(running: false)
        statusMessage = L10n.t("Stopped")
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
                    await MainActor.run { self.handleOCRResult(result, token: t) }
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

    func selectLens(_ kind: CameraLensKind) {
        guard availableLenses.contains(where: { $0.kind == kind }) else { return }
        // Reassign @Published settings so SwiftUI refreshes selected lens chrome.
        var next = settings
        next.selectedCameraLens = kind.rawValue
        settings = next
        settingsStore.save(settings)
        if let match = availableLenses.first(where: { $0.kind == kind }) {
            debugInfo.lensLabel = match.label
        }
        cameraService?.switchLens(kind) { [weak self] ok in
            guard let self else { return }
            if !ok {
                self.statusMessage = L10n.t("Lens unavailable")
            }
        }
    }

    var selectedLensKind: CameraLensKind {
        cameraService?.currentLens
            ?? CameraLensKind(rawValue: settings.selectedCameraLens)
            ?? .wide
    }

    private func processDemoFrame() {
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
                    self.handleOCRResult(result, token: t)
                }
            }
        }
    }

    private func handleOCRResult(_ result: OCRResult?, token: LatencyToken) {
        debugInfo.framesOCRd += 1

        guard let result else {
            debugInfo.lastOCRText = "<empty>"
            debugInfo.lastOCRConfidence = 0
            debugInfo.lastOCRObservationCount = 0
            statsTracker.record(PipelineEvent(kind: .ocrEmpty, text: "", detail: "OCR empty"))
            stabilizer.clear()
            return
        }

        debugInfo.lastOCRObservationCount = result.observationCount
        guard !result.text.isEmpty else {
            debugInfo.lastOCRText = "<empty obs=\(result.observationCount)>"
            debugInfo.lastOCRConfidence = 0
            statsTracker.record(PipelineEvent(kind: .ocrEmpty, text: "", detail: "OCR empty"))
            stabilizer.clear()
            return
        }

        debugInfo.lastOCRText = result.text
        debugInfo.lastOCRConfidence = result.confidence

        // Split multi-line OCR: drop garbage HUD lines, parse each speaker line separately.
        let lines = parseSubtitleLines(result.text, requireCyrillic: stabilizer.requireCyrillic)
        guard !lines.isEmpty else {
            debugInfo.lastParsedSpeaker = nil
            debugInfo.lastParsedText = "<all garbage>"
            stabilizer.clear()
            return
        }

        var t = token
        for parsed in lines {
            debugInfo.lastParsedSpeaker = parsed.speaker
            debugInfo.lastParsedText = parsed.text

            let stabResult = stabilizer.update(rawText: parsed.text)
            debugInfo.stabilizerState = stabResult.state
            debugInfo.stabilizerSkipReason = stabResult.skipReason
            debugInfo.queueDepth = speechQueue?.queueDepth ?? 0

            // Unrelated subtitle: drop waiting items only — never cut in-flight speech.
            if stabResult.dropPendingQueue {
                speechQueue?.dropPending(reason: "episode replaced")
            }

            guard stabResult.shouldSpeak else {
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
                voiceAssignment: assignment
            )
            speechQueue?.enqueue(item)
            debugInfo.queueDepth = speechQueue?.queueDepth ?? 0
            statsTracker.record(PipelineEvent(
                kind: .spoken,
                text: stabResult.text,
                speaker: parsed.speaker,
                captureToOCRMs: t.captureToOCRMs,
                ocrToSynthMs: t.ocrToSynthMs
            ))
        }
        if !voiceMapping.unknownSpeakers.isEmpty {
            // Persist discovered speakers across launches (Unknown Characters).
            persistVoiceMappingOnly()
            objectWillChange.send()
        }
    }

    // MARK: - Settings updates

    private var lastSavedLanguage: SubtitleLanguage?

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
        stabilizer.settleMs = settings.settleMs
        stabilizer.cooldownMs = settings.cooldownMs
        stabilizer.textExpirySec = settings.textExpirySec
        stabilizer.stabilityCount = settings.stabilityCount
        stabilizer.requireCyrillic = (settings.subtitleLanguage == .russian)
        activeTTSProvider = ttsRegistry?.provider(for: settings.selectedProviderID)
        applyAPIKeys()
        rebuildVoiceProviders()
        if languageChanged {
            Task { await reassignVoicesForCurrentLanguage() }
        }
    }

    func saveAPIKey(_ value: String, for key: KeychainKey) {
        try? keychain.set(value, for: key)
        applyAPIKeys()
        rebuildVoiceProviders()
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
