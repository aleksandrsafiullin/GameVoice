import XCTest
import CoreImage
import UIKit
@testable import GameVoiceApp

final class OCRCropTests: XCTestCase {

    func testOrientedCrop_bottomBand_matchesVisionROIHeight() {
        let size = CGSize(width: 200, height: 400)
        // Force 1× so pixel size matches points (CI runners are often 2×/3×).
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            // Bottom 20% band (UIKit TL → Vision BL y=0..0.2)
            ctx.fill(CGRect(x: 0, y: size.height * 0.8, width: size.width, height: size.height * 0.2))
        }
        guard let cg = image.cgImage else {
            XCTFail("cgImage nil"); return
        }
        XCTAssertEqual(cg.width, 200)
        XCTAssertEqual(cg.height, 400)

        let roi = CGRect(x: 0, y: 0, width: 1, height: 0.20)
        guard let crop = OCRService.orientedCropCIImage(
            from: CIImage(cgImage: cg),
            visionROI: roi,
            orientation: .up
        ) else {
            XCTFail("crop nil"); return
        }

        XCTAssertEqual(crop.extent.width, 200, accuracy: 2)
        XCTAssertEqual(crop.extent.height, 80, accuracy: 2)
        XCTAssertEqual(crop.extent.origin.x, 0, accuracy: 0.5)
        XCTAssertEqual(crop.extent.origin.y, 0, accuracy: 0.5)
    }

    func testOrientedCrop_refusesEmptyROI() {
        let ci = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertNil(
            OCRService.orientedCropCIImage(from: ci, visionROI: .zero, orientation: .up)
        )
    }
}
