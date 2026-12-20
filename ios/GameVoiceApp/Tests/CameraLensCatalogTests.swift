import AVFoundation
import XCTest
@testable import GameVoiceApp

final class CameraLensCatalogTests: XCTestCase {

    func testLabelsMatchCameraAppStyle() {
        XCTAssertEqual(CameraLensCatalog.label(forZoomFactor: 0.5), "0.5×")
        XCTAssertEqual(CameraLensCatalog.label(forZoomFactor: 1.0), "1×")
        XCTAssertEqual(CameraLensCatalog.label(forZoomFactor: 3.0), "3×")
        XCTAssertEqual(CameraLensCatalog.label(forZoomFactor: 5.0), "5×")
        XCTAssertEqual(CameraLensCatalog.label(forZoomFactor: 2.0), "2×")
    }

    func testOptionsOnlyIncludePresentLenses_sortedByZoom() {
        let opts = CameraLensCatalog.options(
            hasUltraWide: true,
            hasWide: true,
            hasTelephoto: true,
            telephotoFactor: 3
        )
        XCTAssertEqual(opts.map(\.kind), [.ultraWide, .wide, .telephoto])
        XCTAssertEqual(opts.map(\.zoomFactorRelativeToWide), [0.5, 1.0, 3.0])
        XCTAssertEqual(opts.map(\.label), ["0.5×", "1×", "3×"])
    }

    func testOptionsHideMissingTelephoto() {
        let opts = CameraLensCatalog.options(
            hasUltraWide: true,
            hasWide: true,
            hasTelephoto: false
        )
        XCTAssertEqual(opts.map(\.kind), [.ultraWide, .wide])
    }

    func testOptionsWideOnly() {
        let opts = CameraLensCatalog.options(
            hasUltraWide: false,
            hasWide: true,
            hasTelephoto: false
        )
        XCTAssertEqual(opts.map(\.label), ["1×"])
    }

    func testTelephotoFactorFromFOV_snapsTo3() {
        // Approx iPhone 14 Pro: wide ~70°, tele ~30° → ~3×
        let f = CameraLensCatalog.telephotoFactorFromFOV(wideFOVDegrees: 70, teleFOVDegrees: 29)
        XCTAssertEqual(f, 3)
    }

    func testTelephotoFactorFromFOV_snapsTo5() {
        let f = CameraLensCatalog.telephotoFactorFromFOV(wideFOVDegrees: 70, teleFOVDegrees: 16)
        XCTAssertEqual(f, 5)
    }

    func testProMaxStyleListUses5x() {
        let opts = CameraLensCatalog.options(
            hasUltraWide: true,
            hasWide: true,
            hasTelephoto: true,
            telephotoFactor: 5
        )
        XCTAssertEqual(opts.last?.label, "5×")
    }

    func testTelephotoLabelUsesTheWideLensAsOneRatherThanTheFirstLens() {
        let triple: [AVCaptureDevice.DeviceType] = [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera]
        for tele in [3.0, 4.0, 5.0] {
            XCTAssertEqual(CameraLensCatalog.telephotoFactor(lenses: triple, switchPoints: [2, tele * 2]), tele)
        }
        XCTAssertEqual(CameraLensCatalog.telephotoFactor(lenses: Array(triple.dropFirst()), switchPoints: [2.5]), 2.5)
        XCTAssertNil(CameraLensCatalog.telephotoFactor(lenses: triple, switchPoints: []))
        XCTAssertNil(CameraLensCatalog.telephotoFactor(lenses: Array(triple.dropLast()), switchPoints: [2]))
    }

    func testRejectedSwitchKeepsPreviousLens() {
        let service = CameraService()
        let result = expectation(description: "Switch without running camera rejected")
        service.switchLens(.telephoto) { switched in
            XCTAssertFalse(switched)
            XCTAssertEqual(service.currentLens, .wide)
            result.fulfill()
        }
        wait(for: [result], timeout: 3)
    }

    func testDeviceTypeRoundTrip() {
        for kind in CameraLensKind.allCases {
            let type = CameraLensCatalog.deviceType(for: kind)
            XCTAssertEqual(CameraLensCatalog.kind(for: type), kind)
        }
    }
}
