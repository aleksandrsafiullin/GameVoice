import XCTest
@testable import GameVoiceApp

final class OCRObservationFilterTests: XCTestCase {

    func testDropsObservationsOutsideROI() {
        // Vision BL space: ROI = bottom 25% band.
        let roi = CGRect(x: 0, y: 0, width: 1, height: 0.25)
        let boxes = [
            CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.08), // inside
            CGRect(x: 0.1, y: 0.60, width: 0.8, height: 0.08), // outside (upper)
            CGRect(x: 0.1, y: 0.90, width: 0.8, height: 0.08), // outside (top)
        ]
        let texts = ["IN_ROI", "OUT_MID", "OUT_TOP"]
        let confs: [Float] = [0.9, 0.9, 0.9]

        let filtered = OCRObservationFilter.filter(
            boundingBoxes: boxes, texts: texts, confidences: confs, roi: roi
        )
        XCTAssertEqual(filtered.texts, ["IN_ROI"])
        XCTAssertEqual(filtered.boxes.count, 1)
        XCTAssertEqual(filtered.confidences.first, 0.9)
    }

    func testKeepsOnlyCenterInsideROI_dialogListNeighbors() {
        // Single-line ROI mid-screen; neighbors above/below must drop.
        let roi = CGRect(x: 0.1, y: 0.40, width: 0.8, height: 0.08)
        let boxes = [
            CGRect(x: 0.1, y: 0.52, width: 0.8, height: 0.06), // above ROI
            CGRect(x: 0.1, y: 0.41, width: 0.8, height: 0.06), // center inside
            CGRect(x: 0.1, y: 0.30, width: 0.8, height: 0.06), // below ROI
        ]
        let filtered = OCRObservationFilter.filter(
            boundingBoxes: boxes,
            texts: ["ABOVE", "TARGET", "BELOW"],
            confidences: [0.95, 0.95, 0.95],
            roi: roi
        )
        XCTAssertEqual(filtered.texts, ["TARGET"])
    }

    func testEmptyROISanitizedToNull() {
        XCTAssertTrue(OCRObservationFilter.sanitizedROI(.zero).isNull)
        XCTAssertTrue(OCRObservationFilter.sanitizedROI(CGRect(x: 2, y: 2, width: 1, height: 1)).isNull)
    }

    func testClampsROIToUnitSquare() {
        let clipped = OCRObservationFilter.sanitizedROI(
            CGRect(x: -0.1, y: -0.1, width: 1.5, height: 0.5)
        )
        XCTAssertEqual(clipped.minX, 0, accuracy: 0.001)
        XCTAssertEqual(clipped.minY, 0, accuracy: 0.001)
        XCTAssertEqual(clipped.maxX, 1, accuracy: 0.001)
        XCTAssertLessThan(clipped.maxY, 0.45)
    }
}
