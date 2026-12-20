import Foundation
import AVFoundation

// MARK: - Pure camera-lens catalog (labels / availability)
// Discovery is AVFoundation; labeling + ranking are pure and unit-tested.

enum CameraLensKind: String, Codable, Equatable, CaseIterable {
    case ultraWide
    case wide
    case telephoto
}

struct CameraLensOption: Equatable, Identifiable {
    var id: CameraLensKind { kind }
    let kind: CameraLensKind
    /// Zoom relative to the wide camera (0.5 / 1 / 3 / 5 …).
    let zoomFactorRelativeToWide: Double

    /// Native Camera-style label, e.g. `0.5×`, `1×`, `3×`.
    var label: String { CameraLensCatalog.label(forZoomFactor: zoomFactorRelativeToWide) }
}

enum CameraLensCatalog {
    /// Format zoom like the system Camera app (`0.5×`, `1×`, `3×`).
    static func label(forZoomFactor factor: Double) -> String {
        if abs(factor - factor.rounded()) < 0.05 {
            return "\(Int(factor.rounded()))×"
        }
        let rounded = (factor * 10).rounded() / 10
        if abs(rounded * 10 - (rounded * 10).rounded()) < 0.01 {
            return String(format: "%.1f×", rounded)
        }
        return String(format: "%.2f×", factor)
    }

    /// Build the picker list from which physical cameras exist + measured FOVs.
    /// `telephotoFactor` overrides FOV math when known (tests / diagnostics).
    static func options(
        hasUltraWide: Bool,
        hasWide: Bool = true,
        hasTelephoto: Bool,
        ultraWideFactor: Double = 0.5,
        telephotoFactor: Double? = nil,
        wideFOVDegrees: Double? = nil,
        teleFOVDegrees: Double? = nil
    ) -> [CameraLensOption] {
        var out: [CameraLensOption] = []
        if hasUltraWide {
            out.append(CameraLensOption(kind: .ultraWide, zoomFactorRelativeToWide: ultraWideFactor))
        }
        if hasWide {
            out.append(CameraLensOption(kind: .wide, zoomFactorRelativeToWide: 1.0))
        }
        if hasTelephoto {
            let factor = telephotoFactor
                ?? telephotoFactorFromFOV(wideFOVDegrees: wideFOVDegrees, teleFOVDegrees: teleFOVDegrees)
                ?? 3.0
            out.append(CameraLensOption(kind: .telephoto, zoomFactorRelativeToWide: factor))
        }
        return out.sorted { $0.zoomFactorRelativeToWide < $1.zoomFactorRelativeToWide }
    }

    /// AVFoundation reports switch points relative to the widest constituent.
    /// On a triple camera the first point usually represents the 1× lens.
    static func telephotoFactor(lenses: [AVCaptureDevice.DeviceType], switchPoints: [Double]) -> Double? {
        guard switchPoints.count + 1 == lenses.count,
              let wide = lenses.firstIndex(of: .builtInWideAngleCamera),
              let tele = lenses.firstIndex(of: .builtInTelephotoCamera) else { return nil }
        let factors = [1.0] + switchPoints
        guard factors[wide] > 0, factors[tele] > factors[wide] else { return nil }
        return factors[tele] / factors[wide]
    }

    /// Optical zoom estimate when the system doesn't expose switch points.
    static func telephotoFactorFromFOV(wideFOVDegrees: Double?, teleFOVDegrees: Double?) -> Double? {
        guard let w = wideFOVDegrees, let t = teleFOVDegrees, w > 0, t > 0, t < w else { return nil }
        let wr = w * .pi / 180 / 2
        let tr = t * .pi / 180 / 2
        let raw = tan(wr) / tan(tr)
        let candidates: [Double] = [2, 3, 4, 5]
        return candidates.min(by: { abs($0 - raw) < abs($1 - raw) })
    }

    static func deviceType(for kind: CameraLensKind) -> AVCaptureDevice.DeviceType {
        switch kind {
        case .ultraWide: return .builtInUltraWideCamera
        case .wide:      return .builtInWideAngleCamera
        case .telephoto: return .builtInTelephotoCamera
        }
    }

    static func kind(for deviceType: AVCaptureDevice.DeviceType) -> CameraLensKind? {
        switch deviceType {
        case .builtInUltraWideCamera: return .ultraWide
        case .builtInWideAngleCamera: return .wide
        case .builtInTelephotoCamera: return .telephoto
        default: return nil
        }
    }

    /// Live discovery for the back cameras present on this device.
    static func discoverBackLenses(
        deviceTypes: [AVCaptureDevice.DeviceType] = [
            .builtInUltraWideCamera,
            .builtInWideAngleCamera,
            .builtInTelephotoCamera
        ]
    ) -> [CameraLensOption] {
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .back
        )
        var hasUW = false, hasWide = false, hasTele = false
        var wideFOV: Double?
        var teleFOV: Double?
        for device in session.devices {
            switch device.deviceType {
            case .builtInUltraWideCamera: hasUW = true
            case .builtInWideAngleCamera:
                hasWide = true
                wideFOV = Double(device.activeFormat.videoFieldOfView)
            case .builtInTelephotoCamera:
                hasTele = true
                teleFOV = Double(device.activeFormat.videoFieldOfView)
            default: break
            }
        }
        // Always offer wide if somehow missing from discovery (simulator).
        if !hasWide && !hasUW && !hasTele { hasWide = true }
        let virtual = hasTele
            ? AVCaptureDevice.default(hasUW ? .builtInTripleCamera : .builtInDualCamera, for: .video, position: .back)
            : nil
        return options(
            hasUltraWide: hasUW,
            hasWide: hasWide || (!hasUW && !hasTele),
            hasTelephoto: hasTele,
            telephotoFactor: virtual.flatMap {
                telephotoFactor(lenses: $0.constituentDevices.map(\.deviceType),
                                switchPoints: $0.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue))
            },
            wideFOVDegrees: wideFOV,
            teleFOVDegrees: teleFOV
        )
    }
}

