import AVFoundation
import GameVoiceCore

enum CameraReadiness: Equatable {
    case waiting, authorized, starting, ready, denied, restricted, failed
}

/// Preserve all installed choices, but prefer a reading voice to e.g. the
/// built-in sound effects that come first alphabetically in some locales.
enum SetupVoiceOrder {
    static func ranked(_ voices: [CatalogVoice], language: String) -> [CatalogVoice] {
        let novelty = Set(AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.voiceTraits.contains(.isNoveltyVoice) }.map(\.identifier))
        let systemID = AVSpeechSynthesisVoice(language: language)?.identifier
        func priority(_ voice: CatalogVoice) -> (Int, Int, Int, Int) {
            (novelty.contains(voice.identifier) ? 0 : 1, voice.languageCode == language ? 1 : 0,
             voice.qualityRank, voice.identifier == systemID ? 1 : 0)
        }
        return voices.sorted { priority($0) > priority($1) }
    }
}

extension AppViewModel {
    /// Permission is a live prerequisite, independent of the saved progress.
    var visibleStep: RecognitionSetupStep {
        let step = settings.setupStep
        return step.needsCamera && cameraState != .ready ? .camera : step
    }

    func setSetupStep(_ step: RecognitionSetupStep) {
        settings.setupStep = step
        settingsStore.save(settings)
    }

    /// Repeat the wizard with the existing choices as starting points.
    /// Persist the step before stopping so a relaunch won't auto-start OCR.
    func restartSetup() {
        guard settings.setupStep == .complete, !isSwitchingLens else { return }
        setSetupStep(.interfaceLanguage)
        stop()
        lastSubtitle = ""
        leaveCamera()
    }

    private func leaveCamera() {
        cameraService?.stop()
        cameraPreviewLayer = nil
        cameraState = cameraState == .ready || cameraState == .authorized ? .authorized : .waiting
    }

    func chooseSubtitleLanguage(_ language: SubtitleLanguage) {
        guard settings.setupStep == .subtitleLanguage,
              availableSubtitleLanguages.contains(language) else { return }
        settings.subtitleLanguage = language
        settings.voiceLanguageNote = nil
        if settings.subtitleRegion == .defaultRegion {
            settings.subtitleRegion = .centered
        }
        setSetupStep(.camera)
        refreshCamera()
    }

    func previousSetupStep() {
        guard cameraState != .starting, !isSwitchingLens else { return }
        switch visibleStep {
        case .interfaceLanguage, .complete:
            break
        case .subtitleLanguage:
            setSetupStep(.interfaceLanguage)
        case .camera, .region:
            guard settings.setupStep != .complete else { return }
            leaveCamera()
            setSetupStep(.subtitleLanguage)
        case .voice:
            setSetupStep(.region)
        }
    }

    /// Called on launch, returning from iOS Settings, or explicitly from the
    /// camera page. Never trigger a system prompt just because a view appeared.
    func refreshCamera(requestAccess: Bool = false) {
        guard settings.setupStep.needsCamera, cameraState != .starting else { return }
        if usesDemoFrames {
#if DEBUG
            if cameraState == .authorized && !requestAccess { return }
            guard let scenario = UITestMode.setupScenario else {
                if requestAccess { cameraDidStart(.started) }
                return
            }
            if requestAccess || scenario == "resume" {
                let image = UITestMode.setupFrame(language: settings.subtitleLanguage)
                setupTestImage = image
                if let data = image.pngData() {
                    demoFrameSource = DemoFrameSource(frames: [DemoFrame(imageName: "setup", imageData: data)])
                }
                cameraDidStart(scenario == "denied" ? .permissionDenied : .started)
            }
#endif
            return
        }

        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized {
            // Show step 3 even if access was granted on an earlier run. A
            // live return from Settings after a denial can proceed directly.
            if settings.setupStep == .camera, !requestAccess,
               cameraState == .waiting || cameraState == .authorized {
                cameraState = .authorized
                return
            }
        } else {
            if isRunning {
                stop()
                pendingAutomaticStart = true
            }
            if cameraState == .ready {
                cameraService?.stop()
                cameraPreviewLayer = nil
            }
            switch status {
            case .denied: cameraState = .denied
            case .restricted: cameraState = .restricted
            default: cameraState = .waiting
            }
            guard status == .notDetermined, requestAccess else { return }
        }
        guard cameraState != .ready, let cameraService else { return }
        cameraState = .starting
        cameraService.requestPermissionAndStart { [weak self] result in
            // All CameraService completions are delivered on the main queue.
            self?.cameraDidStart(result)
        }
    }

    private func cameraDidStart(_ result: CameraStartOutcome) {
        switch result {
        case .permissionDenied:
            cameraState = AVCaptureDevice.authorizationStatus(for: .video) == .restricted ? .restricted : .denied
        case .failed:
            cameraState = CameraService.isVideoAccessDenied() ? .denied : .failed
        case .started:
            syncCameraLenses()
            cameraState = .ready
            if settings.setupStep == .camera { setSetupStep(.region) }
            startIfReady()
        }
    }

    /// Either the camera or speech setup can finish first.
    func startIfReady() {
        if pendingAutomaticStart && speechReady && cameraState == .ready { start() }
    }

    /// Settings and character assignments must be final before start() snapshots
    /// the per-voice providers. Nothing earlier in the wizard marks it complete.
    func finishSetup(voice: CatalogVoice, availableVoices: [CatalogVoice]) -> Bool {
        guard visibleStep == .voice, speechReady, availableVoices.contains(voice) else { return false }
        if !usesDemoFrames && AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
            refreshCamera()
            return false
        }

        if voice.providerID == TTSProviderID.apple.rawValue {
            guard VoiceCatalogSort.matchesLanguage(voice.languageCode, settings.subtitleLanguage.avSpeechLanguage),
                  AVSpeechSynthesisVoice(identifier: voice.identifier) != nil else { return false }
            selectTTSProvider(.apple)
            let assignments = VoiceLanguageReassigner.reassign(
                mapping: voiceMapping,
                voicesByProvider: ["apple": availableVoices.filter { $0.providerID == "apple" }],
                wantedLanguage: settings.subtitleLanguage.avSpeechLanguage
            )
            voiceMapping.replaceActiveSlice(ProviderVoiceSlice(
                narrator: VoiceAssignment(from: voice, label: "Narrator"), table: assignments.table
            ))
        } else {
            // Existing users may explicitly retain their configured cloud voice.
            guard voice.providerID == settings.selectedProviderID.rawValue,
                  voice.identifier == voiceMapping.narrator.voiceID else { return false }
        }
        lastSavedLanguage = settings.subtitleLanguage
        applyAPIKeys()
        saveVoiceMapping()
        setSetupStep(.complete)
        start()
        return isRunning
    }
}
