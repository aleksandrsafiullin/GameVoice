import XCTest
import UIKit
import AVFoundation
import GameVoiceCore
@testable import GameVoiceApp

final class VisionRegionMapperTests: XCTestCase {

    /// Bottom-ish subtitle band used across orientations.
    private let subtitle = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.20)

    func testPortrait_backCamera_mapsToRightOrientationAndBottomROI() {
        let mapped = VisionRegionMapper.map(
            screenRegion: subtitle,
            interfaceOrientation: .portrait,
            cameraPosition: .back
        )
        XCTAssertEqual(mapped.visionOrientation, .right)
        XCTAssertEqual(mapped.normalizedROI.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.minY, 0.05, accuracy: 0.001, "bottom band → Vision BL y≈0.05")
        XCTAssertEqual(mapped.normalizedROI.width, 0.8, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.height, 0.20, accuracy: 0.001)
        XCTAssertLessThan(mapped.normalizedROI.midY, 0.5)
    }

    func testLandscapeRight_backCamera_mapsToUpOrientationAndBottomROI() {
        // Home/USB on RIGHT → sensor-aligned → .up
        let mapped = VisionRegionMapper.map(
            screenRegion: subtitle,
            interfaceOrientation: .landscapeRight,
            cameraPosition: .back
        )
        XCTAssertEqual(mapped.visionOrientation, .up)
        XCTAssertEqual(mapped.normalizedROI.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.minY, 0.05, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.width, 0.8, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.height, 0.20, accuracy: 0.001)
        XCTAssertLessThan(mapped.normalizedROI.midY, 0.5)
    }

    func testLandscapeLeft_backCamera_mapsToDownOrientationAndBottomROI() {
        // Home/USB on LEFT → 180° → .down; screen bottom must stay Vision bottom.
        let mapped = VisionRegionMapper.map(
            screenRegion: subtitle,
            interfaceOrientation: .landscapeLeft,
            cameraPosition: .back
        )
        XCTAssertEqual(mapped.visionOrientation, .down)
        XCTAssertEqual(mapped.normalizedROI.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.minY, 0.05, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.width, 0.8, accuracy: 0.001)
        XCTAssertEqual(mapped.normalizedROI.height, 0.20, accuracy: 0.001)
        XCTAssertLessThan(mapped.normalizedROI.midY, 0.5,
                          "landscapeLeft bottom band must not flip to Vision top")
    }

    func testSameScreenRegion_allOrientations_shareBottomHalfROI() {
        let orientations: [UIInterfaceOrientation] = [.portrait, .landscapeLeft, .landscapeRight]
        for orient in orientations {
            let mapped = VisionRegionMapper.map(
                screenRegion: subtitle,
                interfaceOrientation: orient,
                cameraPosition: .back
            )
            XCTAssertLessThan(
                mapped.normalizedROI.midY, 0.5,
                "\(orient.rawValue): subtitle band must stay in Vision lower half"
            )
            XCTAssertGreaterThan(mapped.normalizedROI.width, 0.5)
        }
    }

    func testTopBand_negativeControl_landsInUpperHalf() {
        let top = CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.20)
        for orient: UIInterfaceOrientation in [.portrait, .landscapeLeft, .landscapeRight] {
            let mapped = VisionRegionMapper.map(
                screenRegion: top,
                interfaceOrientation: orient,
                cameraPosition: .back
            )
            XCTAssertGreaterThan(
                mapped.normalizedROI.midY, 0.5,
                "\(orient.rawValue): top band must land in Vision upper half"
            )
        }
    }

    func testSubtitleRegionOverload_matchesCGRect() {
        let region = SubtitleRegion(x: 0.1, y: 0.75, width: 0.8, height: 0.20)
        let a = VisionRegionMapper.map(
            screenRegion: region,
            interfaceOrientation: .landscapeLeft,
            cameraPosition: .back
        )
        let b = VisionRegionMapper.map(
            screenRegion: subtitle,
            interfaceOrientation: .landscapeLeft,
            cameraPosition: .back
        )
        XCTAssertEqual(a, b)
    }

    func testMidSessionOrientationChange_updatesMappingWithoutNewSession() {
        // Simulates rotate portrait → landscapeLeft → landscapeRight → portrait.
        // Pure function: each call is independent (no session restart required).
        let sequence: [UIInterfaceOrientation] = [
            .portrait, .landscapeRight, .landscapeLeft, .portrait
        ]
        let expected: [CGImagePropertyOrientation] = [.right, .up, .down, .right]
        for (orient, want) in zip(sequence, expected) {
            let mapped = VisionRegionMapper.map(
                screenRegion: subtitle,
                interfaceOrientation: orient,
                cameraPosition: .back
            )
            XCTAssertEqual(mapped.visionOrientation, want)
            XCTAssertLessThan(mapped.normalizedROI.midY, 0.5)
        }
    }
}
