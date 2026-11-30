import SwiftUI
import AVFoundation

// MARK: - Live camera preview (or black background in demo/simulator)
// CameraService must already be initialized in AppViewModel when this view appears.
// The preview layer is published via AppViewModel.cameraPreviewLayer and applied
// in updateUIView, which SwiftUI calls whenever observed state changes.

struct CameraPreviewView: UIViewRepresentable {
    @EnvironmentObject var vm: AppViewModel

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.backgroundColor = .black
        guard !vm.settings.demoModeEnabled, let camera = vm.cameraService else { return view }
        // Start permission + session; preview layer arrives via onPreviewLayerReady → vm.cameraPreviewLayer
        camera.requestPermissionAndStart { granted in
            if !granted {
                DispatchQueue.main.async { vm.statusMessage = String(localized: "Camera access denied") }
            }
        }
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        // Called by SwiftUI whenever vm.cameraPreviewLayer (or other @Published props) change.
        // Safe to call multiple times — setPreviewLayer is idempotent.
        if let layer = vm.cameraPreviewLayer {
            uiView.setPreviewLayer(layer)
        }
    }
}

// MARK: - UIView that hosts the AVCaptureVideoPreviewLayer

final class CameraPreviewUIView: UIView {
    private var currentPreviewLayer: AVCaptureVideoPreviewLayer?

    /// Idempotent: a no-op if the same layer instance is passed again.
    func setPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        guard layer !== currentPreviewLayer else { return }
        currentPreviewLayer?.removeFromSuperlayer()
        currentPreviewLayer = layer
        layer.frame = bounds
        self.layer.insertSublayer(layer, at: 0)
        // Force immediate layout so the frame is correct before the next draw.
        layer.frame = self.layer.bounds
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        currentPreviewLayer?.frame = bounds
    }
}
