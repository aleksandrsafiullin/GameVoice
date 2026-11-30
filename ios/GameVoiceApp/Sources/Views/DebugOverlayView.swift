import SwiftUI
import GameVoiceCore

// MARK: - Debug pipeline overlay
// Drawn over the camera preview when Settings → Show Debug Overlay is on.
// Shows every pipeline stage plus the actual Vision ROI rect so a mismatch
// with the yellow subtitle-region frame is immediately visible.

struct DebugOverlayView: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // ROI rect drawn in the camera preview space
                roiRect(in: geo.size)

                // Info panel (top-right corner, semi-transparent)
                VStack(alignment: .leading, spacing: 3) {
                    debugRow("Frames", "\(vm.debugInfo.framesReceived)/\(vm.debugInfo.framesRequested)")
                    debugRow("OCR'd", "\(vm.debugInfo.framesOCRd)")
                    Divider().background(.white.opacity(0.4))
                    debugRow("OCR", vm.debugInfo.lastOCRText.isEmpty ? "—"
                             : "\(vm.debugInfo.lastOCRText.prefix(50).replacingOccurrences(of: "\n", with: "↵"))")
                    debugRow("Conf", String(format: "%.2f", vm.debugInfo.lastOCRConfidence))
                    Divider().background(.white.opacity(0.4))
                    debugRow("Stab", stateLabel(vm.debugInfo.stabilizerState))
                    if !vm.debugInfo.stabilizerSkipReason.isEmpty {
                        debugRow("Skip", vm.debugInfo.stabilizerSkipReason.prefix(40).description)
                            .foregroundStyle(.orange)
                    }
                    Divider().background(.white.opacity(0.4))
                    debugRow("Speaker", vm.debugInfo.lastParsedSpeaker ?? "nil")
                    debugRow("Text", vm.debugInfo.lastParsedText.prefix(40).description)
                    Divider().background(.white.opacity(0.4))
                    debugRow("Queue", "\(vm.debugInfo.queueDepth)")
                    debugRow("Last TTS", vm.debugInfo.lastEnqueuedText.prefix(30).description)
                    if !vm.debugInfo.lastError.isEmpty {
                        debugRow("Error", vm.debugInfo.lastError).foregroundStyle(.red)
                    }
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white)
                .padding(6)
                .background(Color.black.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(6)
                .frame(maxWidth: 260, alignment: .topLeading)
            }
        }
    }

    // MARK: - ROI rect
    // Vision ROI is in bottom-left-origin normalized coordinates.
    // Convert to screen rect using the preview layer's inverse transform.

    @ViewBuilder
    private func roiRect(in size: CGSize) -> some View {
        if let previewLayer = vm.cameraPreviewLayer, previewLayer.bounds.width > 0 {
            let visionROI = vm.debugInfo.visionROI
            // Convert Vision normalized rect → layer rect → screen rect
            let layerRect = previewLayer.layerRectConverted(fromMetadataOutputRect: visionROI)
            // Normalize to view size
            let layerBounds = previewLayer.bounds
            let screenRect = CGRect(
                x: layerRect.minX / layerBounds.width * size.width,
                y: layerRect.minY / layerBounds.height * size.height,
                width: layerRect.width / layerBounds.width * size.width,
                height: layerRect.height / layerBounds.height * size.height
            )
            Rectangle()
                .stroke(Color.cyan, lineWidth: 2)
                .frame(width: screenRect.width, height: screenRect.height)
                .position(x: screenRect.midX, y: screenRect.midY)
                .overlay(alignment: .topLeading) {
                    Text("ROI")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.cyan)
                        .padding(1)
                        .background(Color.black.opacity(0.5))
                        .offset(x: screenRect.minX, y: screenRect.minY)
                }
        }
    }

    // MARK: - Helpers

    private func debugRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label + ":").opacity(0.7).frame(width: 55, alignment: .trailing)
            Text(value).lineLimit(1)
        }
    }

    private func stateLabel(_ state: SubtitleState) -> String {
        switch state {
        case .empty:    return "EMPTY"
        case .appearing: return "APPEARING"
        case .stable:   return "STABLE"
        case .spoken:   return "SPOKEN"
        case .clearing: return "CLEARING"
        }
    }
}
