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

/// A valid speaker label is:
/// - 1–3 words
/// - Each word ≤ 20 characters
/// - Total label length ≤ 35 characters
/// - Words consist of letters (Cyrillic or Latin) and optionally a trailing dot (abbreviated)
/// - Must contain at least one letter
private func isValidSpeakerLabel(_ label: String) -> Bool {
    guard !label.isEmpty, label.count <= 40 else { return false }
    // Arabic / Chinese names may not split on whitespace the same way.
    // For Arabic RTL text, the name appears before the colon in memory order.
    // Split on whitespace; for scripts without spaces between words (Chinese),
    // the whole label before the colon is one "word".
    let words = label.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
    // Treat single-word CJK / Arabic sequences more leniently (up to 8 chars)
    let isSingleScript = words.count == 1
    let maxWords = isSingleScript ? 1 : 3
    guard words.count >= 1, words.count <= maxWords else { return false }
    let letterSet = CharacterSet.letters
    for word in words {
        guard !word.isEmpty, word.count <= (isSingleScript ? 20 : 20) else { return false }
        let core = word.hasSuffix(".") ? String(word.dropLast()) : word
        guard !core.isEmpty else { return false }
        for scalar in core.unicodeScalars {
            if !letterSet.contains(scalar) { return false }
        }
    }
    let hasLetter = label.unicodeScalars.contains { letterSet.contains($0) }
    return hasLetter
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
