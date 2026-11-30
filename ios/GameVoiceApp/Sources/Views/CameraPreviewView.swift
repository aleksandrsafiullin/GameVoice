import SwiftUI
import AVFoundation

// MARK: - Live camera preview (or black background in demo/simulator)

struct CameraPreviewView: UIViewRepresentable {
    @EnvironmentObject var vm: AppViewModel

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.backgroundColor = .black
        if !vm.settings.demoModeEnabled {
            vm.cameraService?.requestPermissionAndStart { granted in
                if granted, let layer = vm.cameraService?.previewLayer {
                    DispatchQueue.main.async { view.setPreviewLayer(layer) }
                }
            }
        }
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {}
}

final class CameraPreviewUIView: UIView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    func setPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer?.removeFromSuperlayer()
        previewLayer = layer
        layer.frame = bounds
        self.layer.insertSublayer(layer, at: 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}
