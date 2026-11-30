import XCTest
@testable import GameVoiceCore

final class AppleVoiceAssignerTests: XCTestCase {

    private func voices(_ ids: [(String, AppleVoiceGenderHint)]) -> [AppleVoiceInfo] {
        ids.enumerated().map { i, pair in
            AppleVoiceInfo(
                identifier: pair.0,
                name: "Voice\(i)",
                language: "ru-RU",
                qualityRank: 1,
                gender: pair.1
            )
        }
    }

    func testIsConcreteIdentifier() {
        XCTAssertTrue(AppleVoiceAssigner.isConcreteIdentifier("com.apple.voice.compact.ru-RU.Milena"))
        XCTAssertFalse(AppleVoiceAssigner.isConcreteIdentifier("female_ru"))
        XCTAssertFalse(AppleVoiceAssigner.isConcreteIdentifier("male_ru"))
    }

    func testRoundRobin_threeNames_threeVoices_distinct() {
        let v = voices([
            ("com.apple.v.A", .female),
            ("com.apple.v.B", .male),
            ("com.apple.v.C", .female),
        ])
        let names = ["bert", "hank", "mandy"]
        let assigned = AppleVoiceAssigner.assign(names: names, voices: v)
        XCTAssertEqual(assigned.count, 3)
        let ids = Set(assigned.values)
        XCTAssertEqual(ids.count, 3, "3 names with ≥3 voices must get distinct identifiers")
    }

    func testRoundRobin_genderPreference() throws {
        let v = voices([
            ("com.apple.v.F1", .female),
            ("com.apple.v.M1", .male),
            ("com.apple.v.F2", .female),
        ])
        let assigned = AppleVoiceAssigner.assign(
            names: ["lucia", "jason"],
            genderHints: ["lucia": .female, "jason": .male],
            voices: v
        )
        // Jason must get the only male voice
        XCTAssertEqual(assigned["jason"], "com.apple.v.M1")
        // Lucia must get a female voice
        let luciaID = try XCTUnwrap(assigned["lucia"])
        let luciaVoice = try XCTUnwrap(v.first { $0.identifier == luciaID })
        XCTAssertEqual(luciaVoice.gender, .female)
    }

    func testRoundRobin_deterministic() {
        let v = voices([
            ("com.apple.v.A", .unspecified),
            ("com.apple.v.B", .unspecified),
            ("com.apple.v.C", .unspecified),
        ])
        let a1 = AppleVoiceAssigner.assign(names: ["x", "y", "z"], voices: v)
        let a2 = AppleVoiceAssigner.assign(names: ["z", "x", "y"], voices: v)
        XCTAssertEqual(a1, a2, "Assignment must be deterministic regardless of input order")
    }

    func testGenderHintFromSoftID() {
        XCTAssertEqual(AppleVoiceAssigner.genderHint(from: "female_ru"), .female)
        XCTAssertEqual(AppleVoiceAssigner.genderHint(from: "male_en"), .male)
        XCTAssertEqual(AppleVoiceAssigner.genderHint(from: "com.apple.voice.x"), .unspecified)
    }
}
