import XCTest
import GameVoiceCore
@testable import GameVoiceApp

final class SubtitleRegionGestureCoordinatorTests: XCTestCase {

    func testCommitHappensOncePerGestureEnd_notPerUpdate() {
        var coord = SubtitleRegionGestureCoordinator(
            committed: SubtitleRegion(x: 0.1, y: 0.7, width: 0.8, height: 0.2)
        )
        XCTAssertEqual(coord.commitCount, 0)

        coord.beginGesture()
        for i in 0..<30 {
            let dx = Double(i) * 0.001
            let next = SubtitleRegionGestureCoordinator.moved(
                base: coord.gestureBase!,
                dNormX: dx,
                dNormY: 0
            )
            coord.updateDraft(next)
            XCTAssertEqual(coord.commitCount, 0, "updates must not commit")
            XCTAssertTrue(coord.isGestureActive)
        }

        let committed = coord.endGesture()
        XCTAssertEqual(coord.commitCount, 1)
        XCTAssertFalse(coord.isGestureActive)
        XCTAssertEqual(committed.x, coord.committed.x, accuracy: 1e-9)
        XCTAssertNil(coord.draft)

        // Second gesture → commitCount 2
        coord.beginGesture()
        coord.updateDraft(SubtitleRegionGestureCoordinator.moved(
            base: coord.gestureBase!, dNormX: -0.02, dNormY: 0.01
        ))
        _ = coord.endGesture()
        XCTAssertEqual(coord.commitCount, 2)
    }

    func testEndWithoutBeginDoesNotCommit() {
        var coord = SubtitleRegionGestureCoordinator(committed: .defaultRegion)
        _ = coord.endGesture()
        XCTAssertEqual(coord.commitCount, 0)
    }

    func testCancelDoesNotCommit() {
        var coord = SubtitleRegionGestureCoordinator(committed: .defaultRegion)
        coord.beginGesture()
        coord.updateDraft(SubtitleRegion(x: 0.2, y: 0.2, width: 0.5, height: 0.2))
        coord.cancelGesture()
        XCTAssertEqual(coord.commitCount, 0)
        XCTAssertEqual(coord.display, .defaultRegion)
    }

    func testResizeUsesBaseNotCumulativeAbsolute() {
        let base = SubtitleRegion(x: 0.2, y: 0.2, width: 0.4, height: 0.3)
        // Two "onChanged" deltas from the same gesture start (translation grows).
        let mid = SubtitleRegionGestureCoordinator.resized(base: base, dRight: 0.05, dBottom: 0.05)
        let end = SubtitleRegionGestureCoordinator.resized(base: base, dRight: 0.10, dBottom: 0.10)
        XCTAssertEqual(mid.width, 0.45, accuracy: 1e-9)
        XCTAssertEqual(end.width, 0.50, accuracy: 1e-9)
        XCTAssertEqual(end.height, 0.40, accuracy: 1e-9)
    }

    func testClampedKeepsMinSizeAndBounds() {
        let huge = SubtitleRegionGestureCoordinator.clamped(
            SubtitleRegion(x: -1, y: -1, width: 3, height: 3)
        )
        XCTAssertEqual(huge.x, 0, accuracy: 1e-9)
        XCTAssertEqual(huge.y, 0, accuracy: 1e-9)
        XCTAssertEqual(huge.width, 1, accuracy: 1e-9)
        XCTAssertEqual(huge.height, 1, accuracy: 1e-9)

        let tiny = SubtitleRegionGestureCoordinator.clamped(
            SubtitleRegion(x: 0.5, y: 0.5, width: 0.01, height: 0.01)
        )
        XCTAssertGreaterThanOrEqual(tiny.width, SubtitleRegionGestureCoordinator.minNormalizedSize)
        XCTAssertGreaterThanOrEqual(tiny.height, SubtitleRegionGestureCoordinator.minNormalizedSize)
    }

    /// Model path: many draft updates + one end → exactly one `commitSubtitleRegion`.
    @MainActor
    func testAppViewModelCommitOncePerGestureEnd() {
        let vm = AppViewModel()
        let before = vm.subtitleRegionCommitCount
        var coord = SubtitleRegionGestureCoordinator(committed: vm.settings.subtitleRegion)

        coord.beginGesture()
        for i in 0..<40 {
            let next = SubtitleRegionGestureCoordinator.moved(
                base: coord.gestureBase!,
                dNormX: Double(i) * 0.0005,
                dNormY: Double(i) * -0.0003
            )
            coord.updateDraft(next)
            // UI drafts only — shared model untouched during gesture.
            XCTAssertEqual(vm.subtitleRegionCommitCount, before)
        }

        let final = coord.endGesture()
        vm.commitSubtitleRegion(final)

        XCTAssertEqual(coord.commitCount, 1)
        XCTAssertEqual(vm.subtitleRegionCommitCount, before + 1)
        XCTAssertEqual(vm.settings.subtitleRegion, final)
    }
}

// MARK: - ROI handle hit-testing (resize must win over move)

final class ROIHandleHitTestTests: XCTestCase {
    private let rect = CGRect(x: 100, y: 200, width: 200, height: 100)

    func testCornersWinOverEdgesAndMove() {
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 100, y: 200), rect: rect),
            .topLeft
        )
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 300, y: 200), rect: rect),
            .topRight
        )
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 100, y: 300), rect: rect),
            .bottomLeft
        )
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 300, y: 300), rect: rect),
            .bottomRight
        )
    }

    func testCornerHitAreaIsAtLeast44pt() {
        // 20pt off the corner still inside 44pt handle.
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 100 - 20, y: 200 - 20), rect: rect),
            .topLeft
        )
    }

    func testEdgeMidpointsResize() {
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 200, y: 200), rect: rect),
            .top
        )
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 200, y: 300), rect: rect),
            .bottom
        )
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 100, y: 250), rect: rect),
            .left
        )
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 300, y: 250), rect: rect),
            .right
        )
    }

    func testInteriorIsMove() {
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 200, y: 250), rect: rect),
            .move
        )
    }

    func testOutsideIsNone() {
        XCTAssertEqual(
            SubtitleRegionOverlay.hitTest(point: CGPoint(x: 10, y: 10), rect: rect),
            .none
        )
    }
}
