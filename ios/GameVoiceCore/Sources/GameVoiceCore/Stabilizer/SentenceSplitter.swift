import Foundation

// MARK: - Sentence boundaries for streaming speech

private let sentenceTerminators: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]

/// Split cleaned subtitle text into sentences, keeping terminators on the sentence.
/// Incomplete trailing fragments (no terminator) are returned as the last element.
public func splitSubtitleSentences(_ text: String) -> [String] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }

    var sentences: [String] = []
    var current = ""
    for ch in trimmed {
        current.append(ch)
        if sentenceTerminators.contains(ch) {
            let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { sentences.append(piece) }
            current = ""
        }
    }
    let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
    if !tail.isEmpty { sentences.append(tail) }
    return sentences
}

public func sentenceEndsWithTerminator(_ text: String) -> Bool {
    guard let last = text.trimmingCharacters(in: .whitespacesAndNewlines).last else { return false }
    return sentenceTerminators.contains(last)
}

/// Suffix of `full` that extends beyond an already-spoken prefix (typewriter growth).
/// Returns nil when `full` is not a growth/extension of `spoken`.
public func growthSuffix(spoken: String, full: String) -> String? {
    let spokenTrim = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
    let fullTrim = full.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !spokenTrim.isEmpty else { return fullTrim.isEmpty ? nil : fullTrim }
    guard fullTrim.count > spokenTrim.count else {
        if isMinorJitter(normalizeForCompare(spokenTrim), normalizeForCompare(fullTrim)) {
            return nil
        }
        return nil
    }

    let spokenNorm = normalizeForCompare(spokenTrim)
    let prefix = String(fullTrim.prefix(spokenTrim.count))
    if sequenceRatio(normalizeForCompare(prefix), spokenNorm) >= 0.80 {
        let suffix = String(fullTrim.dropFirst(spokenTrim.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return suffix.isEmpty ? nil : suffix
    }

    // OCR may insert/drop a few chars in the spoken region — fall back to sentence align.
    let spokenSents = splitSubtitleSentences(spokenTrim)
    let fullSents = splitSubtitleSentences(fullTrim)
    var i = 0
    for spokenSent in spokenSents {
        guard i < fullSents.count else { return nil }
        let a = normalizeForCompare(spokenSent)
        let b = normalizeForCompare(fullSents[i])
        if a == b || isMinorJitter(a, b) {
            i += 1
            continue
        }
        // Spoken was a partial of this full sentence.
        if isGrowth(old: a, new: b) || b.hasPrefix(String(a.prefix(max(1, a.count * 3 / 4)))) {
            let partialSuffix = growthSuffix(spoken: spokenSent, full: fullSents[i])
            var rest = [partialSuffix].compactMap { $0 }
            rest.append(contentsOf: fullSents.suffix(from: i + 1))
            let joined = rest.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            return joined.isEmpty ? nil : joined
        }
        return nil
    }
    let rest = fullSents.suffix(from: i).joined(separator: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return rest.isEmpty ? nil : rest
}
