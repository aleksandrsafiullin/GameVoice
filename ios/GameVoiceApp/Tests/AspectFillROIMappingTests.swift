import XCTest
import UIKit
import GameVoiceCore
@testable import GameVoiceApp

/// View-rect → normalized Vision ROI with aspectFill crop (portrait + landscape).
final class AspectFillROIMappingTests: XCTestCase {

    private let buffer = CGSize(width: 1920, height: 1080)
    /// iPhone 14 Pro-ish logical points.
    private let portraitView = CGSize(width: 393, height: 852)
    private let landscapeView = CGSize(width: 852, height: 393)

    func testPortraitAspectFill_bottomBandStaysLowerHalf_andDiffersFromIdealized() {
        let screen = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.20)
        let aspect = VisionRegionMapper.mapAspectFill(
            screenRegion: screen,
            viewSize: portraitView,
            bufferSize: buffer,
            interfaceOrientation: .portrait
        )
        XCTAssertEqual(aspect.visionOrientation, .right)
        XCTAssertLessThan(aspect.normalizedROI.midY, 0.5, "bottom band → Vision lower half")
        XCTAssertGreaterThan(aspect.normalizedROI.height, 0.05)

        let idealized = VisionRegionMapper.map(
            screenRegion: screen,
            interfaceOrientation: .portrait,
            cameraPosition: .back
        )
        // Aspect-fill center-crop shifts X (or width) vs the no-crop idealized path.
        let same =
            abs(aspect.normalizedROI.minX - idealized.normalizedROI.minX) < 0.001
            && abs(aspect.normalizedROI.width - idealized.normalizedROI.width) < 0.001
        XCTAssertFalse(
            same,
            "portrait aspectFill must apply horizontal crop vs idealized (got aspect=\(aspect.normalizedROI) ideal=\(idealized.normalizedROI))"
        )
    }

    func testLandscapeAspectFill_bottomBandStaysLowerHalf() {
        let screen = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.20)
        let aspect = VisionRegionMapper.mapAspectFill(
            screenRegion: screen,
            viewSize: landscapeView,
            bufferSize: buffer,
            interfaceOrientation: .landscapeRight
        )
        XCTAssertEqual(aspect.visionOrientation, .up)
        XCTAssertLessThan(aspect.normalizedROI.midY, 0.5)
        XCTAssertGreaterThan(aspect.normalizedROI.width, 0.5)
    }

    func testPortraitAspectFill_topBandNegativeControl() {
        let top = CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.20)
        let bottom = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.20)
        let topM = VisionRegionMapper.mapAspectFill(
            screenRegion: top, viewSize: portraitView, bufferSize: buffer,
            interfaceOrientation: .portrait
        )
        let botM = VisionRegionMapper.mapAspectFill(
            screenRegion: bottom, viewSize: portraitView, bufferSize: buffer,
            interfaceOrientation: .portrait
        )
        XCTAssertGreaterThan(topM.normalizedROI.midY, 0.5)
        XCTAssertLessThan(botM.normalizedROI.midY, 0.5)
        XCTAssertFalse(
            topM.normalizedROI.intersects(botM.normalizedROI.insetBy(dx: 0.02, dy: 0.02)),
            "top and bottom aspectFill ROIs must not overlap"
        )
    }

    func testAspectFillMap_narrowViewCropsOrientedBufferSides() {
        // Oriented portrait buffer 1080×1920 into a narrower view → X crop.
        let oriented = CGSize(width: 1080, height: 1920)
        let mapped = VisionRegionMapper.aspectFillMapScreenToOrientedTL(
            CGRect(x: 0, y: 0, width: 1, height: 1),
            viewSize: portraitView,
            orientedBufferSize: oriented
        )
        XCTAssertGreaterThan(mapped.minX, 0.01, "full-view map must start after left crop")
        XCTAssertLessThan(mapped.maxX, 0.99, "full-view map must end before right crop")
        XCTAssertEqual(mapped.minY, 0, accuracy: 0.01, "height-filling: no vertical crop")
        XCTAssertEqual(mapped.maxY, 1, accuracy: 0.01)
    }
}
