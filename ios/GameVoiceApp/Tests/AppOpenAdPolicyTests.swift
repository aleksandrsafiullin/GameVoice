import XCTest
@testable import GameVoiceApp

final class AppOpenAdPolicyTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testBlockedOnLaunchOneAndTwo() {
        for count in 1...2 {
            XCTAssertEqual(
                AppOpenAdPolicy.denyReason(
                    launchCount: count,
                    isAdFree: false,
                    isSessionRunning: false,
                    screenshotMode: false,
                    lastShownAt: nil,
                    now: now
                ),
                .launchCountTooLow
            )
        }
    }

    func testAllowedFromLaunchThree() {
        XCTAssertTrue(
            AppOpenAdPolicy.shouldShow(
                launchCount: 3,
                isAdFree: false,
                isSessionRunning: false,
                screenshotMode: false,
                lastShownAt: nil,
                now: now
            )
        )
    }

    func testBlockedWhenAdFree() {
        XCTAssertEqual(
            AppOpenAdPolicy.denyReason(
                launchCount: 10,
                isAdFree: true,
                isSessionRunning: false,
                screenshotMode: false,
                lastShownAt: nil,
                now: now
            ),
            .adFree
        )
    }

    func testBlockedWhileSessionRunning() {
        XCTAssertEqual(
            AppOpenAdPolicy.denyReason(
                launchCount: 10,
                isAdFree: false,
                isSessionRunning: true,
                screenshotMode: false,
                lastShownAt: nil,
                now: now
            ),
            .sessionRunning
        )
    }

    func testBlockedInScreenshotMode() {
        XCTAssertEqual(
            AppOpenAdPolicy.denyReason(
                launchCount: 10,
                isAdFree: false,
                isSessionRunning: false,
                screenshotMode: true,
                lastShownAt: nil,
                now: now
            ),
            .screenshotMode
        )
    }

    func testFrequencyCapWithinFourMinutes() {
        let last = now.addingTimeInterval(-120) // 2 min ago
        XCTAssertEqual(
            AppOpenAdPolicy.denyReason(
                launchCount: 10,
                isAdFree: false,
                isSessionRunning: false,
                screenshotMode: false,
                lastShownAt: last,
                now: now
            ),
            .frequencyCapped
        )
    }

    func testFrequencyCapAllowsAfterFourMinutes() {
        let last = now.addingTimeInterval(-4 * 60)
        XCTAssertTrue(
            AppOpenAdPolicy.shouldShow(
                launchCount: 10,
                isAdFree: false,
                isSessionRunning: false,
                screenshotMode: false,
                lastShownAt: last,
                now: now
            )
        )
    }

    func testScreenshotModeTakesPrecedenceOverOtherGates() {
        // Even with low launch count, screenshot is the reported reason (first gate).
        XCTAssertEqual(
            AppOpenAdPolicy.denyReason(
                launchCount: 1,
                isAdFree: true,
                isSessionRunning: true,
                screenshotMode: true,
                lastShownAt: now,
                now: now
            ),
            .screenshotMode
        )
    }

    func testStoreIncrementsLaunchCount() {
        let name = "AppOpenAdPolicyTests.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name) }
        AppOpenAdStore.reset(defaults: suite)
        XCTAssertEqual(AppOpenAdStore.recordColdLaunch(defaults: suite), 1)
        XCTAssertEqual(AppOpenAdStore.recordColdLaunch(defaults: suite), 2)
        XCTAssertEqual(AppOpenAdStore.launchCount(defaults: suite), 2)
        AppOpenAdStore.markShown(at: now, defaults: suite)
        XCTAssertEqual(AppOpenAdStore.lastShownAt(defaults: suite)?.timeIntervalSince1970, now.timeIntervalSince1970)
    }
}
