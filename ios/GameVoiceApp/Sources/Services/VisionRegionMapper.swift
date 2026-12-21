import Foundation
import UIKit
import AVFoundation
import ImageIO
import GameVoiceCore

// MARK: - Pure screen → Vision region mapping
//
// Maps a screen-normalized subtitle rect (top-left origin, like SubtitleRegion)
// plus interface orientation + camera position into:
//   • Vision handler orientation (applied to the raw sensor buffer)
//   • regionOfInterest in Vision space (bottom-left origin, normalised)
//
// Idealized (no aspect-fill crop). Production still prefers
// `metadataOutputRectConverted` when a live preview layer is available, then
// feeds that sensor rect through `OCRService.visionROI`. This pure path is the
// unit-tested contract and the no-preview-layer fallback.

struct VisionRegionMapping: Equatable {
    /// Passed to `VNImageRequestHandler` (raw sensor buffer, not pre-rotated).
    let visionOrientation: CGImagePropertyOrientation
    /// `VNRecognizeTextRequest.regionOfInterest` (oriented image, BL origin).
    let normalizedROI: CGRect
}

enum VisionRegionMapper {

    /// Screen-normalized TL rect → Vision orientation + ROI.
    static func map(
        screenRegion: CGRect,
        interfaceOrientation: UIInterfaceOrientation,
        cameraPosition: AVCaptureDevice.Position
    ) -> VisionRegionMapping {
        let orientation = visionOrientation(
            interfaceOrientation: interfaceOrientation,
            cameraPosition: cameraPosition
        )
        let sensor = screenRectToSensorRect(
            screenRegion,
            interfaceOrientation: interfaceOrientation,
            cameraPosition: cameraPosition
        )
        let roi = OCRService.visionROI(fromSensorRect: sensor, orientation: orientation)
        return VisionRegionMapping(visionOrientation: orientation, normalizedROI: roi)
    }

    /// Convenience overload for `SubtitleRegion`.
    static func map(
        screenRegion: SubtitleRegion,
        interfaceOrientation: UIInterfaceOrientation,
        cameraPosition: AVCaptureDevice.Position
    ) -> VisionRegionMapping {
        map(
            screenRegion: CGRect(
                x: screenRegion.x, y: screenRegion.y,
                width: screenRegion.width, height: screenRegion.height
            ),
            interfaceOrientation: interfaceOrientation,
            cameraPosition: cameraPosition
        )
    }

    // MARK: - Orientation

    /// Vision orientation for a **raw** (unrotated) capture buffer.
    /// Back camera sensor is landscape; portrait needs `.right`, etc.
    static func visionOrientation(
        interfaceOrientation: UIInterfaceOrientation,
        cameraPosition: AVCaptureDevice.Position
    ) -> CGImagePropertyOrientation {
        let back = CameraService.sensorVisionOrientation(for: interfaceOrientation)
        switch cameraPosition {
        case .front:
            // Front camera is mirrored relative to back.
            switch back {
            case .right: return .leftMirrored
            case .left:  return .rightMirrored
            case .up:    return .upMirrored
            case .down:  return .downMirrored
            default:     return .upMirrored
            }
        default:
            return back
        }
    }

    // MARK: - Screen TL → sensor TL (idealized, no aspect-fill)

    /// Approximate `metadataOutputRectConverted` without a preview layer.
    static func screenRectToSensorRect(
        _ screen: CGRect,
        interfaceOrientation: UIInterfaceOrientation,
        cameraPosition: AVCaptureDevice.Position
    ) -> CGRect {
        // Mirror horizontally for front camera in sensor space after geometry.
        let mirrored: (CGRect) -> CGRect = { r in
            guard cameraPosition == .front else { return r }
            return CGRect(x: 1 - r.maxX, y: r.minY, width: r.width, height: r.height)
        }

        switch interfaceOrientation {
        case .landscapeRight:
            // Home/USB on the RIGHT — screen aligns with back-camera sensor.
            return mirrored(screen)
        case .landscapeLeft:
            // Home/USB on the LEFT — 180° from sensor-native landscape.
            return mirrored(CGRect(
                x: 1 - screen.maxX,
                y: 1 - screen.maxY,
                width: screen.width,
                height: screen.height
            ))
        case .portraitUpsideDown:
            // Portrait rotated 180°: swap axes with inversion.
            return mirrored(CGRect(
                x: 1 - screen.maxY,
                y: 1 - screen.maxX,
                width: screen.height,
                height: screen.width
            ))
        case .portrait, .unknown:
            fallthrough
        @unknown default:
            // Device-verified portrait: sensor.x ≈ screen.y, sensor.y ≈ screen.x.
            return mirrored(CGRect(
                x: screen.minY,
                y: screen.minX,
                width: screen.height,
                height: screen.width
            ))
        }
    }

