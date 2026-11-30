import Foundation
import AVFoundation
import CoreVideo
import os

private let log = Logger(subsystem: "com.gamevoice", category: "camera")

// MARK: - Camera capture service

final class CameraService: NSObject {
    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private let sessionQueue = DispatchQueue(label: "com.gamevoice.camera", qos: .userInitiated)

    // Set by callers to receive the preview layer once the session is running.
    var onPreviewLayerReady: ((AVCaptureVideoPreviewLayer) -> Void)?
    private(set) var previewLayer: AVCaptureVideoPreviewLayer?
    private var isSessionRunning = false

    // Last delivered frame metadata (for debug overlay / ROI diagnostics)
    private(set) var lastBufferWidth: Int = 0
    private(set) var lastBufferHeight: Int = 0
    /// iOS 17+ connection.videoRotationAngle; -1 when unavailable.
    private(set) var lastVideoRotationAngle: Double = -1
    /// Legacy AVCaptureVideoOrientation.rawValue; -1 when unavailable / unused.
    private(set) var lastVideoOrientationRaw: Int = -1
    /// True if this code path ever assigns rotation/orientation on the connection.
    private(set) var connectionRotationExplicitlySet: Bool = false

    override init() {
        super.init()
        log.debug("CameraService init")
    }

    // MARK: - Permission + start

    func requestPermissionAndStart(completion: @escaping (Bool) -> Void) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        log.info("Camera auth status: \(status.rawValue)")
        switch status {
        case .authorized:
            startSession(completion: completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                log.info("Camera permission response: \(granted)")
                if granted { self?.startSession(completion: completion) }
                else { completion(false) }
            }
        case .denied, .restricted:
            log.warning("Camera permission denied/restricted")
            completion(false)
        @unknown default:
            completion(false)
        }
    }

    private func startSession(completion: @escaping (Bool) -> Void) {
        guard !isSessionRunning else {
            log.debug("Session already running — skipping start")
            completion(true)
            return
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.buildAndStartSession(completion: completion)
        }
    }

    private func buildAndStartSession(completion: @escaping (Bool) -> Void) {
        let session = AVCaptureSession()
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080

        // Video input — back wide-angle, video-only (no audio input added)
        guard let device = AVCaptureDevice.default(
            .builtInWideAngleCamera, for: .video, position: .back
        ) else {
            log.error("No back wide-angle camera found")
            session.commitConfiguration()
            DispatchQueue.main.async { completion(false) }
            return
        }
        guard let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            log.error("Cannot create/add camera input")
            session.commitConfiguration()
            DispatchQueue.main.async { completion(false) }
            return
        }
        session.addInput(input)
        log.info("Camera input added: \(device.localizedName)")

        // Video data output — frames delivered on sessionQueue
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: sessionQueue)
        guard session.canAddOutput(output) else {
            log.error("Cannot add video data output")
            session.commitConfiguration()
            DispatchQueue.main.async { completion(false) }
            return
        }
        session.addOutput(output)
        // Do NOT set videoRotationAngle / videoOrientation on the connection —
        // the production path assumes the raw landscape buffer + Vision .right.
        if let connection = output.connection(with: .video) {
            connectionRotationExplicitlySet = false
            if #available(iOS 17.0, *) {
                log.info("videoRotationAngle=\(connection.videoRotationAngle) (not modified)")
            } else {
                log.info("videoOrientation=\(connection.videoOrientation.rawValue) (not modified)")
            }
        }
        session.commitConfiguration()

        self.captureSession = session
        self.videoOutput = output

        // Create the preview layer on the main thread before starting
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            self.previewLayer = preview
            self.onPreviewLayerReady?(preview)
            log.info("Preview layer created and published")
        }

        session.startRunning()
        isSessionRunning = true
        log.info("Capture session startRunning called; isRunning=\(session.isRunning)")

        DispatchQueue.main.async { completion(session.isRunning) }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.isSessionRunning else { return }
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
        if !firstFrameLogged {
            log.info("First frame \(self.lastBufferWidth)x\(self.lastBufferHeight) rotAngle=\(self.lastVideoRotationAngle) orient=\(self.lastVideoOrientationRaw) rotationSet=\(self.connectionRotationExplicitlySet)")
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
