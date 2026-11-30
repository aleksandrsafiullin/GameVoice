import XCTest
import GameVoiceCore
@testable import GameVoiceApp

// MARK: - ROI coordinate conversion tests
//
// Tests for OCRService.visionROI(fromSensorRect:orientation:) — a pure function
// that converts sensor/capture-output space (landscape, top-left origin) into
// Vision regionOfInterest space (oriented image, bottom-left origin).
//
// Back camera in portrait: orientation = .right (sensor landscape, rotated 90° CCW to portrait).
//   sensor_y → vision_x
//   sensor_x → vision_y (bottom-left, so sensor left = portrait bottom = vision_y=0)
//
// All rectangles are normalised [0,1].

final class ROICoordinateTests: XCTestCase {

    // MARK: - .right orientation (back camera in portrait)

    func testBottomQuarter_right() {
        // A region covering the bottom 25% of the portrait preview.
        // In sensor space (landscape): left 25% of the frame, full height.
        let sensorRect = CGRect(x: 0.0, y: 0.0, width: 0.25, height: 1.0)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        // Expected: bottom 25% of portrait, full width, y_bl = 0
        XCTAssertEqual(vision.minX, 0.0,  accuracy: 0.001, "bottom region: x should start at left")
        XCTAssertEqual(vision.minY, 0.0,  accuracy: 0.001, "bottom region: y_bl should be 0 (bottom)")
        XCTAssertEqual(vision.width,  1.0, accuracy: 0.001, "bottom region: full width")
        XCTAssertEqual(vision.height, 0.25, accuracy: 0.001, "bottom region: 25% height")
    }

    func testTopHalf_right() {
        // Top half of portrait: sensor x=[0.5,1.0], full height
        let sensorRect = CGRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        // Top half in portrait (bottom-left origin): y_bl = [0.5, 1.0]
        XCTAssertEqual(vision.minX, 0.0,  accuracy: 0.001)
        XCTAssertEqual(vision.minY, 0.5,  accuracy: 0.001, "top half: y_bl = 0.5")
        XCTAssertEqual(vision.width,  1.0, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.5, accuracy: 0.001)
    }

    func testTopLeftQuadrant_right() {
        // Top-left quadrant of portrait: sensor x=[0.5,1.0], y=[0.0,0.5]
        let sensorRect = CGRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        XCTAssertEqual(vision.minX, 0.0,  accuracy: 0.001, "left side of portrait")
        XCTAssertEqual(vision.minY, 0.5,  accuracy: 0.001, "top half of portrait (y_bl=0.5)")
        XCTAssertEqual(vision.width,  0.5, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.5, accuracy: 0.001)
    }

    func testFullImage_right() {
        let sensorRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        XCTAssertEqual(vision.minX, 0, accuracy: 0.001)
        XCTAssertEqual(vision.minY, 0, accuracy: 0.001)
        XCTAssertEqual(vision.width,  1, accuracy: 0.001)
        XCTAssertEqual(vision.height, 1, accuracy: 0.001)
    }

    // MARK: - .up orientation (natural, CGImage path)

    func testBottomRegion_up() {
        // For .up orientation, sensor coords ARE layer coords; only Y needs flipping.
        // A region at y_tl=[0.75,0.95] (bottom of portrait) in sensor/layer space.
        let sensorRect = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.20)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .up)
        // Flip Y: y_bl = 1 - 0.75 - 0.20 = 0.05
        XCTAssertEqual(vision.minX, 0.1,  accuracy: 0.001)
        XCTAssertEqual(vision.minY, 0.05, accuracy: 0.001, "bottom region: y_bl = 0.05")
        XCTAssertEqual(vision.width,  0.8, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.20, accuracy: 0.001)
    }

    // MARK: - Inverse consistency: .right round-trip

    func testRoundTripRight() {
        // visionROI(.right) inverse: vision_x=sensorY, vision_y=sensorX, w↔h
        // So applying it twice should give back the original rect.
        let original = CGRect(x: 0.05, y: 0.1, width: 0.25, height: 0.80)
        let v1 = OCRService.visionROI(fromSensorRect: original, orientation: .right)
        // Apply again treating v1 as new sensorRect
        let v2 = OCRService.visionROI(fromSensorRect: v1, orientation: .right)
        XCTAssertEqual(v2.minX, original.minX, accuracy: 0.001)
        XCTAssertEqual(v2.minY, original.minY, accuracy: 0.001)
        XCTAssertEqual(v2.width,  original.width,  accuracy: 0.001)
        XCTAssertEqual(v2.height, original.height, accuracy: 0.001)
    }
}
