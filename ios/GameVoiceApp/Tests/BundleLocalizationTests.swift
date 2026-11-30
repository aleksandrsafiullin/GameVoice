import XCTest
@testable import GameVoiceApp

/// Resolves localization against the **built app bundle**, not the source xcstrings.
/// Catches the xcodegen/String-Catalog gap where keys ship unresolved on device
/// (result == key) even though the catalog file exists in the repo.
final class BundleLocalizationTests: XCTestCase {

    private let requiredLangs = ["en", "ar", "es", "fr", "zh-Hans", "ru"]

    private var appBundle: Bundle { Bundle(for: AppViewModel.self) }

    func testAppBundleContainsLprojLocalizableStrings() {
        for lang in requiredLangs {
            let lproj = appBundle.path(forResource: lang, ofType: "lproj")
            XCTAssertNotNil(lproj, "Missing \(lang).lproj in app bundle \(appBundle.bundlePath)")
            let stringsPath = lproj.flatMap {
                Bundle(path: $0)?.path(forResource: "Localizable", ofType: "strings")
            }
            XCTAssertNotNil(stringsPath,
                            "Missing Localizable.strings in \(lang).lproj — " +
                            "run ios/scripts/export_localizations.py and ensure .lproj is in the app target")
        }
    }

    func testEveryCodeKeyResolvesInAllSixLanguages() throws {
        let keys = try Self.keysUsedInAppSources()
        XCTAssertFalse(keys.isEmpty, "No localization keys extracted from Sources")

        var failures: [String] = []
        for lang in requiredLangs {
            guard let lprojPath = appBundle.path(forResource: lang, ofType: "lproj"),
                  let langBundle = Bundle(path: lprojPath) else {
                failures.append("\(lang): lproj missing from app bundle")
                continue
            }
            for key in keys {
                let resolved = langBundle.localizedString(forKey: key, value: "<<<MISSING>>>", table: nil)
                if resolved == "<<<MISSING>>>" {
                    failures.append("\(lang): '\(key)' MISSING from Localizable.strings")
                } else if resolved == key {
                    // Classic symptom of catalog not shipped / key not in .strings
                    failures.append("\(lang): '\(key)' unresolved (result == key)")
                }
            }
        }
        XCTAssertTrue(
            failures.isEmpty,
            "Bundle localization failures (\(failures.count)):\n" +
            failures.prefix(30).joined(separator: "\n")
        )
    }

    func testDottedInfoAndTipKeysResolve() throws {
        let critical = [
            "setting.info.fps.title", "setting.info.fps.body",
            "setting.info.settle_delay.title", "setting.info.queue_mode.body",
            "tip.products.unavailable", "tip.products.unavailable.hint",
            "Debug overlay description", "Support the Author", "Retry",
        ]
        guard let enPath = appBundle.path(forResource: "en", ofType: "lproj"),
              let enBundle = Bundle(path: enPath) else {
            XCTFail("en.lproj missing from app bundle")
            return
        }
        for key in critical {
            let value = enBundle.localizedString(forKey: key, value: "<<<MISSING>>>", table: nil)
            XCTAssertNotEqual(value, "<<<MISSING>>>", "Missing key '\(key)'")
            XCTAssertNotEqual(value, key, "Unresolved key '\(key)' (result == key)")
        }
    }

    // MARK: - Key extraction (mirrors ios/scripts/check_localizations.py)

    private static func keysUsedInAppSources() throws -> [String] {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Tests/
            .deletingLastPathComponent() // GameVoiceApp/
            .appendingPathComponent("Sources")
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            throw NSError(domain: "BundleLocalizationTests", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot enumerate \(sources.path)"])
        }
        let localizedRE = try NSRegularExpression(
            pattern: #"(?:String\s*\(\s*localized\s*:\s*|NSLocalizedString\s*\(\s*)"([^"\\]*(?:\\.[^"\\]*)*)""#
        )
        let infoRE = try NSRegularExpression(
            pattern: #"(?:infoTitleKey|infoBodyKey|titleKey|bodyKey|labelKey)\s*:\s*"([^"\\]*(?:\\.[^"\\]*)*)""#
        )
        var keys = Set<String>()
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            let ns = text as NSString
            for re in [localizedRE, infoRE] {
                re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                    guard let match, match.numberOfRanges > 1,
                          let range = Range(match.range(at: 1), in: text) else { return }
                    keys.insert(decodeSwiftString(String(text[range])))
                }
            }
        }
        return keys.sorted()
    }

    private static func decodeSwiftString(_ s: String) -> String {
        // Decode \u{XXXX} escapes so "Loading products\u{2026}" matches catalog "…".
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i...].hasPrefix("\\u{"),
               let close = s[i...].firstIndex(of: "}") {
                let hexStart = s.index(i, offsetBy: 3)
                let hex = s[hexStart..<close]
                if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) {
                    out.append(Character(scalar))
                    i = s.index(after: close)
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }
}
