import Foundation

// MARK: - Subtitle stabilizer state machine
// Ported from the Windows GameVoice stabilizer (gamevoice_ru/pipeline/stabilizer.py).
// No GPL code copied; this is an independent Swift reimplementation of the same design.

public enum SubtitleState: Equatable {
    case empty
    case appearing
    case stable
    case spoken
    case clearing
}

public struct StabilizerResult: Equatable {
    public let text: String
    public let normalized: String
    public let state: SubtitleState
    public let shouldSpeak: Bool
    public let skipReason: String

    public init(text: String = "", normalized: String = "", state: SubtitleState = .empty,
                shouldSpeak: Bool = false, skipReason: String = "") {
        self.text = text
        self.normalized = normalized
        self.state = state
        self.shouldSpeak = shouldSpeak
        self.skipReason = skipReason
    }
}

/// Tracks a spoken line's presence so it stays suppressed while still on screen.
private struct SpokenPresence {
    var spokenAt: Double
    var lastSeenAt: Double
}

public final class SubtitleStabilizer {
    public var settleMs: Double
    public var stabilityCount: Int
    public var cooldownMs: Double
    /// Safety upper bound only. Presence/gap logic is the primary dedup.
    public var textExpirySec: Double

    private var state: SubtitleState = .empty
    private var currentNormalized: String = ""
    private var currentCleaned: String = ""
    private var consecutiveCount: Int = 0
    private var changeTime: Double = 0
    private var lastSpokenTime: Double = 0
    private var spokenTexts: [String: SpokenPresence] = [:]

    private var episodeHistory: [Bool] = []
    private let maxHistoryCount = 8
    private var episodeGrew: Bool = false
    private var episodeStarted: Bool = false

