import XCTest
@testable import GameVoiceCore

final class SentenceSplitterTests: XCTestCase {
    func testSplitKeepsTerminators() {
        let parts = splitSubtitleSentences("One. Two! Three?")
        XCTAssertEqual(parts, ["One.", "Two!", "Three?"])
    }

    func testSplitKeepsTrailingFragment() {
        let parts = splitSubtitleSentences("Hello there")
        XCTAssertEqual(parts, ["Hello there"])
        XCTAssertFalse(sentenceEndsWithTerminator(parts[0]))
    }

    func testGrowthSuffixStripsSpokenPrefix() {
        let spoken = "Ага— Э-э, я приехал за Люсией Каминос."
        let full = "Ага— Э-э, я приехал за Люсией Каминос. Её должны выпустить сегодня."
        let suffix = growthSuffix(spoken: spoken, full: full)
        XCTAssertEqual(suffix, "Её должны выпустить сегодня.")
    }

    func testGrowthSuffixNilWhenEqual() {
        let s = "Same line."
        XCTAssertNil(growthSuffix(spoken: s, full: s))
    }
}