    // MARK: - Aspect-fill aware mapping (unit-tested contract)

    /// Screen-normalized TL rect → Vision ROI, accounting for `.resizeAspectFill`
    /// center-crop between the preview view and the oriented buffer.
    ///
    /// Use when a live `metadataOutputRectConverted` is unavailable, or in tests
    /// that must cover portrait + landscape aspect-fill crop.
    static func mapAspectFill(
        screenRegion: CGRect,
        viewSize: CGSize,
        bufferSize: CGSize,
        interfaceOrientation: UIInterfaceOrientation,
        cameraPosition: AVCaptureDevice.Position = .back
    ) -> VisionRegionMapping {
        let orientation = visionOrientation(
            interfaceOrientation: interfaceOrientation,
            cameraPosition: cameraPosition
        )
        let orientedSize = orientedPixelSize(bufferSize: bufferSize, orientation: orientation)
        var uprightTL = aspectFillMapScreenToOrientedTL(
            screenRegion,
            viewSize: viewSize,
            orientedBufferSize: orientedSize
        )
        if cameraPosition == .front {
            uprightTL = CGRect(
                x: 1 - uprightTL.maxX,
                y: uprightTL.minY,
                width: uprightTL.width,
                height: uprightTL.height
            )
        }
        let visionROI = CGRect(
            x: uprightTL.minX,
            y: 1 - uprightTL.maxY,
            width: uprightTL.width,
            height: uprightTL.height
        )
        return VisionRegionMapping(visionOrientation: orientation, normalizedROI: visionROI)
    }

    /// Convenience for `SubtitleRegion`.
    static func mapAspectFill(
        screenRegion: SubtitleRegion,
        viewSize: CGSize,
        bufferSize: CGSize,
        interfaceOrientation: UIInterfaceOrientation,
        cameraPosition: AVCaptureDevice.Position = .back
    ) -> VisionRegionMapping {
        mapAspectFill(
            screenRegion: CGRect(
                x: screenRegion.x, y: screenRegion.y,
                width: screenRegion.width, height: screenRegion.height
            ),
            viewSize: viewSize,
            bufferSize: bufferSize,
            interfaceOrientation: interfaceOrientation,
            cameraPosition: cameraPosition
        )
    }

    /// Pixel size of the buffer after Vision orientation is applied.
    static func orientedPixelSize(
        bufferSize: CGSize,
        orientation: CGImagePropertyOrientation
    ) -> CGSize {
        switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored:
            return CGSize(width: bufferSize.height, height: bufferSize.width)
        default:
            return bufferSize
        }
    }

    /// Map a view-normalized TL rect into oriented-buffer-normalized TL space
    /// under center-cropped aspect-fill (matches `AVLayerVideoGravity.resizeAspectFill`).
    static func aspectFillMapScreenToOrientedTL(
        _ screen: CGRect,
        viewSize: CGSize,
        orientedBufferSize: CGSize
    ) -> CGRect {
        let vw = max(viewSize.width, 1)
        let vh = max(viewSize.height, 1)
        let bw = max(orientedBufferSize.width, 1)
        let bh = max(orientedBufferSize.height, 1)
        let scale = max(vw / bw, vh / bh)
        let dispW = bw * scale
        let dispH = bh * scale
        let offX = (dispW - vw) / 2
        let offY = (dispH - vh) / 2

        func mapPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: (x * vw + offX) / dispW,
                y: (y * vh + offY) / dispH
            )
        }
        let tl = mapPoint(screen.minX, screen.minY)
        let br = mapPoint(screen.maxX, screen.maxY)
        return CGRect(
            x: tl.x,
            y: tl.y,
            width: br.x - tl.x,
            height: br.y - tl.y
        )
    }
}
