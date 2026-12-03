import SwiftUI
import UIKit
import ImageIO
import GameVoiceCore

// MARK: - Debug pipeline overlay

struct DebugOverlayView: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // ROI rect: Vision ROI converted back to screen space for display.
                // We use OCRService.visionROI inverse, NOT layerRectConverted(fromMetadataOutputRect:),
                // because the inverse of our custom two-step transform is non-trivial.
                // Instead we directly visualize the yellow region (which we already trust)
                // and show the computed Vision ROI as numeric text.
                roiRectFromVisionROI(in: geo.size)

                // Info panel — orientation / buffer / ROI diagnostics for device screenshots
                VStack(alignment: .leading, spacing: 3) {
                    debugRow("Frames", "\(vm.debugInfo.framesReceived)/\(vm.debugInfo.framesRequested)")
                    debugRow("OCR'd",  "\(vm.debugInfo.framesOCRd)")

                    let buf = "\(vm.debugInfo.bufferWidth)x\(vm.debugInfo.bufferHeight)"
                    debugRow("Buffer", buf)
                    debugRow("Lens", vm.debugInfo.lensLabel)

                    debugRow("UIOrient", Self.interfaceName(vm.debugInfo.interfaceOrientationRaw))
                        .foregroundStyle(.yellow)
                    debugRow("DevOrient", Self.deviceName(vm.debugInfo.deviceOrientationRaw))
                    debugRow("VisionOr", "\(vm.debugInfo.visionOrientationRaw) \(Self.visionName(vm.debugInfo.visionOrientationRaw))")
                        .foregroundStyle(.yellow)

                    let rot: String = {
                        if vm.debugInfo.recommendedCaptureAngle >= 0 {
                            return String(format: "rec=%.0f° raw=%.0f°",
                                          vm.debugInfo.recommendedCaptureAngle,
                                          max(0, vm.debugInfo.videoRotationAngle))
                        }
                        if vm.debugInfo.videoRotationAngle >= 0 {
                            return String(format: "%.0f°", vm.debugInfo.videoRotationAngle)
                        }
                        return "—"
                    }()
                    debugRow("Angles", rot)

                    let roi = vm.debugInfo.visionROI
                    let roiStr = String(format: "(%.2f,%.2f,%.2f,%.2f)", roi.minX, roi.minY, roi.width, roi.height)
                    debugRow("VisionROI", roiStr).foregroundStyle(.cyan)

                    Divider().background(.white.opacity(0.4))

                    debugRow("Obs#", "\(vm.debugInfo.lastOCRObservationCount)")
                    debugRow("OCR", vm.debugInfo.lastOCRText.isEmpty ? "—"
                             : "\(vm.debugInfo.lastOCRText.prefix(50).replacingOccurrences(of: "\n", with: "↵"))")
                    debugRow("Conf", String(format: "%.2f", vm.debugInfo.lastOCRConfidence))

                    Divider().background(.white.opacity(0.4))

                    debugRow("Stab",   stateLabel(vm.debugInfo.stabilizerState))
                    if !vm.debugInfo.stabilizerSkipReason.isEmpty {
                        debugRow("Skip",  vm.debugInfo.stabilizerSkipReason.prefix(40).description)
                            .foregroundStyle(.orange)
                    }

                    Divider().background(.white.opacity(0.4))

                    debugRow("Speaker", vm.debugInfo.lastParsedSpeaker ?? "nil")
                    debugRow("Text",    vm.debugInfo.lastParsedText.prefix(40).description)

                    Divider().background(.white.opacity(0.4))

                    debugRow("Queue", "\(vm.debugInfo.queueDepth)")
                    if !vm.debugInfo.lastEnqueuedText.isEmpty {
                        debugRow("Enqueued", vm.debugInfo.lastEnqueuedText.prefix(30).description)
                    }
                    if !vm.debugInfo.lastTTSVoiceID.isEmpty {
                        debugRow("VoiceID", String(vm.debugInfo.lastTTSVoiceID.suffix(36)))
                            .foregroundStyle(.mint)
                    }
                    if !vm.debugInfo.lastError.isEmpty {
                        debugRow("Error", vm.debugInfo.lastError).foregroundStyle(.red)
                    }

                    Divider().background(.white.opacity(0.4))
                    let tipIDs = vm.debugInfo.tipRequestedIDs
                    debugRow("TipAsk", tipIDs.isEmpty ? "—" : tipIDs.map { $0.split(separator: ".").last.map(String.init) ?? $0 }.joined(separator: ","))
                    debugRow("TipGot", vm.debugInfo.tipReturnedCount < 0 ? "—" : "\(vm.debugInfo.tipReturnedCount)")
                    if !vm.debugInfo.tipLoadError.isEmpty {
                        debugRow("TipErr", vm.debugInfo.tipLoadError).foregroundStyle(.red)
                    }
                    if !vm.debugInfo.tipLoadNote.isEmpty {
                        debugRow("TipNote", String(vm.debugInfo.tipLoadNote.prefix(48)))
                            .foregroundStyle(.orange)
                    }

                    // ROI crop thumbnail — the exact image slice Vision processes
                    if let crop = vm.debugInfo.lastROICrop {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ROI crop (Vision input):").font(.system(size: 9)).opacity(0.7)
                            Image(uiImage: crop)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 200, maxHeight: 60)
                                .border(Color.cyan, width: 1)
                        }
                        .padding(.top, 4)
                    }
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white)
                .padding(6)
                .background(Color.black.opacity(0.70))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(6)
                .frame(maxWidth: 270, alignment: .topLeading)

                // Save button (DEBUG only)
                #if DEBUG
                saveButton
                #endif
            }
        }
    }

    // MARK: - ROI rect on screen
    // The yellow region overlay already shows the user-drawn region.
    // We draw the Vision ROI converted back to screen space to verify alignment.
    // Conversion: Vision ROI (bottom-left, normalised) → sensor → layer rect via
    // the inverse of OCRService.visionROI(fromSensorRect:orientation:) + the preview layer.

    @ViewBuilder
    private func roiRectFromVisionROI(in size: CGSize) -> some View {
        if let previewLayer = vm.cameraPreviewLayer, previewLayer.bounds.width > 0 {
            let visionROI = vm.debugInfo.visionROI
            // Inverse of OCRService.visionROI for the active roiOrientation.
            let orient = vm.cameraService?.roiOrientation ?? .right
            let sensorRect: CGRect
            switch orient {
            case .right, .rightMirrored:
                // vision (minY, 1-maxX, height, width) ← sensor
                sensorRect = CGRect(
                    x: 1.0 - visionROI.maxY,
                    y: visionROI.minX,
                    width: visionROI.height,
                    height: visionROI.width
                )
            case .down, .downMirrored:
                sensorRect = CGRect(
                    x: 1.0 - visionROI.maxX,
                    y: visionROI.minY,
                    width: visionROI.width,
                    height: visionROI.height
                )
            case .left, .leftMirrored:
                sensorRect = CGRect(
                    x: visionROI.minY,
                    y: 1.0 - visionROI.maxX,
                    width: visionROI.height,
                    height: visionROI.width
                )
            default:
                // .up: only Y flip
                sensorRect = CGRect(
                    x: visionROI.minX,
                    y: 1.0 - visionROI.maxY,
                    width: visionROI.width,
                    height: visionROI.height
                )
            }
            // Sensor → layer rect (inverse of metadataOutputRectConverted)
            let layerRect = previewLayer.layerRectConverted(fromMetadataOutputRect: sensorRect)
            let layerBounds = previewLayer.bounds
            guard layerBounds.width > 0 else { return AnyView(EmptyView()) }
            let screenRect = CGRect(
                x: layerRect.minX / layerBounds.width * size.width,
                y: layerRect.minY / layerBounds.height * size.height,
                width: layerRect.width / layerBounds.width * size.width,
                height: layerRect.height / layerBounds.height * size.height
            )
            return AnyView(
                Rectangle()
                    .stroke(Color.cyan, lineWidth: 2)
                    .frame(width: screenRect.width, height: screenRect.height)
                    .position(x: screenRect.midX, y: screenRect.midY)
            )
        } else {
            return AnyView(EmptyView())
        }
    }

    // MARK: - Save button

    @State private var saveStatus: String = ""
    private var saveButton: some View {
        VStack(alignment: .trailing) {
            Spacer()
            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if !saveStatus.isEmpty {
                        Text(saveStatus).font(.system(size: 10)).foregroundStyle(.yellow)
                    }
                    Button("Save ROI Crop") { saveROICrop() }
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.cyan.opacity(0.8))
                        .foregroundStyle(.black)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .padding(8)
            }
        }
    }

    private func saveROICrop() {
        guard let crop = vm.debugInfo.lastROICrop else { saveStatus = "No crop yet"; return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let name = "roi_crop_\(Int(Date().timeIntervalSince1970)).png"
        let url = dir.appendingPathComponent(name)
        if let data = crop.pngData() {
            try? data.write(to: url)
            saveStatus = "Saved: \(name)"
        } else {
            saveStatus = "Save failed"
        }
    }

    // MARK: - Helpers

    private func debugRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label + ":").opacity(0.7).frame(width: 60, alignment: .trailing)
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

    private static func interfaceName(_ raw: Int) -> String {
        switch UIInterfaceOrientation(rawValue: raw) {
        case .portrait: return "portrait(\(raw))"
        case .portraitUpsideDown: return "upsideDown(\(raw))"
        case .landscapeLeft: return "landLeft(\(raw))"
        case .landscapeRight: return "landRight(\(raw))"
        default: return "unknown(\(raw))"
        }
    }

    private static func deviceName(_ raw: Int) -> String {
        switch UIDeviceOrientation(rawValue: raw) {
        case .portrait: return "portrait(\(raw))"
        case .portraitUpsideDown: return "upsideDown(\(raw))"
        case .landscapeLeft: return "landLeft(\(raw))"
        case .landscapeRight: return "landRight(\(raw))"
        case .faceUp: return "faceUp(\(raw))"
        case .faceDown: return "faceDown(\(raw))"
        default: return "unknown(\(raw))"
        }
    }

    private static func visionName(_ raw: UInt32) -> String {
        switch CGImagePropertyOrientation(rawValue: raw) {
        case .up: return "up"
        case .down: return "down"
        case .left: return "left"
        case .right: return "right"
        case .upMirrored: return "upM"
        case .downMirrored: return "downM"
        case .leftMirrored: return "leftM"
        case .rightMirrored: return "rightM"
        default: return "?"
        }
    }
}
