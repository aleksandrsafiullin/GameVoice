import Foundation

// MARK: - Speaker label parser for Russian game subtitles
// GTA VI format: "Лусия: Мы уезжаем сегодня."
// Output: (speaker: "Лусия", text: "Мы уезжаем сегодня.")
// Lines without a label → speaker = nil

public struct ParsedSubtitle: Equatable {
    public let speaker: String?   // nil when no leading label was detected
    public let text: String       // subtitle text with the label stripped

    public init(speaker: String?, text: String) {
        self.speaker = speaker
        self.text = text
    }
}

// MARK: - Public API

/// Parse a raw OCR subtitle line into optional speaker + text.
public func parseSubtitle(_ raw: String) -> ParsedSubtitle {
    let trimmed = raw.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return ParsedSubtitle(speaker: nil, text: raw) }

    // Scan for the first colon-like character (`:` or `;` as OCR jitter).
    // Split on the first occurrence, check whether the left side is a valid label.
    guard let colonRange = firstColonLikeRange(in: trimmed) else {
        return ParsedSubtitle(speaker: nil, text: trimmed)
    }
    let labelCandidate = String(trimmed[trimmed.startIndex..<colonRange.lowerBound])
        .trimmingCharacters(in: .whitespaces)
    let textAfterColon = String(trimmed[colonRange.upperBound...])
        .trimmingCharacters(in: .whitespaces)

    guard isValidSpeakerLabel(labelCandidate), textAfterColon.count >= 2 else {
        return ParsedSubtitle(speaker: nil, text: trimmed)
    }
    return ParsedSubtitle(speaker: labelCandidate, text: textAfterColon)
}

/// Split multi-line OCR into speaker blocks.
/// Drops garbage lines; a line WITHOUT a `Speaker:` prefix is merged into the
/// previous speaker's text (continuation). A new labeled line starts a new block.
/// Order is top-to-bottom (same as OCR join order).
public func parseSubtitleLines(_ raw: String, requireCyrillic: Bool = true) -> [ParsedSubtitle] {
    let cleaned = cleanRussianText(raw)
    guard !cleaned.isEmpty else { return [] }
    let lines = cleaned
        .components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .filter { !isGarbage($0, requireCyrillic: requireCyrillic) }

    var results: [ParsedSubtitle] = []
    for line in lines {
        let parsed = parseSubtitle(line)
        if parsed.speaker == nil, let lastIndex = results.indices.last {
            // Continuation of the previous speaker block
            let prev = results[lastIndex]
            let joined = prev.text.isEmpty ? parsed.text : prev.text + " " + parsed.text
            results[lastIndex] = ParsedSubtitle(speaker: prev.speaker, text: joined)
        } else {
            results.append(parsed)
        }
    }
    return results
}

// MARK: - Name normalization (for deduplication and fuzzy matching)

/// Canonical form: lowercase, ё→е, collapse whitespace, strip punctuation.
public func normalizeCharacterName(_ name: String) -> String {
    var s = name.lowercased()
    s = s.replacingOccurrences(of: "ё", with: "е")
    // Collapse whitespace
    s = s.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
    // Strip trailing/leading dots and punctuation used in abbreviated names (keep internal .)
    let strip = CharacterSet(charactersIn: ".,!?;:—- ")
    s = s.trimmingCharacters(in: strip)
    return s
}

/// Rough similarity in [0,1] between two normalized speaker names.
/// Uses character-level edit distance relative to the longer string.
public func characterNameSimilarity(_ a: String, _ b: String) -> Double {
    let na = normalizeCharacterName(a)
    let nb = normalizeCharacterName(b)
    if na == nb { return 1.0 }
    if na.isEmpty || nb.isEmpty { return 0.0 }
    let dist = levenshteinDistance(Array(na), Array(nb))
    let maxLen = max(na.count, nb.count)
    return 1.0 - Double(dist) / Double(maxLen)
}

