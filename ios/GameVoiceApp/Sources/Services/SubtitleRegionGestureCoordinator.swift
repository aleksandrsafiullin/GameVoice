import Foundation
import GameVoiceCore

/// Pure coordinator for subtitle-ROI drag/resize.
/// Draft lives in memory during the gesture; `endGesture()` commits exactly once.
struct SubtitleRegionGestureCoordinator: Equatable {
    private(set) var committed: SubtitleRegion
    private(set) var draft: SubtitleRegion?
    /// Baseline captured at gesture begin (move/resize deltas applied against this).
    private(set) var gestureBase: SubtitleRegion?
    /// Number of successful commits (DEBUG instrumentation / unit tests).
    private(set) var commitCount: Int = 0
    private(set) var isGestureActive: Bool = false

    init(committed: SubtitleRegion = .defaultRegion) {
        self.committed = committed
    }

    /// Region currently drawn: draft while dragging, else committed.
    var display: SubtitleRegion { draft ?? committed }

    mutating func beginGesture(from current: SubtitleRegion? = nil) {
        let start = current ?? display
        gestureBase = start
        draft = start
        isGestureActive = true
    }

    mutating func updateDraft(_ region: SubtitleRegion) {
        guard isGestureActive else { return }
        draft = Self.clamped(region)
    }

    /// Commits draft → committed. Returns the committed region.
    /// Calling end when no gesture is active is a no-op (commitCount unchanged).
    @discardableResult
    mutating func endGesture() -> SubtitleRegion {
        guard isGestureActive else { return committed }
        let final = Self.clamped(draft ?? gestureBase ?? committed)
        committed = final
        draft = nil
        gestureBase = nil
        isGestureActive = false
        commitCount += 1
        return committed
    }

    /// Cancel without committing (restores display to previous committed).
    mutating func cancelGesture() {
        draft = nil
        gestureBase = nil
        isGestureActive = false
    }

    // MARK: - Geometry helpers (normalized [0,1])

    static let minNormalizedSize: Double = 0.05

    static func clamped(_ r: SubtitleRegion) -> SubtitleRegion {
        var out = r
        out.width = max(minNormalizedSize, min(1.0, out.width))
        out.height = max(minNormalizedSize, min(1.0, out.height))
        out.x = max(0, min(1.0 - out.width, out.x))
        out.y = max(0, min(1.0 - out.height, out.y))
        return out
    }

    /// Move relative to `gestureBase` by normalized deltas.
    static func moved(base: SubtitleRegion, dNormX: Double, dNormY: Double) -> SubtitleRegion {
        var r = base
        r.x = base.x + dNormX
        r.y = base.y + dNormY
        return clamped(r)
    }

    /// Resize relative to `gestureBase` using edge deltas in normalized space.
    static func resized(
        base: SubtitleRegion,
        dLeft: Double = 0, dRight: Double = 0,
        dTop: Double = 0, dBottom: Double = 0
    ) -> SubtitleRegion {
        var r = base
        if dLeft != 0 {
            let newX = base.x + dLeft
            let newW = base.width - dLeft
            r.x = newX
            r.width = newW
        }
        if dRight != 0 {
            r.width = base.width + dRight
        }
        if dTop != 0 {
            let newY = base.y + dTop
            let newH = base.height - dTop
            r.y = newY
            r.height = newH
        }
        if dBottom != 0 {
            r.height = base.height + dBottom
        }
        return clamped(r)
    }
}