    private static let sentenceEndings: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]

    // When false, non-Cyrillic text is NOT rejected as garbage.
    // Set to false for non-Russian subtitle languages.
    public var requireCyrillic: Bool

    // Gap tolerance: a subtitle is re-speakable only after it has been
    // ABSENT for at least this many seconds. OCR dropouts shorter than
    // this are ignored (subtitle stays suppressed).
    public var gapToleranceSec: Double

    /// Injectable clock for unit tests. Defaults to system uptime.
    public var nowProvider: () -> Double = { ProcessInfo.processInfo.systemUptime }

    public init(
        settleMs: Double = 250,
        stabilityCount: Int = 2,
        cooldownMs: Double = 200,
        textExpirySec: Double = 60.0,   // safety maximum only; gap logic is primary
        requireCyrillic: Bool = true,
        gapToleranceSec: Double = 1.0
    ) {
        self.settleMs = settleMs
        self.stabilityCount = stabilityCount
        self.cooldownMs = cooldownMs
        self.textExpirySec = textExpirySec
        self.requireCyrillic = requireCyrillic
        self.gapToleranceSec = gapToleranceSec
    }

    // MARK: - Public API

    @discardableResult
    public func update(rawText: String) -> StabilizerResult {
        if isGarbage(rawText, requireCyrillic: requireCyrillic) {
            return makeResult(shouldSpeak: false, skipReason: "garbage: not subtitle text")
        }
        let cleaned = cleanRussianText(rawText)
        guard !cleaned.isEmpty else {
            return makeResult(shouldSpeak: false, skipReason: "empty after cleaning")
        }
        let normalized = normalizeForCompare(cleaned)
        guard normalized.count >= 2 else {
            return makeResult(shouldSpeak: false, skipReason: "too short")
        }
        return process(cleaned: cleaned, normalized: normalized, now: now())
    }

    /// Call when no OCR ran this tick. Returns a ready result if settle timer just fired.
    public func poll() -> StabilizerResult? {
        guard !currentNormalized.isEmpty, state == .appearing else { return nil }
        let t = now()
        guard isSettled(t), consecutiveCount >= stabilityCount else { return nil }
        guard !isRecentlySpoken(currentNormalized, now: t), !inCooldown(t) else { return nil }
        state = .stable
        return StabilizerResult(
            text: currentCleaned,
            normalized: currentNormalized,
            state: .stable,
            shouldSpeak: true
        )
    }

    public func clear() {
        guard state != .empty, state != .clearing else { return }
        state = .clearing
    }

    public func markSpoken(_ normalized: String) {
        let t = now()
        lastSpokenTime = t
        let key = findSpokenKey(matching: normalized) ?? normalized
        spokenTexts[key] = SpokenPresence(spokenAt: t, lastSeenAt: t)
        state = .spoken
        pruneSpokenTexts(now: t)
    }

    public func unmarkSpoken(_ normalized: String) {
        if let key = findSpokenKey(matching: normalized) {
            spokenTexts.removeValue(forKey: key)
        }
        if state == .spoken { state = .appearing }
    }

    public func reset() {
        state = .empty
        currentNormalized = ""
        currentCleaned = ""
        consecutiveCount = 0
        changeTime = 0
        lastSpokenTime = 0
        spokenTexts = [:]
        episodeHistory = []
        episodeGrew = false
        episodeStarted = false
    }

    public var currentState: SubtitleState { state }
    public var currentText: String { currentCleaned }

    // MARK: - Internals

    private func process(cleaned: String, normalized: String, now: Double) -> StabilizerResult {
        let same = normalized == currentNormalized
        let jitter = !same && isMinorJitter(currentNormalized, normalized)
        let growing = !same && !jitter && isGrowth(old: currentNormalized, new: normalized)

        if same || jitter {
            consecutiveCount += 1
        } else {
            if growing {
                episodeGrew = true
                // Typewriter/OCR growth after a premature speak (e.g. first line
                // ended with '.' so settle fired before the continuation appeared)
                // must leave .spoken, or the extended line is permanently muted
                // while currentCleaned already holds the full text.
                if state == .spoken {
                    if let key = findSpokenKey(matching: currentNormalized) {
                        spokenTexts.removeValue(forKey: key)
                    }
                    state = .appearing
                    consecutiveCount = 1
                }
            } else {
                if episodeStarted { episodeHistory.append(episodeGrew) }
                if episodeHistory.count > maxHistoryCount { episodeHistory.removeFirst() }
                episodeStarted = true
                episodeGrew = false
                consecutiveCount = 1
                state = .appearing
            }
            currentNormalized = normalized
            currentCleaned = cleaned
            changeTime = now
        }

        if currentCleaned.isEmpty {
            currentCleaned = cleaned
            currentNormalized = normalized
        }

        // Presence check BEFORE refreshing lastSeen — otherwise a post-gap
        // reappearance would never expire the spoken entry.
        if isRecentlySpoken(currentNormalized, now: now) {
            touchSpokenPresence(for: currentNormalized, now: now)
            return makeResult(shouldSpeak: false, skipReason: "already spoken this episode")
        }
        if inCooldown(now) {
            return makeResult(shouldSpeak: false, skipReason: "cooldown")
        }
        if !isSettled(now) {
            return makeResult(shouldSpeak: false, skipReason: "settling (\(Int(effectiveSettleMs()))ms)")
        }
        if consecutiveCount < stabilityCount {
            return makeResult(shouldSpeak: false, skipReason: "need \(stabilityCount) stable frames")
        }
        if state == .spoken {
            return makeResult(shouldSpeak: false, skipReason: "already spoken")
        }
        state = .stable
        return StabilizerResult(
            text: currentCleaned,
            normalized: currentNormalized,
            state: .stable,
            shouldSpeak: true
        )
    }

    private func makeResult(shouldSpeak: Bool, skipReason: String = "") -> StabilizerResult {
        StabilizerResult(
            text: currentCleaned,
            normalized: currentNormalized,
            state: state,
            shouldSpeak: shouldSpeak,
            skipReason: skipReason
        )
    }

    private func effectiveSettleMs() -> Double {
        guard settleMs > 0 else { return 0 }
        let isIncremental: Bool = {
            guard episodeHistory.count >= 3 else { return false }
            let trueCount = episodeHistory.filter { $0 }.count
            return Double(trueCount) / Double(episodeHistory.count) >= 0.4
        }()
        if !isIncremental {
            return max(90, settleMs * 0.3)
        }
        let lastChar = currentNormalized.last
        if let c = lastChar, Self.sentenceEndings.contains(c) {
            return settleMs
        }
        return settleMs * 2.5
    }

    private func isSettled(_ t: Double) -> Bool {
        let elapsedMs = (t - changeTime) * 1000
        return elapsedMs >= min(effectiveSettleMs(), 2500)
    }

    /// True while the line is still considered visible (seen within gapToleranceSec).
    /// After a longer absence the entry is dropped and the line may be spoken again.
    private func isRecentlySpoken(_ normalized: String, now: Double) -> Bool {
        pruneSpokenTexts(now: now)
        guard let key = findSpokenKey(matching: normalized),
              let entry = spokenTexts[key] else { return false }
        if now - entry.lastSeenAt <= gapToleranceSec {
            return true
        }
        // Absent longer than gap tolerance → allow re-speak
        spokenTexts.removeValue(forKey: key)
        if state == .spoken {
            state = .appearing
            consecutiveCount = 1
            changeTime = now
        }
        return false
    }

    private func touchSpokenPresence(for normalized: String, now: Double) {
        guard let key = findSpokenKey(matching: normalized) else { return }
        spokenTexts[key]?.lastSeenAt = now
    }

    private func findSpokenKey(matching normalized: String) -> String? {
        if spokenTexts[normalized] != nil { return normalized }
        for key in spokenTexts.keys {
            if isMinorJitter(key, normalized) { return key }
        }
        return nil
    }

    private func inCooldown(_ t: Double) -> Bool {
        guard cooldownMs > 0, lastSpokenTime > 0 else { return false }
        return (t - lastSpokenTime) * 1000 < cooldownMs
    }

    private func pruneSpokenTexts(now: Double) {
        let cutoff = now - textExpirySec
        spokenTexts = spokenTexts.filter { $0.value.spokenAt > cutoff }
    }

    private func now() -> Double {
        nowProvider()
    }
}