/// Returns true if `a` and `b` refer to the same speaker (similarity ≥ threshold).
public func isSameSpeaker(_ a: String?, _ b: String?, threshold: Double = 0.80) -> Bool {
    switch (a, b) {
    case (nil, nil): return true
    case (let x?, let y?): return characterNameSimilarity(x, y) >= threshold
    default: return false
    }
}

// MARK: - Internals

private func firstColonLikeRange(in s: String) -> Range<String.Index>? {
    for idx in s.indices {
        let ch = s[idx]
        // ASCII colon, semicolon (OCR jitter), or full-width colon ： (U+FF1A, common in Chinese)
        if ch == ":" || ch == ";" || ch == "\u{FF1A}" {
            return idx..<s.index(after: idx)
        }
    }
    return nil
}

/// Public plausibility check used by VoiceMapping unknown-speaker recording
/// and by the subtitle label parser. Rejects OCR fragments like "ия".
public func isPlausibleSpeakerName(_ label: String) -> Bool {
    isValidSpeakerLabel(label)
}

private let speakerNameJoiners: Set<Character> = ["'", "’", "‘", "ʼ", "＇", "-", "‐", "‑"]

/// A valid speaker label is:
/// - Letters with optional apostrophes or hyphens between them
/// - Optional trailing `.` on abbreviated words
/// - 1–3 words (CJK may be a single contiguous glyph run)
/// - Min length: 3 letters for Latin/Cyrillic/Arabic; 2 glyphs for CJK
/// - Not a known OCR/common-word fragment
/// - Total ≤ 40 characters
private func isValidSpeakerLabel(_ label: String) -> Bool {
    let trimmed = label.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, trimmed.count <= 40 else { return false }

    let words = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
    guard words.count >= 1, words.count <= 3 else { return false }

    let letterSet = CharacterSet.letters
    var letterCount = 0
    var cjkCount = 0
    for word in words {
        guard word.count <= 20 else { return false }
        let core = word.hasSuffix(".") ? String(word.dropLast()) : word
        guard !core.isEmpty else { return false }
        let parts = core.split(omittingEmptySubsequences: false) { speakerNameJoiners.contains($0) }
        for part in parts {
            guard !part.isEmpty else { return false }
            for scalar in part.unicodeScalars {
                guard letterSet.contains(scalar) else { return false }
                letterCount += 1
                if isCJKScalar(scalar) { cjkCount += 1 }
            }
        }
    }
    guard letterCount > 0 else { return false }

    // CJK names are often 2–3 characters; Latin/Cyrillic/Arabic need ≥ 3 letters.
    if cjkCount == letterCount {
        if letterCount < 2 { return false }
    } else if letterCount < 3 {
        return false
    }

    let normalized = normalizeCharacterName(trimmed)
    if rejectedSpeakerFragments.contains(normalized) { return false }
    return true
}

private let rejectedSpeakerFragments: Set<String> = [
    // Common OCR leftovers / morphology fragments mistaken for names
    "ия", "ии", "ой", "ая", "ый", "ое", "ые", "ам", "ом", "ем",
    "the", "and", "for", "with", "from", "that", "this",
    "el", "la", "los", "las", "del", "una", "uno",
    "le", "la", "les", "des", "une",
]

private func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
    let v = scalar.value
    return (0x4E00...0x9FFF).contains(v)      // CJK Unified
        || (0x3400...0x4DBF).contains(v)      // CJK Ext A
        || (0x3040...0x30FF).contains(v)      // Hiragana / Katakana
        || (0xAC00...0xD7AF).contains(v)      // Hangul
}

// MARK: - Levenshtein distance

private func levenshteinDistance(_ a: [Character], _ b: [Character]) -> Int {
    let m = a.count, n = b.count
    if m == 0 { return n }
    if n == 0 { return m }
    var prev = Array(0...n)
    var curr = [Int](repeating: 0, count: n + 1)
    for i in 1...m {
        curr[0] = i
        for j in 1...n {
            if a[i-1] == b[j-1] {
                curr[j] = prev[j-1]
            } else {
                curr[j] = 1 + min(prev[j-1], prev[j], curr[j-1])
            }
        }
        prev = curr
    }
    return prev[n]
}
