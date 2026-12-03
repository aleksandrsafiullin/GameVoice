import Foundation
import CoreGraphics

/// Post-filters Vision text observations to the subtitle ROI.
///
/// `VNRecognizeTextRequest.regionOfInterest` is best-effort — on dense HUD /
/// dialog-list frames Vision still returns lines whose boxes sit outside the
/// ROI. Acceptance: only speak text whose bounding box lies inside the region.
enum OCRObservationFilter {
    /// Keep observations whose bounding-box center lies inside `roi`
    /// (Vision space: normalized, bottom-left origin, full-image coords).
    ///
    /// Production OCR crops to the ROI before Vision, so this filter is a
    /// safety net for full-frame / leaked detections. Prefer center-inside so
    /// dialog-list neighbors whose boxes only graze the band are dropped.
    static func filter(
        boundingBoxes: [CGRect],
        texts: [String],
        confidences: [Float],
        roi: CGRect
    ) -> (texts: [String], confidences: [Float], boxes: [CGRect]) {
        precondition(boundingBoxes.count == texts.count)
        precondition(texts.count == confidences.count)
        let region = sanitizedROI(roi)
        var outTexts: [String] = []
        var outConf: [Float] = []
        var outBoxes: [CGRect] = []
        for i in boundingBoxes.indices {
            let box = boundingBoxes[i].standardized
            guard isInsideROI(box: box, roi: region) else { continue }
            outTexts.append(texts[i])
            outConf.append(confidences[i])
            outBoxes.append(box)
        }
        return (outTexts, outConf, outBoxes)
    }

    /// True when the observation box belongs to the ROI (full-image coords).
    /// Requires the box center inside the ROI (drops dialog-list neighbors).
    static func isInsideROI(box: CGRect, roi: CGRect) -> Bool {
        let region = sanitizedROI(roi)
        guard region.width > 0, region.height > 0 else { return false }
        let center = CGPoint(x: box.midX, y: box.midY)
        return region.contains(center)
    }

    /// Clamp to unit square; empty/null input yields `.null` (caller must not
    /// feed that to Vision — empty ROI means “whole image”).
    static func sanitizedROI(_ roi: CGRect) -> CGRect {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let clipped = roi.standardized.intersection(unit)
        if clipped.isNull || clipped.isEmpty { return .null }
        return clipped
    }
}
