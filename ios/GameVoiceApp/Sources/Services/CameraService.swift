import Foundation
import AVFoundation
import CoreVideo
import UIKit
import os

private let log = Logger(subsystem: "com.gamevoice", category: "camera")

/// Outcome of starting the capture pipeline — keep auth failures distinct from
/// session/configuration failures so the UI never labels a live preview as "denied".
enum CameraStartOutcome: Equatable {
    case started
    case permissionDenied
    case failed
}

/// Pure status-line mapping (unit-tested). Keys match Localizable.strings.
enum CameraStatusMessage {
    static func localizationKey(
        for outcome: CameraStartOutcome,
        accessDenied: Bool
    ) -> String? {
        switch outcome {
        case .started:
            return nil
        case .permissionDenied:
            return "Camera access denied"
        case .failed:
            return accessDenied ? "Camera access denied" : "Camera failed to start"
        }
    }
}

// MARK: - Camera capture service

final class CameraService: NSObject {
    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var captureDevice: AVCaptureDevice?
    private let sessionQueue = DispatchQueue(label: "com.gamevoice.camera", qos: .userInitiated)

    // Set by callers to receive the preview layer once the session is running.
    var onPreviewLayerReady: ((AVCaptureVideoPreviewLayer) -> Void)?
    private(set) var previewLayer: AVCaptureVideoPreviewLayer?
    private var isSessionRunning = false

    // iOS 17+ rotation sync for preview + capture
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservations: [NSKeyValueObservation] = []

    // Last delivered frame metadata (for debug overlay / ROI diagnostics)
    private(set) var lastBufferWidth: Int = 0
    private(set) var lastBufferHeight: Int = 0
    /// iOS 17+ connection.videoRotationAngle; -1 when unavailable.
    private(set) var lastVideoRotationAngle: Double = -1
    /// Legacy AVCaptureVideoOrientation.rawValue; -1 when unavailable / unused.
    private(set) var lastVideoOrientationRaw: Int = -1
    /// True if this code path assigns rotation/orientation on the connection.
    private(set) var connectionRotationExplicitlySet: Bool = false
    /// Orientation for VNImageRequestHandler (raw sensor buffer + interface mapping).
    private(set) var bufferOrientation: CGImagePropertyOrientation = .right
    /// Orientation for `OCRService.visionROI` (sensor → oriented-image mapping).
    private(set) var roiOrientation: CGImagePropertyOrientation = .right
    /// Cached interface orientation (written on main, read from session queue).
    private var cachedInterfaceOrientation: UIInterfaceOrientation = .portrait
    /// Recommended horizon-level capture angle from RotationCoordinator (even when capture stays raw).
    private var cachedRecommendedCaptureAngle: Double = 90
    /// Back-compat alias used by AppViewModel / debug overlay.
    var visionOrientation: CGImagePropertyOrientation { bufferOrientation }
    /// Currently selected back-camera lens (wide by default).
    private(set) var currentLens: CameraLensKind = .wide
    /// RotationCoordinator's recommended capture angle (sensor→UI), even when capture stays raw.
    var recommendedCaptureAngle: Double { cachedRecommendedCaptureAngle }
    private var videoInput: AVCaptureDeviceInput?

    override init() {
        super.init()
        log.debug("CameraService init")
    }

    // MARK: - Permission + start

