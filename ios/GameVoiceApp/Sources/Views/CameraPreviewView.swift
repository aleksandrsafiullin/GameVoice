import SwiftUI
import AVFoundation
import UIKit

// MARK: - Live camera preview (or black background in demo/simulator)
// CameraService must already be initialized in AppViewModel when this view appears.
// The preview layer is published via AppViewModel.cameraPreviewLayer and applied
// in updateUIView, which SwiftUI calls whenever observed state changes.

/// Isolates the camera representable from sibling overlay @State so ROI draft
/// updates do not recreate the preview UIView / AVCapture layer.
struct CameraPreviewContainer: View {
    var body: some View {
        CameraPreviewView()
    }
}

struct CameraPreviewView: UIViewRepresentable {
    @EnvironmentObject var vm: AppViewModel

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.backgroundColor = .black
        view.onNeedsRotationRefresh = { [weak vm] in
            vm?.cameraService?.refreshOrientation()
        }
#if DEBUG
        if vm.screenshotModeEnabled || vm.settings.demoModeEnabled {
            view.setDemoImage(vm.screenshotBackgroundImage)
            return view
        }
#else
        if vm.settings.demoModeEnabled {
            return view
        }
#endif
        guard let camera = vm.cameraService else { return view }
        camera.requestPermissionAndStart { outcome in
            DispatchQueue.main.async {
                if let key = CameraStatusMessage.localizationKey(
                    for: outcome,
                    accessDenied: CameraService.isVideoAccessDenied()
                ) {
                    vm.statusMessage = L10n.t(key)
                }
            }
        }
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        uiView.onNeedsRotationRefresh = { [weak vm] in
            vm?.cameraService?.refreshOrientation()
        }
#if DEBUG
        if vm.screenshotModeEnabled || vm.settings.demoModeEnabled {
            uiView.setDemoImage(vm.screenshotBackgroundImage)
            return
        }
#endif
        if let layer = vm.cameraPreviewLayer {
            // Always sync frame/rotation — even when the layer instance is unchanged
            // (orientation round-trips must resize the layer every layout pass).
            uiView.setPreviewLayer(layer)
        }
        uiView.syncPreviewLayout()
        vm.cameraService?.refreshOrientation()
    }
}

// MARK: - UIView that hosts the AVCaptureVideoPreviewLayer

final class CameraPreviewUIView: UIView {
    private var currentPreviewLayer: AVCaptureVideoPreviewLayer?
    private var demoImageView: UIImageView?
    private var orientationObserver: NSObjectProtocol?
    var onNeedsRotationRefresh: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        backgroundColor = .black
        clipsToBounds = true
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncPreviewLayout()
            self?.onNeedsRotationRefresh?()
        }
    }

    /// Show a still “camera” frame for demo / App Store screenshot mode.
    func setDemoImage(_ image: UIImage?) {
        currentPreviewLayer?.removeFromSuperlayer()
        currentPreviewLayer = nil
        if demoImageView == nil {
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.accessibilityIdentifier = "screenshot-scene"
            addSubview(iv)
            demoImageView = iv
        }
        demoImageView?.image = image
        demoImageView?.frame = bounds
        demoImageView?.isHidden = image == nil
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let orientationObserver {
            NotificationCenter.default.removeObserver(orientationObserver)
        }
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
    }

    /// Attach (or re-attach) the preview layer and force a layout sync.
    /// Not idempotent on purpose: calling again refreshes `frame` after rotation.
    func setPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        if layer !== currentPreviewLayer {
            currentPreviewLayer?.removeFromSuperlayer()
            currentPreviewLayer = layer
            layer.videoGravity = .resizeAspectFill
            self.layer.insertSublayer(layer, at: 0)
        }
        syncPreviewLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        demoImageView?.frame = bounds
        syncPreviewLayout()
        onNeedsRotationRefresh?()
    }

    /// Resize preview layer to current bounds without implicit CA animations.
    /// Safe to call on every orientation / SwiftUI update pass.
    func syncPreviewLayout() {
        // Clear any leftover affine transform from rotation animations.
        transform = .identity
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        demoImageView?.transform = .identity
        demoImageView?.frame = bounds
        guard let preview = currentPreviewLayer else { return }
        preview.setAffineTransform(.identity)
        CameraPreviewLayout.apply(previewLayer: preview, to: bounds)
    }
}

// MARK: - Testable layout helper

enum CameraPreviewLayout {
    /// Sets `previewLayer.frame` to `bounds` with animations disabled.
    /// Returns the frame written (for round-trip tests).
    @discardableResult
    static func apply(previewLayer: AVCaptureVideoPreviewLayer, to bounds: CGRect) -> CGRect {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        previewLayer.videoGravity = .resizeAspectFill
        CATransaction.commit()
        return previewLayer.frame
    }

    /// Simulates portrait → landscape → portrait bounds round-trip.
    /// Fails the invariant if the final frame does not match portrait bounds.
    static func roundTripFrames(
        portrait: CGRect,
        landscape: CGRect
    ) -> (afterLandscape: CGRect, afterPortrait: CGRect) {
        // Use a detached layer (no session) so tests don't need a camera.
        let layer = AVCaptureVideoPreviewLayer()
        let afterLandscape = apply(previewLayer: layer, to: landscape)
        let afterPortrait = apply(previewLayer: layer, to: portrait)
        return (afterLandscape, afterPortrait)
    }
}
