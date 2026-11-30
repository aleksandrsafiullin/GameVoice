import XCTest
@testable import GameVoiceCore

// MARK: - TextCleaner tests (Latin garbage filter, requireCyrillic=false)

final class TextCleanerTests: XCTestCase {

    // MARK: - Known OCR noise from device test at d9d824d

    func test29Apple_isGarbage() {
        // OCR noise: "29^APPLE" — only 1 real word, punctuation mixed
        XCTAssertTrue(isGarbage("29^APPLE", requireCyrillic: false),
                      "'29^APPLE' must be rejected as garbage (no 2 real words)")
    }

    func testVideoTimestamp_isGarbage() {
        // YouTube overlay: "GTA 6 - 100% Playthrough [PS5 Pro 4K] 2:04:38"
        // — contains a timestamp "2:04:38"
        XCTAssertTrue(isGarbage("GTA 6 - 100% Playthrough [PS5 Pro 4K] 2:04:38", requireCyrillic: false),
                      "String with timestamp must be rejected")
    }

    func testShortTimestampMixed_isGarbage() {
        // "5 Pro 2:04:38 GT Ja" — has real words but also a timestamp
        XCTAssertTrue(isGarbage("5 Pro 2:04:38 GT Ja", requireCyrillic: false),
                      "String mixing real words with timestamp must be rejected")
    }

    func testBulletNumber_isGarbage() {
        // "• 29^" — bullet point + number, no real words
        XCTAssertTrue(isGarbage("• 29^", requireCyrillic: false),
                      "'• 29^' must be rejected (no real words)")
    }

    func testBrowserTab_isGarbage() {
        // "29 APPLE" — only numbers and a single all-caps abbreviation; 1 real word
        XCTAssertTrue(isGarbage("29 APPLE", requireCyrillic: false),
                      "'29 APPLE' has only 1 real word, must be rejected")
    }

    func testPureNumbers_isGarbage() {
        XCTAssertTrue(isGarbage("12345", requireCyrillic: false))
        XCTAssertTrue(isGarbage("100", requireCyrillic: false))
    }

    func testShortTimestamp_isGarbage() {
        XCTAssertTrue(isGarbage("2:04", requireCyrillic: false))
        XCTAssertTrue(isGarbage("2:04:38", requireCyrillic: false))
    }

    // MARK: - Valid subtitle lines must pass

    func testEnglishSubtitle_notGarbage() {
        XCTAssertFalse(isGarbage("We should probably talk.", requireCyrillic: false))
        XCTAssertFalse(isGarbage("Wanna come inside?", requireCyrillic: false))
        XCTAssertFalse(isGarbage("Mandy: We should probably talk.", requireCyrillic: false))
        XCTAssertFalse(isGarbage("Get in the car now.", requireCyrillic: false))
    }

    func testSpanishSubtitle_notGarbage() {
        XCTAssertFalse(isGarbage("Nos vamos hoy.", requireCyrillic: false))
        XCTAssertFalse(isGarbage("Lucia: Nos vamos hoy.", requireCyrillic: false))
    }

    func testFrenchSubtitle_notGarbage() {
        XCTAssertFalse(isGarbage("Nous partons aujourd'hui.", requireCyrillic: false))
    }

    // MARK: - requireCyrillic=true (default) still rejects Latin-only

    func testLatinRejectedWhenCyrillicRequired() {
        XCTAssertTrue(isGarbage("Hello world", requireCyrillic: true))
        XCTAssertTrue(isGarbage("We should talk", requireCyrillic: true))
    }

    func testCyrillicPassesWhenRequired() {
        XCTAssertFalse(isGarbage("Привет мир", requireCyrillic: true))
        XCTAssertFalse(isGarbage("Лусия: Мы уезжаем.", requireCyrillic: true))
    }

    // MARK: - Edge cases

    func testEmptyString_isGarbage() {
        XCTAssertTrue(isGarbage("", requireCyrillic: false))
        XCTAssertTrue(isGarbage("  ", requireCyrillic: false))
    }

    func testSingleChar_isGarbage() {
        XCTAssertTrue(isGarbage("a", requireCyrillic: false))
    }
}
