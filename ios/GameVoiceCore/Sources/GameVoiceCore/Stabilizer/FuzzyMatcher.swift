import Foundation

// MARK: - Fuzzy string matching helpers for OCR jitter detection

/// Character-level sequence similarity ratio in [0, 1].
/// Lowercased, whitespace removed before comparison.
public func sequenceRatio(_ a: String, _ b: String) -> Double {
    let ca = a.lowercased().filter { !$0.isWhitespace }
    let cb = b.lowercased().filter { !$0.isWhitespace }
    guard !ca.isEmpty, !cb.isEmpty else { return 0 }
    let caArray = Array(ca)
    let cbArray = Array(cb)
    let lcs = longestCommonSubsequenceLength(caArray, cbArray)
    return Double(2 * lcs) / Double(caArray.count + cbArray.count)
}

/// Word-level Jaccard similarity.
public func wordJaccard(_ a: String, _ b: String) -> Double {
    let wa = Set(a.lowercased().components(separatedBy: .whitespaces).filter { !$0.isEmpty })
    let wb = Set(b.lowercased().components(separatedBy: .whitespaces).filter { !$0.isEmpty })
    guard !wa.isEmpty else { return 0 }
    let intersection = wa.intersection(wb).count
    let union = wa.union(wb).count
    return Double(intersection) / Double(union)
}

/// Returns true if `a` → `b` is just OCR flicker (same subtitle, tiny variation).
public func isMinorJitter(_ a: String, _ b: String) -> Bool {
    guard !a.isEmpty, !b.isEmpty else { return false }
    let la = a.count, lb = b.count
    guard la > 0, lb > 0 else { return false }
    guard Double(min(la, lb)) / Double(max(la, lb)) >= 0.75 else { return false }
    if sequenceRatio(a, b) >= 0.85 { return true }
    if wordJaccard(a, b) >= 0.65 { return true }
    return false
}

/// Returns true if `new` is a typewriter extension of `old`.
public func isGrowth(old: String, new: String) -> Bool {
    guard !old.isEmpty else { return false }
    guard new.count > Int(Double(old.count) * 1.10) else { return false }
    guard new.count - old.count >= 3 else { return false }
    let prefix = String(new.prefix(old.count))
    return sequenceRatio(prefix, old) >= 0.80
}

// MARK: - LCS helper (DP, O(m*n))

private func longestCommonSubsequenceLength(_ a: [Character], _ b: [Character]) -> Int {
    let m = a.count, n = b.count
    var prev = [Int](repeating: 0, count: n + 1)
    var curr = [Int](repeating: 0, count: n + 1)
    for i in 1...m {
        for j in 1...n {
            if a[i - 1] == b[j - 1] {
                curr[j] = prev[j - 1] + 1
            } else {
                curr[j] = max(curr[j - 1], prev[j])
            }
        }
        prev = curr
        curr = [Int](repeating: 0, count: n + 1)
    }
    return prev[n]
}
