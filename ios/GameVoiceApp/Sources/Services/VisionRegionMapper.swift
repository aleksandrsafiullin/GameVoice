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
}
