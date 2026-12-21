import Foundation

// MARK: - Text cleaning for Russian subtitle OCR output

private let stripCharsPattern: String = {
    // Keep: Cyrillic, combining marks, Latin, digits, common punctuation
    "[^\u{0400}-\u{04FF}\u{0300}-\u{036F}a-zA-Z0-9\\s.,!?;:\\-‐‑—«»\"'’‘ʼ＇()…\n]"
}()

private let stripCharsRegex = try! NSRegularExpression(pattern: stripCharsPattern)
private let whitespaceRegex = try! NSRegularExpression(pattern: "[^\\S\n]+")
private let multiNewlineRegex = try! NSRegularExpression(pattern: "\\n{3,}")

public func cleanRussianText(_ text: String) -> String {
    guard !text.isEmpty else { return "" }
    var t = text
    t = t.replacingOccurrences(of: "\r\n", with: "\n")
    t = t.replacingOccurrences(of: "\r", with: "\n")
    t = t.replacingOccurrences(of: "\u{2013}", with: "\u{2014}")
    let range = NSRange(t.startIndex..., in: t)
    t = stripCharsRegex.stringByReplacingMatches(in: t, range: range, withTemplate: "")
    let r2 = NSRange(t.startIndex..., in: t)
    t = whitespaceRegex.stringByReplacingMatches(in: t, range: r2, withTemplate: " ")
    let r3 = NSRange(t.startIndex..., in: t)
    t = multiNewlineRegex.stringByReplacingMatches(in: t, range: r3, withTemplate: "\n\n")
    let lines = t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    return lines.joined(separator: "\n")
}

public func normalizeForCompare(_ text: String) -> String {
    guard !text.isEmpty else { return "" }
    var t = text.lowercased()
    // Cyrillic OCR jitter: ё (U+0451) → е (U+0435)
    t = t.replacingOccurrences(of: "\u{0451}", with: "\u{0435}")
    // Normalize dashes (em/en/minus/hyphen) to a single hyphen
    for dash in ["\u{2014}", "\u{2013}", "\u{2212}", "\u{2012}"] {
        t = t.replacingOccurrences(of: dash, with: "-")
    }
    // Strip quotes / apostrophes (OCR often swaps these)
    for q in ["«", "»", "\"", "'", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "`"] {
        t = t.replacingOccurrences(of: q, with: "")
    }
    // Collapse all whitespace including newlines
    t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    // Strip leading/trailing punctuation
    let strip = CharacterSet(charactersIn: ".,!?;:—-()… ")
    t = t.trimmingCharacters(in: strip)
    return t
}

public func hasCyrillic(_ text: String) -> Bool {
    text.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
}

private let garbagePatterns: [NSRegularExpression] = [
    try! NSRegularExpression(pattern: "^\\d+$"),
    try! NSRegularExpression(pattern: "^[^\\w]+$"),
    try! NSRegularExpression(pattern: "^\\s*$"),
]

private let timestampPattern = try! NSRegularExpression(pattern: #"\b\d{1,2}:\d{2}(:\d{2})?\b"#)
// A "real word" is a letter-only sequence of length ≥ 2
private let realWordPattern = try! NSRegularExpression(pattern: "[\\p{L}]{2,}")

public func isGarbage(_ text: String, requireCyrillic: Bool = true) -> Bool {
    guard !text.isEmpty else { return true }
    let stripped = text.trimmingCharacters(in: .whitespaces)
    guard stripped.count >= 2 else { return true }

    if requireCyrillic && !hasCyrillic(stripped) { return true }

    let range = NSRange(stripped.startIndex..., in: stripped)
    for pat in garbagePatterns {
        if pat.firstMatch(in: stripped, range: range) != nil { return true }
    }

    let alphaCount = stripped.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
    if stripped.count > 3 && Double(alphaCount) / Double(stripped.count) < 0.35 {
        return true
    }

    // ── Additional filters for non-Cyrillic (Latin/Arabic/Chinese) text ──────
    // These catch OCR noise like "29^APPLE", "5 Pro 2:04:38 GT Ja", "• 29^".
    if !requireCyrillic {
        // Require ≥ 2 real words (letter-only sequences of length ≥ 2)
        let wordMatches = realWordPattern.matches(in: stripped, range: range)
        if wordMatches.count < 2 { return true }

        // Reject text containing a timestamp-like pattern (e.g. "2:04:38")
        if timestampPattern.firstMatch(in: stripped, range: range) != nil { return true }

        // Stricter letter ratio for Latin-script text
        if stripped.count > 3 && Double(alphaCount) / Double(stripped.count) < 0.50 {
            return true
        }
    }

    return false
}
