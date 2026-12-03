import XCTest
@testable import GameVoiceCore

final class AppleSpeechRateTests: XCTestCase {

    // Representative AVSpeech constants (iOS/macOS: min≈0, default≈0.5, max≈1).
    private let minRate: Float = 0.0
    private let defaultRate: Float = 0.5
    private let maxRate: Float = 1.0

    private func map(_ multiplier: Double) -> Float {
        AppleSpeechRate.utteranceRate(
            multiplier: multiplier,
            minimum: minRate,
            defaultRate: defaultRate,
            maximum: maxRate
        )
    }

    func testOneXEqualsDefault() {
        XCTAssertEqual(map(1.0), defaultRate, accuracy: 1e-5)
    }

    func testHalfXEqualsMinimum() {
        XCTAssertEqual(map(0.5), minRate, accuracy: 1e-5)
    }

    func testTwoXEqualsMaximum() {
        XCTAssertEqual(map(2.0), maxRate, accuracy: 1e-5)
    }

    func testClampsBelowRangeToHalfX() {
        XCTAssertEqual(map(0.1), map(0.5), accuracy: 1e-5)
    }

    func testClampsAboveRangeToTwoX() {
        XCTAssertEqual(map(5.0), map(2.0), accuracy: 1e-5)
    }

    func testPiecewiseBelowDefault() {
        // Midpoint of [0.5, 1.0] → midpoint of [min, default]
        XCTAssertEqual(map(0.75), 0.25, accuracy: 1e-5)
    }

    func testPiecewiseAboveDefault() {
        // Midpoint of [1.0, 2.0] → midpoint of [default, max]
        XCTAssertEqual(map(1.5), 0.75, accuracy: 1e-5)
    }

    func testMonotonicIncreasing() {
        let samples = stride(from: 0.5, through: 2.0, by: 0.1).map(map)
        for i in 1..<samples.count {
            XCTAssertGreaterThanOrEqual(samples[i], samples[i - 1] - 1e-6)
        }
    }

    func testResultAlwaysWithinBounds() {
        for m in stride(from: 0.0, through: 3.0, by: 0.25) {
            let r = map(m)
            XCTAssertGreaterThanOrEqual(r, minRate)
            XCTAssertLessThanOrEqual(r, maxRate)
        }
    }

    func testHandlesInvertedMinMaxSafely() {
        let r = AppleSpeechRate.utteranceRate(
            multiplier: 1.0,
            minimum: 1.0,
            defaultRate: 0.5,
            maximum: 0.0
        )
        XCTAssertEqual(r, 0.5, accuracy: 1e-5)
    }
}