    func requestPermissionAndStart(completion: @escaping (CameraStartOutcome) -> Void) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        log.info("Camera auth status: \(status.rawValue)")
        switch status {
        case .authorized:
            startSession(completion: completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                log.info("Camera permission response: \(granted)")
                if granted { self?.startSession(completion: completion) }
                else { DispatchQueue.main.async { completion(.permissionDenied) } }
            }
        case .denied, .restricted:
            log.warning("Camera permission denied/restricted")
            DispatchQueue.main.async { completion(.permissionDenied) }
        @unknown default:
            DispatchQueue.main.async { completion(.failed) }
        }
    }

    /// True only when the system has granted camera access (not a session error).
    static func isVideoAccessDenied() -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: return true
        default: return false
        }
    }

    private func startSession(completion: @escaping (CameraStartOutcome) -> Void) {
        // Prefer reporting success if a live session / preview already exists.
        if isSessionRunning, captureSession?.isRunning == true {
            log.debug("Session already running — skipping start")
            DispatchQueue.main.async { completion(.started) }
            return
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.buildAndStartSession(completion: completion)
        }
    }

    private func buildAndStartSession(completion: @escaping (CameraStartOutcome) -> Void) {
        let session = AVCaptureSession()
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080

        let preferredType = CameraLensCatalog.deviceType(for: currentLens)
        guard let device = AVCaptureDevice.default(preferredType, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        else {
            log.error("No back camera found for lens=\(self.currentLens.rawValue)")
            session.commitConfiguration()
            DispatchQueue.main.async { completion(.failed) }
            return
        }
        guard let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            log.error("Cannot create/add camera input")
            session.commitConfiguration()
            DispatchQueue.main.async { completion(.failed) }
            return
        }
        session.addInput(input)
        self.videoInput = input
        self.captureDevice = device
        if let kind = CameraLensCatalog.kind(for: device.deviceType) {
            self.currentLens = kind
        }
        log.info("Camera input added: \(device.localizedName) lens=\(self.currentLens.rawValue)")

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: sessionQueue)
        guard session.canAddOutput(output) else {
            log.error("Cannot add video data output")
            session.commitConfiguration()
            DispatchQueue.main.async { completion(.failed) }
            return
        }
        session.addOutput(output)
        session.commitConfiguration()

        self.captureSession = session
        self.videoOutput = output

        // Create the preview layer on the main thread, then wire RotationCoordinator
        // so preview + capture follow interface orientation.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            self.previewLayer = preview
            self.installRotationCoordinator(device: device, preview: preview, output: output)
            self.onPreviewLayerReady?(preview)
            log.info("Preview layer created; rotation sync installed")
        }

        session.startRunning()
        let running = session.isRunning
        isSessionRunning = running
        log.info("Capture session startRunning called; isRunning=\(running)")

        DispatchQueue.main.async {
            completion(running ? .started : .failed)
        }
    }

    /// Sync preview + video-data connections to the interface orientation via RotationCoordinator.
    private func installRotationCoordinator(
        device: AVCaptureDevice,
        preview: AVCaptureVideoPreviewLayer,
        output: AVCaptureVideoDataOutput
    ) {
        rotationObservations.forEach { $0.invalidate() }
        rotationObservations.removeAll()

        if #available(iOS 17.0, *) {
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            rotationCoordinator = coordinator
            applyRotation(
                previewAngle: coordinator.videoRotationAngleForHorizonLevelPreview,
                captureAngle: coordinator.videoRotationAngleForHorizonLevelCapture,
                preview: preview,
                output: output
            )
            let previewObs = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] coord, _ in
                guard let self else { return }
                self.applyRotation(
                    previewAngle: coord.videoRotationAngleForHorizonLevelPreview,
                    captureAngle: coord.videoRotationAngleForHorizonLevelCapture,
                    preview: preview,
                    output: output
                )
            }
            let captureObs = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] coord, _ in
                guard let self else { return }
                self.applyRotation(
                    previewAngle: coord.videoRotationAngleForHorizonLevelPreview,
                    captureAngle: coord.videoRotationAngleForHorizonLevelCapture,
                    preview: preview,
                    output: output
                )
            }
            rotationObservations = [previewObs, captureObs]
        } else {
            // Pre-iOS 17: keep capture at landscape/sensor; only preview follows UI.
            if let connection = output.connection(with: .video),
               connection.isVideoOrientationSupported {
                connection.videoOrientation = .landscapeRight
                connectionRotationExplicitlySet = false
            }
            if let pconn = preview.connection, pconn.isVideoOrientationSupported {
                pconn.videoOrientation = .portrait
            }
            cachedInterfaceOrientation = Self.currentInterfaceOrientation()
            applyCachedVisionOrientation()
        }
    }

    @available(iOS 17.0, *)
    private func applyRotation(
        previewAngle: CGFloat,
        captureAngle: CGFloat,
        preview: AVCaptureVideoPreviewLayer,
        output: AVCaptureVideoDataOutput
    ) {
        // Preview follows the interface so the layer stays upright.
        if let pconn = preview.connection, pconn.isVideoRotationAngleSupported(previewAngle) {
            pconn.videoRotationAngle = previewAngle
        }
        // Capture buffers stay raw (sensor landscape). Vision orientation is
        // derived from the coordinator's *recommended* capture angle — that
        // angle is the physical sensor→UI mapping and avoids the classic
        // UIInterfaceOrientation landscapeLeft/Right swap bug.
        if let conn = output.connection(with: .video) {
            if conn.isVideoRotationAngleSupported(0) {
                conn.videoRotationAngle = 0
            }
            connectionRotationExplicitlySet = false
            lastVideoRotationAngle = Double(conn.videoRotationAngle)
        }
        cachedRecommendedCaptureAngle = Double(captureAngle)
        cachedInterfaceOrientation = Self.currentInterfaceOrientation()
        let mapped = Self.roiOrientation(forVideoRotationAngle: Double(captureAngle))
        bufferOrientation = mapped
        roiOrientation = mapped
        log.info("Rotation applied preview=\(previewAngle) recommendedCapture=\(captureAngle) captureRaw=0 buffer=\(self.bufferOrientation.rawValue) iface=\(self.cachedInterfaceOrientation.rawValue)")
    }

    /// Re-read RotationCoordinator angles and apply. Call on every orientation /
    /// layout pass so portrait→landscape→portrait restores a live preview /
    /// Vision mapping without restarting the session.
    func refreshOrientation() {
        cachedInterfaceOrientation = Self.currentInterfaceOrientation()
        guard let preview = previewLayer, let output = videoOutput else {
            applyCachedVisionOrientation()
            return
        }
        if #available(iOS 17.0, *) {
            if let coordinator = rotationCoordinator {
                applyRotation(
                    previewAngle: coordinator.videoRotationAngleForHorizonLevelPreview,
                    captureAngle: coordinator.videoRotationAngleForHorizonLevelCapture,
                    preview: preview,
                    output: output
                )
            } else if let device = captureDevice {
                installRotationCoordinator(device: device, preview: preview, output: output)
            } else {
                applyCachedVisionOrientation()
            }
        } else {
            applyCachedVisionOrientation()
        }
    }

    /// Fallback when RotationCoordinator is unavailable (pre-iOS 17 / no preview).
    func applyCachedVisionOrientation() {
        let mapped = Self.sensorVisionOrientation(for: cachedInterfaceOrientation)
        bufferOrientation = mapped
        roiOrientation = mapped
    }

    static func currentInterfaceOrientation() -> UIInterfaceOrientation {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let orient = scenes.first(where: { $0.activationState == .foregroundActive })?.interfaceOrientation {
            return orient
        }
        return scenes.first?.interfaceOrientation ?? .portrait
    }

    static func currentDeviceOrientation() -> UIDeviceOrientation {
        UIDevice.current.orientation
    }

    /// Sensor→oriented ROI mapping from the *recommended* horizon-level capture angle.
    /// 90° ≈ portrait (.right), 0° ≈ landscape home-right / interface `.landscapeRight` (.up),
    /// 180° ≈ landscape home-left / interface `.landscapeLeft` (.down).
    static func roiOrientation(forVideoRotationAngle angle: Double) -> CGImagePropertyOrientation {
        let normalized = ((Int(angle.rounded()) % 360) + 360) % 360
        switch normalized {
        case 90:  return .right
        case 270: return .left
        case 180: return .down
        case 0:   return .up
        default:  return .right
        }
    }

    /// Map interface orientation → Vision orientation for a raw back-camera buffer.
    /// Note: UIInterfaceOrientation.landscapeRight = home/USB on the RIGHT → `.up`.
    /// landscapeLeft (home on LEFT) → `.down`. These names are the inverse of UIDeviceOrientation.
    static func sensorVisionOrientation(for interface: UIInterfaceOrientation) -> CGImagePropertyOrientation {
        switch interface {
        case .landscapeRight: return .up
        case .landscapeLeft:  return .down
        case .portraitUpsideDown: return .left
        case .portrait, .unknown: return .right
        @unknown default: return .right
        }
    }

    /// Switch back-camera lens without tearing down the capture session / OCR pipeline.
    func switchLens(_ kind: CameraLensKind, completion: ((Bool) -> Void)? = nil) {
        currentLens = kind
        sessionQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            guard let session = self.captureSession else {
                // Session not started yet — preferred lens is already set for buildAndStartSession.
                DispatchQueue.main.async { completion?(true) }
                return
            }
            let type = CameraLensCatalog.deviceType(for: kind)
            guard let device = AVCaptureDevice.default(type, for: .video, position: .back) else {
                log.error("Lens unavailable: \(kind.rawValue)")
                DispatchQueue.main.async { completion?(false) }
                return
            }
            guard let newInput = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            session.beginConfiguration()
            if let old = self.videoInput {
                session.removeInput(old)
            }
            guard session.canAddInput(newInput) else {
                if let old = self.videoInput { session.addInput(old) }
                session.commitConfiguration()
                DispatchQueue.main.async { completion?(false) }
                return
            }
            session.addInput(newInput)
            self.videoInput = newInput
            self.captureDevice = device
            self.currentLens = kind
            session.commitConfiguration()
            log.info("Switched lens → \(kind.rawValue) (\(device.localizedName))")
            DispatchQueue.main.async {
                if let preview = self.previewLayer, let output = self.videoOutput {
                    self.installRotationCoordinator(device: device, preview: preview, output: output)
                }
                completion?(true)
            }
        }
    }

    func setPreferredLens(_ kind: CameraLensKind) {
        currentLens = kind
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.isSessionRunning else { return }
            self.rotationObservations.forEach { $0.invalidate() }
            self.rotationObservations.removeAll()
            self.rotationCoordinator = nil
            self.captureSession?.stopRunning()
            self.isSessionRunning = false
            log.info("Capture session stopped")
        }
    }

    // MARK: - Frame request (pull model — one frame per OCR tick)

    private var pendingCallback: ((CVPixelBuffer?) -> Void)?
    private var firstFrameLogged = false

    func requestFrame(callback: @escaping (CVPixelBuffer?) -> Void) {
        sessionQueue.async { [weak self] in
            self?.pendingCallback = callback
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let callback = pendingCallback else { return }
        pendingCallback = nil
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            callback(nil)
            return
        }
        lastBufferWidth = CVPixelBufferGetWidth(pixelBuffer)
        lastBufferHeight = CVPixelBufferGetHeight(pixelBuffer)
        if #available(iOS 17.0, *) {
            lastVideoRotationAngle = connection.videoRotationAngle
            lastVideoOrientationRaw = -1
        } else {
            lastVideoRotationAngle = -1
            lastVideoOrientationRaw = connection.videoOrientation.rawValue
        }
        // Prefer coordinator-recommended angle (cached on main); fall back to interface map.
        let mapped = Self.roiOrientation(forVideoRotationAngle: cachedRecommendedCaptureAngle)
        bufferOrientation = mapped
        roiOrientation = mapped
        if !firstFrameLogged {
            log.info("First frame \(self.lastBufferWidth)x\(self.lastBufferHeight) rotAngle=\(self.lastVideoRotationAngle) recommended=\(self.cachedRecommendedCaptureAngle) iface=\(self.cachedInterfaceOrientation.rawValue) buffer=\(self.bufferOrientation.rawValue)")
            firstFrameLogged = true
        }
        callback(pixelBuffer)
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didDrop sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        // Expected with alwaysDiscardsLateVideoFrames = true; not an error
    }
}
