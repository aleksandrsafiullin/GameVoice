import Foundation
import AVFoundation
import CoreVideo

// MARK: - Camera capture service

final class CameraService: NSObject {
    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var frameCallback: ((CVPixelBuffer) -> Void)?
    private let sessionQueue = DispatchQueue(label: "com.gamevoice.camera", qos: .userInitiated)

    var previewLayer: AVCaptureVideoPreviewLayer?

    override init() {
        super.init()
    }

    // MARK: - Setup

    func requestPermissionAndStart(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            start(completion: completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted { self?.start(completion: completion) }
                else { completion(false) }
            }
        default:
            completion(false)
        }
    }

    private func start(completion: @escaping (Bool) -> Void) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let session = AVCaptureSession()
            session.sessionPreset = .hd1920x1080

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            session.addInput(input)

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: self.sessionQueue)
            guard session.canAddOutput(output) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            session.addOutput(output)

            self.captureSession = session
            self.videoOutput = output

            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            self.previewLayer = preview

            session.startRunning()
            DispatchQueue.main.async { completion(true) }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            self?.captureSession?.stopRunning()
        }
    }

    // MARK: - Frame request

    private var pendingCallback: ((CVPixelBuffer?) -> Void)?

    func requestFrame(callback: @escaping (CVPixelBuffer?) -> Void) {
        // Store one callback; deliver next arriving frame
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
        callback(pixelBuffer)
    }
}
