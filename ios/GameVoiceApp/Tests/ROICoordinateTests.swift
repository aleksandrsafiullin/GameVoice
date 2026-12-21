import XCTest
import Vision
import UIKit
import CoreVideo
import GameVoiceCore
@testable import GameVoiceApp

// MARK: - ROI coordinate conversion tests
//
// PHYSICAL DERIVATION (device-verified on iPhone 14 Pro, 2026-11-30):
//
// `previewLayer.metadataOutputRectConverted(fromLayerRect:)` for the back
// camera in portrait (.right orientation) returns a rect where:
//   sensorRect.minX ≈ portrait_y_top   (same direction as portrait TL y)
//   sensorRect.maxX ≈ portrait_y_bottom
//   sensorRect.minY ≈ portrait_x_left  (with aspect-fill crop applied)
//   sensorRect.height ≈ portrait_region_width_normalized
//   sensorRect.width  ≈ portrait_region_height_normalized
//
// Vision `regionOfInterest` uses bottom-left (BL) origin normalized [0,1].
// For a portrait region (y_tl_top, y_tl_bottom) = (sensorRect.minX, sensorRect.maxX):
//   vision_y_bl  = 1 - y_tl_bottom = 1 - sensorRect.maxX
//   vision_height = y_tl_bottom - y_tl_top = sensorRect.width
//
// Correct .right formula:
//   visionROI.x      = sensorRect.minY
//   visionROI.y      = 1 - sensorRect.maxX   ← key fix vs original sensorRect.minX
//   visionROI.width  = sensorRect.height
//   visionROI.height = sensorRect.width

final class ROICoordinateTests: XCTestCase {

    // MARK: - Formula tests (pure math, no camera required)

    func testBottomQuarter_right() {
        // Portrait bottom 25%: y_tl = [0.75, 1.0]
        // metadataOutputRectConverted gives sensorRect.minX = 0.75, .maxX = 1.0
        let sensorRect = CGRect(x: 0.75, y: 0.0, width: 0.25, height: 1.0)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        XCTAssertEqual(vision.minX,  0.0,  accuracy: 0.001, "x: full left")
        XCTAssertEqual(vision.minY,  0.0,  accuracy: 0.001, "y_bl = 1-maxX = 1-1.0 = 0 (at bottom)")
        XCTAssertEqual(vision.width,  1.0, accuracy: 0.001, "full width")
        XCTAssertEqual(vision.height, 0.25, accuracy: 0.001, "25% height")
    }

    func testTopHalf_right() {
        // Portrait top 50%: y_tl = [0.0, 0.5]
        let sensorRect = CGRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        // y_bl = 1 - 0.5 = 0.5 (upper 50% of Vision BL = y from 0.5 to 1.0)
        XCTAssertEqual(vision.minX,  0.0,  accuracy: 0.001)
        XCTAssertEqual(vision.minY,  0.5,  accuracy: 0.001, "y_bl = 1-0.5 = 0.5 (top half)")
        XCTAssertEqual(vision.width,  1.0, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.5, accuracy: 0.001)
    }

    func testTopLeftQuadrant_right() {
        // Portrait top-left: x=[0,0.5], y=[0,0.5]
        let sensorRect = CGRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        XCTAssertEqual(vision.minX,  0.0,  accuracy: 0.001, "left side of portrait")
        XCTAssertEqual(vision.minY,  0.5,  accuracy: 0.001, "top half: y_bl=0.5")
        XCTAssertEqual(vision.width,  0.5, accuracy: 0.001, "half width")
        XCTAssertEqual(vision.height, 0.5, accuracy: 0.001, "half height")
    }

    func testFullImage_right() {
        let sensorRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        XCTAssertEqual(vision.minX, 0, accuracy: 0.001)
        XCTAssertEqual(vision.minY, 0, accuracy: 0.001)
        XCTAssertEqual(vision.width,  1, accuracy: 0.001)
        XCTAssertEqual(vision.height, 1, accuracy: 0.001)
    }

