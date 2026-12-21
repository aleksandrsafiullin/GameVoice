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

    // MARK: - Picker sort / filter / preset

    func testSortedForPicker_premiumFirst() {
        let v = [
            AppleVoiceInfo(identifier: "d", name: "Zed", language: "en", qualityRank: 1, gender: .unspecified),
            AppleVoiceInfo(identifier: "p", name: "Ann", language: "en", qualityRank: 3, gender: .female),
            AppleVoiceInfo(identifier: "e", name: "Bob", language: "en", qualityRank: 2, gender: .male),
            AppleVoiceInfo(identifier: "p2", name: "Zoe", language: "en", qualityRank: 3, gender: .female),
        ]
        let sorted = AppleVoiceAssigner.sortedForPicker(v)
        XCTAssertEqual(sorted.map(\.identifier), ["p", "p2", "e", "d"],
                       "premium > enhanced > default; within quality sort by name")
    }

    func testGenderFilter_excludesUnspecifiedFromMaleFemale() {
        let v = voices([
            ("com.apple.v.F", .female),
            ("com.apple.v.M", .male),
            ("com.apple.v.U", .unspecified),
        ])
        let all = AppleVoiceAssigner.filter(v, by: .all)
        XCTAssertEqual(all.count, 3)
        let males = AppleVoiceAssigner.filter(v, by: .male)
        XCTAssertEqual(males.map(\.identifier), ["com.apple.v.M"])
        let females = AppleVoiceAssigner.filter(v, by: .female)
        XCTAssertEqual(females.map(\.identifier), ["com.apple.v.F"])
        XCTAssertFalse(males.contains { $0.gender == .unspecified })
        XCTAssertFalse(females.contains { $0.gender == .unspecified })
    }

    func testBestVoice_prefersGenderThenQuality() {
        let v = [
            AppleVoiceInfo(identifier: "f-def", name: "FDef", language: "en", qualityRank: 1, gender: .female),
            AppleVoiceInfo(identifier: "f-prem", name: "FPrem", language: "en", qualityRank: 3, gender: .female),
            AppleVoiceInfo(identifier: "m-enh", name: "MEnh", language: "en", qualityRank: 2, gender: .male),
        ]
        let bestF = AppleVoiceAssigner.bestVoice(in: v, preferring: .female)
        XCTAssertEqual(bestF?.identifier, "f-prem")
        let bestM = AppleVoiceAssigner.bestVoice(in: v, preferring: .male)
        XCTAssertEqual(bestM?.identifier, "m-enh")
    }

    func testBestVoice_fallsBackWhenNoGenderMatch() {
        let v = [
            AppleVoiceInfo(identifier: "f1", name: "OnlyF", language: "en", qualityRank: 2, gender: .female),
        ]
        let bestM = AppleVoiceAssigner.bestVoice(in: v, preferring: .male)
        XCTAssertEqual(bestM?.identifier, "f1", "No male voice → fall back to best any gender")
    }

    func testGtaVIPreset_picksBestMaleFemaleAndDistinctNarrator() {
        let v = [
            AppleVoiceInfo(identifier: "f-prem", name: "FPrem", language: "en", qualityRank: 3, gender: .female),
            AppleVoiceInfo(identifier: "f-def", name: "FDef", language: "en", qualityRank: 1, gender: .female),
            AppleVoiceInfo(identifier: "m-enh", name: "MEnh", language: "en", qualityRank: 2, gender: .male),
            AppleVoiceInfo(identifier: "u-prem", name: "UPrem", language: "en", qualityRank: 3, gender: .unspecified),
        ]
        let preset = AppleVoiceAssigner.gtaVIApplePreset(voices: v)
        XCTAssertEqual(preset.lucia?.identifier, "f-prem")
        XCTAssertEqual(preset.jason?.identifier, "m-enh")
        // Narrator should be next-best distinct (u-prem has quality 3 and isn't used)
        XCTAssertEqual(preset.narrator?.identifier, "u-prem")
        XCTAssertNotEqual(preset.narrator?.identifier, preset.lucia?.identifier)
        XCTAssertNotEqual(preset.narrator?.identifier, preset.jason?.identifier)
    }

    func testGtaVIPreset_narratorFallsBackWhenOnlyTwoVoices() {
        let v = [
            AppleVoiceInfo(identifier: "f1", name: "F", language: "en", qualityRank: 3, gender: .female),
            AppleVoiceInfo(identifier: "m1", name: "M", language: "en", qualityRank: 3, gender: .male),
        ]
        let preset = AppleVoiceAssigner.gtaVIApplePreset(voices: v)
        XCTAssertEqual(preset.lucia?.identifier, "f1")
        XCTAssertEqual(preset.jason?.identifier, "m1")
        // No unused voice — narrator reuses best available (excluding fails → full pool)
        XCTAssertNotNil(preset.narrator)
    }
}
