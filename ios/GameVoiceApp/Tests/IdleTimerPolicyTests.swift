import XCTest
@testable import GameVoiceApp

final class IdleTimerPolicyTests: XCTestCase {

    func testDisabledOnlyWhenSessionRunningAndForeground() {
        XCTAssertTrue(
            IdleTimerPolicy.shouldDisableIdleTimer(isSessionRunning: true, isForeground: true)
        )
    }

    func testEnabledWhenSessionStoppedInForeground() {
        XCTAssertFalse(
            IdleTimerPolicy.shouldDisableIdleTimer(isSessionRunning: false, isForeground: true)
        )
    }

    func testEnabledWhenSessionRunningInBackground() {
        XCTAssertFalse(
            IdleTimerPolicy.shouldDisableIdleTimer(isSessionRunning: true, isForeground: false)
        )
    }

    func testEnabledWhenStoppedAndBackground() {
        XCTAssertFalse(
            IdleTimerPolicy.shouldDisableIdleTimer(isSessionRunning: false, isForeground: false)
        )
    }

    /// Injected setter — no UIKit. One apply call → one write of the policy result.
    func testApplyUsesInjectedSetter() {
        var written: [Bool] = []
        IdleTimerPolicy.apply(
            isSessionRunning: true,
            isForeground: true,
            setDisabled: { written.append($0) }
        )
        XCTAssertEqual(written, [true])

        written.removeAll()
        IdleTimerPolicy.apply(
            isSessionRunning: false,
            isForeground: true,
            setDisabled: { written.append($0) }
        )
        XCTAssertEqual(written, [false])

        written.removeAll()
        IdleTimerPolicy.apply(
            isSessionRunning: true,
            isForeground: false,
            setDisabled: { written.append($0) }
        )
        XCTAssertEqual(written, [false])
    }

    @MainActor
    func testControllerAppliesOnSessionAndSceneTransitions() {
        var written: [Bool] = []
        let controller = IdleTimerController(setDisabled: { written.append($0) })

        // Cold: not running, assume foreground — idle timer stays enabled.
        controller.updateScenePhase(.active)
        XCTAssertEqual(written.last, false)

        written.removeAll()
        controller.updateSession(running: true)
        XCTAssertEqual(written, [true], "session start in foreground disables idle timer")

        written.removeAll()
        controller.updateScenePhase(.background)
        XCTAssertEqual(written, [false], "background restores idle timer")

        written.removeAll()
        controller.updateScenePhase(.active)
        XCTAssertEqual(written, [true], "return to foreground with session still running")

        written.removeAll()
        controller.updateSession(running: false)
        XCTAssertEqual(written, [false], "stop restores idle timer")

        // Settings / idle camera screen: session off → no disable.
        written.removeAll()
        controller.updateScenePhase(.active)
        XCTAssertTrue(written.isEmpty || written == [false])
    }
}