    func testSubtitleRegionMatchesDeviceObservation() {
        // Device observation (2026-11-30):
        // Yellow region: x=[0.09..0.83], y_tl=[0.55..0.78 (approx)]
        // VisionROI before fix: (0.09, 0.50, 0.74, 0.29) ← WRONG (scanned upper half)
        // VisionROI after fix:  expected ≈ (0.09, 0.21, 0.74, 0.29) ✓
        let sensorRect = CGRect(x: 0.50, y: 0.09, width: 0.29, height: 0.74)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        // y_bl = 1 - (0.50 + 0.29) = 1 - 0.79 = 0.21
        XCTAssertEqual(vision.minX,  0.09, accuracy: 0.01)
        XCTAssertEqual(vision.minY,  0.21, accuracy: 0.02, "y_bl must be 0.21 (not 0.50)")
        XCTAssertEqual(vision.width,  0.74, accuracy: 0.01)
        XCTAssertEqual(vision.height, 0.29, accuracy: 0.01)
    }

    func testUpOrientation_bottomRegion() {
        let sensorRect = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.20)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .up)
        // y_bl = 1 - (0.75 + 0.20) = 0.05
        XCTAssertEqual(vision.minX, 0.1,  accuracy: 0.001)
        XCTAssertEqual(vision.minY, 0.05, accuracy: 0.001, "y_bl = 0.05 for bottom of image")
        XCTAssertEqual(vision.width,  0.8, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.20, accuracy: 0.001)
    }

    func testLandscapeHomeRight_up_bottomQuarter() {
        // UIInterfaceOrientation.landscapeRight (home/USB on RIGHT) → .up.
        // Subtitle region bottom 25% of screen → sensor (0, 0.75, 1, 0.25)
        let sensorRect = CGRect(x: 0.0, y: 0.75, width: 1.0, height: 0.25)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .up)
        XCTAssertEqual(vision.minX, 0.0, accuracy: 0.001)
        XCTAssertEqual(vision.minY, 0.0, accuracy: 0.001, "y_bl = 1-1.0 = 0")
        XCTAssertEqual(vision.width, 1.0, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.25, accuracy: 0.001)
    }

    func testLandscapeHomeLeft_down_bottomQuarter() {
        // UIInterfaceOrientation.landscapeLeft (home/USB on LEFT) → .down.
        // Sensor top strip is screen-bottom; ROI at bottom of upright image (y≈0).
        let sensorRect = CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.25)
        let vision = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .down)
        XCTAssertEqual(vision.minX, 0.0, accuracy: 0.001, "x = 1-maxX = 0")
        XCTAssertEqual(vision.minY, 0.0, accuracy: 0.001, "y = sensor.minY = 0 (bottom of upright)")
        XCTAssertEqual(vision.width, 1.0, accuracy: 0.001)
        XCTAssertEqual(vision.height, 0.25, accuracy: 0.001)
    }

    func testInterfaceLandscapeNamesMatchDeviceReality() {
        // Document the classic swap: device landscapeLeft ≠ interface landscapeLeft.
        XCTAssertEqual(
            CameraService.roiOrientation(forVideoRotationAngle: 0), .up,
            "0° recommended capture angle → home-right → .up"
        )
        XCTAssertEqual(
            CameraService.roiOrientation(forVideoRotationAngle: 180), .down,
            "180° → home-left → .down"
        )
        XCTAssertEqual(CameraService.sensorVisionOrientation(for: .landscapeRight), .up)
        XCTAssertEqual(CameraService.sensorVisionOrientation(for: .landscapeLeft), .down)
    }

    func testRoiOrientationMappingFromRotationAngle() {
        XCTAssertEqual(CameraService.roiOrientation(forVideoRotationAngle: 90), .right)
        XCTAssertEqual(CameraService.roiOrientation(forVideoRotationAngle: 0), .up)
        XCTAssertEqual(CameraService.roiOrientation(forVideoRotationAngle: 180), .down)
        XCTAssertEqual(CameraService.roiOrientation(forVideoRotationAngle: 270), .left)
        XCTAssertEqual(CameraService.sensorVisionOrientation(for: .portrait), .right)
        // UIInterfaceOrientation: landscapeRight = home on RIGHT → sensor-native .up
        XCTAssertEqual(CameraService.sensorVisionOrientation(for: .landscapeRight), .up)
        XCTAssertEqual(CameraService.sensorVisionOrientation(for: .landscapeLeft), .down)
    }

    func testOrientationRoundTrip_roiAndPreviewFrame() {
        // portrait (90°) → landscape (0°) → portrait (90°) must restore ROI mapping
        // and preview-layer frame to the portrait geometry.
        let angles: [Double] = [90, 0, 90]
        let rois = angles.map { CameraService.roiOrientation(forVideoRotationAngle: $0) }
        XCTAssertEqual(rois[0], .right)
        XCTAssertEqual(rois[1], .up)
        XCTAssertEqual(rois[2], .right, "Returning to portrait must restore .right ROI mapping")

        let portrait = CGRect(x: 0, y: 0, width: 393, height: 852)
        let landscape = CGRect(x: 0, y: 0, width: 852, height: 393)
        let (afterLandscape, afterPortrait) = CameraPreviewLayout.roundTripFrames(
            portrait: portrait, landscape: landscape
        )
        XCTAssertEqual(afterLandscape, landscape)
        XCTAssertEqual(afterPortrait, portrait,
                       "Preview layer frame must match portrait bounds after round-trip")

        // Negative control: a stale landscape frame must NOT equal portrait.
        XCTAssertNotEqual(afterLandscape, portrait)
    }

    func testSubtitleRegionMapsConsistently_allOrientations_negativeControl() {
        // Same screen-normalized subtitle region (bottom-ish band) must produce a
        // Vision ROI whose area stays in the lower half for portrait/.right and
        // for landscape/.up. Negative: a top-of-screen sensor rect must NOT land
        // in the same ROI as the bottom band.
        let bottomPortraitSensor = CGRect(x: 0.75, y: 0.1, width: 0.25, height: 0.8)
        let bottomVision = OCRService.visionROI(fromSensorRect: bottomPortraitSensor, orientation: .right)
        XCTAssertLessThan(bottomVision.midY, 0.5, "portrait bottom band → Vision lower half")

        let topPortraitSensor = CGRect(x: 0.0, y: 0.1, width: 0.25, height: 0.8)
        let topVision = OCRService.visionROI(fromSensorRect: topPortraitSensor, orientation: .right)
        XCTAssertGreaterThan(topVision.midY, 0.5, "portrait top band → Vision upper half")
        XCTAssertFalse(bottomVision.intersects(topVision.insetBy(dx: 0.05, dy: 0.05)),
                       "negative control: top and bottom portrait ROIs must not overlap meaningfully")

        let bottomLandscapeSensor = CGRect(x: 0.1, y: 0.75, width: 0.8, height: 0.25)
        let bottomL = OCRService.visionROI(fromSensorRect: bottomLandscapeSensor, orientation: .up)
        let topLandscapeSensor = CGRect(x: 0.1, y: 0.0, width: 0.8, height: 0.25)
        let topL = OCRService.visionROI(fromSensorRect: topLandscapeSensor, orientation: .up)
        XCTAssertLessThan(bottomL.midY, 0.5)
        XCTAssertGreaterThan(topL.midY, 0.5)
        XCTAssertFalse(bottomL.intersects(topL.insetBy(dx: 0.05, dy: 0.05)),
                       "negative control: landscape top/bottom ROIs must not overlap")
    }

    // MARK: - Landscape CVPixelBuffer test (production path)
    //
    // Physical camera output (back camera, portrait, .right orientation):
    //   sensorRect.minX = portrait_y_top (same direction)
    //   subtitle at portrait bottom (y_tl=0.75..1.0) → sensorRect.minX=0.75, maxX=1.0
    //   → landscape buffer x_pixels = 0.75*W .. W (RIGHT side)
    //   → visionROI = (0, 1-1.0, 1, 0.25) = (0, 0, 1, 0.25) ✓
    //
    // Positive: text at landscape x=1440..1920 (right = portrait bottom) MUST be found.
    // Negative: text at landscape x=0..480 (left = portrait TOP) MUST NOT be found.
    // No soft-pass / no XCTSkip: missing en-US or empty OCR → hard fail.

    func testLandscapeBuffer_positiveAndNegativeControl() async throws {
        // Hard-fail if en-US unavailable — no soft-pass, no skip.
        let supported = try VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision3
        )
        XCTAssertTrue(supported.contains("en-US"),
                      "en-US must be available for landscape ROI OCR test. Got: \(supported)")

        let sensorRect = CGRect(x: 0.75, y: 0.0, width: 0.25, height: 1.0)
        let visionROI = OCRService.visionROI(fromSensorRect: sensorRect, orientation: .right)
        XCTAssertEqual(visionROI, CGRect(x: 0, y: 0, width: 1, height: 0.25),
                       "visionROI must be bottom-25%")

        // ── POSITIVE: subtitle at landscape x=1440..1920 (right 25%) ────────
        let positiveImage = landscapeImageWithSubtitle(
            text: "Mandy: We should probably talk.",
            xCenter: 1680, yCenter: 540,
            width: 1920, height: 1080
        )
        let posBuffer = try makePixelBuffer(from: positiveImage)
        XCTAssertEqual(CVPixelBufferGetWidth(posBuffer), 1920)
        XCTAssertEqual(CVPixelBufferGetHeight(posBuffer), 1080)

        var foundText = ""
        for _ in 0..<3 {
            let r = try await recognizePixelBuffer(posBuffer, visionROI: visionROI)
            if let r, !r.text.isEmpty { foundText = r.text; break }
        }
        XCTAssertFalse(foundText.isEmpty,
                       "Positive: OCR must find subtitle at landscape x=1440..1920 (portrait bottom). " +
                       "visionROI=\(visionROI) buffer=1920x1080")

        let parsed = parseSubtitle(foundText)
        print("[ROITest+] text='\(foundText)' speaker=\(parsed.speaker ?? "nil")")
        if let speaker = parsed.speaker {
            XCTAssertGreaterThan(characterNameSimilarity(speaker, "Mandy"), 0.70,
                                 "Speaker should be Mandy, got '\(speaker)'")
        }

        // ── NEGATIVE: subtitle at landscape x=0..480 (left 25% = portrait TOP) ─
        let negativeImage = landscapeImageWithSubtitle(
            text: "Mandy: We should probably talk.",
            xCenter: 240, yCenter: 540,
            width: 1920, height: 1080
        )
        let negBuffer = try makePixelBuffer(from: negativeImage)

        var negText = ""
        for _ in 0..<3 {
            let r = try await recognizePixelBuffer(negBuffer, visionROI: visionROI)
            if let r, !r.text.isEmpty { negText = r.text; break }
        }
        XCTAssertTrue(negText.isEmpty,
                      "Negative control: subtitle at landscape left (portrait TOP) must NOT be " +
                      "found with visionROI=(0,0,1,0.25). Found: '\(negText)'")
        print("[ROITest-] negative control text='\(negText)' (expected empty)")
    }

    // MARK: - Helpers

    private func recognizePixelBuffer(_ buffer: CVPixelBuffer, visionROI: CGRect) async throws -> OCRResult? {
        try await withCheckedThrowingContinuation { cont in
            let ocrService = OCRService()
            ocrService.recognize(
                pixelBuffer: buffer,
                visionROI: visionROI,
                orientation: .right,
                language: "en-US"
            ) { result in
                cont.resume(returning: result)
            }
        }
    }

    /// Convert UIImage → BGRA CVPixelBuffer (same pixel format family as camera frames).
    private func makePixelBuffer(from image: UIImage) throws -> CVPixelBuffer {
        guard let cgImage = image.cgImage else {
            throw NSError(domain: "ROITest", code: 1, userInfo: [NSLocalizedDescriptionKey: "cgImage nil"])
        }
        let width = cgImage.width
        let height = cgImage.height
        var buffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer = buffer else {
            throw NSError(domain: "ROITest", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "CVPixelBufferCreate failed: \(status)"])
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width, height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            throw NSError(domain: "ROITest", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "CGContext create failed"])
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelBuffer
    }

    /// Generates a 1920×1080 landscape UIImage with text at (xCenter, yCenter),
    /// rotated 90° CW so it reads L-to-R after Vision's .right rotation.
    /// Uses scale=1 so the pixel buffer matches camera dimensions exactly
    /// (not 2×/3× retina-inflated).
    private func landscapeImageWithSubtitle(
        text: String, xCenter: CGFloat, yCenter: CGFloat,
        width: CGFloat = 1920, height: CGFloat = 1080
    ) -> UIImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            UIColor.black.setFill()
            // Dark bar only under the text's landscape-x strip so the negative
            // control doesn't get a misleading right-side bar.
            let barX = max(0, xCenter - width * 0.125)
            ctx.fill(CGRect(x: barX, y: 0, width: width * 0.25, height: height))

            ctx.cgContext.saveGState()
            ctx.cgContext.translateBy(x: xCenter, y: yCenter)
            ctx.cgContext.rotate(by: .pi / 2)  // 90° CW in UIKit Y-down
            let ns = text as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 52),
                .foregroundColor: UIColor.white,
            ]
            let ts = ns.size(withAttributes: attrs)
            ns.draw(at: CGPoint(x: -ts.width / 2, y: -ts.height / 2), withAttributes: attrs)
            ctx.cgContext.restoreGState()
        }
    }
}
