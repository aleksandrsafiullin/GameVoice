import Foundation

// MARK: - Subtitle stabilizer state machine
// Ported from the Windows GameVoice stabilizer (gamevoice_ru/pipeline/stabilizer.py).
// No GPL code copied; this is an independent Swift reimplementation of the same design.
//
// Once the OCR text settles, emit the remaining text for speech.
// Some callers stream sentences separately. A settled speaker block can also be
// emitted together so its later sentences stay with the first in the speech queue.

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
    /// True when OCR jumped to an unrelated subtitle — pending queue should be dropped
    /// (in-flight utterance must keep playing).
    public let dropPendingQueue: Bool
    /// Simulated/measured ms from last text change (stable) to this enqueue, when shouldSpeak.
    public let stableToEnqueueMs: Double

    public init(
        text: String = "",
        normalized: String = "",
        state: SubtitleState = .empty,
        shouldSpeak: Bool = false,
        skipReason: String = "",
        dropPendingQueue: Bool = false,
        stableToEnqueueMs: Double = 0
    ) {
        self.text = text
        self.normalized = normalized
        self.state = state
        self.shouldSpeak = shouldSpeak
        self.skipReason = skipReason
        self.dropPendingQueue = dropPendingQueue
        self.stableToEnqueueMs = stableToEnqueueMs
    }
}

public final class SubtitleStabilizer {
    public var settleMs: Double
    public var stabilityCount: Int
    public var cooldownMs: Double
    /// Minimum time that a subtitle must be absent before it can be spoken again.
    public var textExpirySec: Double
    private let speaksWholeBlock: Bool

    private var state: SubtitleState = .empty
    private var currentNormalized: String = ""
    private var currentCleaned: String = ""
    private var consecutiveCount: Int = 0
    private var changeTime: Double = 0
    private var lastSpokenTime: Double = 0
    private var lastSeenBySpokenText: [String: Double] = [:]

    /// Concatenation of deltas already spoken for the current on-screen episode.
    private var spokenParts: [String] = []
    private var spokenCleaned: String { spokenParts.joined(separator: " ") }
    /// Last delta offered via shouldSpeak (used by markSpoken).
    private var pendingSpeakText: String = ""

    private var episodeHistory: [Bool] = []
    private let maxHistoryCount = 8
    private var episodeGrew: Bool = false
    private var episodeStarted: Bool = false
    public private(set) var episodeID = UUID()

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
        cooldownMs: Double = AppSettings.defaultCooldownMs,
        textExpirySec: Double = AppSettings.defaultDeduplicationWindow,
        requireCyrillic: Bool = true,
        gapToleranceSec: Double = 1.0,
        speaksWholeBlock: Bool = false
    ) {
        self.settleMs = settleMs
        self.stabilityCount = stabilityCount
        self.cooldownMs = cooldownMs
        self.textExpirySec = textExpirySec
        self.requireCyrillic = requireCyrillic
        self.gapToleranceSec = gapToleranceSec
        self.speaksWholeBlock = speaksWholeBlock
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
        guard !currentNormalized.isEmpty else { return nil }
        let t = now()
        guard isSettled(t), consecutiveCount >= stabilityCount else { return nil }
        guard !inCooldown(t) else { return nil }
        if let delta = nextSpeakableDelta(from: currentCleaned) {
            return offerSpeak(delta: delta, now: t)
        }
        return nil
    }

    public func clear() {
        guard state != .empty, state != .clearing else { return }
        state = .clearing
    }

    public func markSpoken(_ normalized: String) {
        let t = now()
        lastSpokenTime = t
        let spokenText = pendingSpeakText.isEmpty ? currentCleaned : pendingSpeakText
        let key = normalizeForCompare(spokenText)
        lastSeenBySpokenText[key] = t
        // Also record the caller-supplied key for fuzzy presence checks.
        if findSpokenKey(matching: normalized) == nil {
            lastSeenBySpokenText[normalized] = t
        }
        spokenParts.append(spokenText)
        pendingSpeakText = ""
        state = .spoken
        pruneSpokenTexts(now: t)
    }

    public func unmarkSpoken(_ normalized: String) {
        lastSeenBySpokenText.removeValue(forKey: normalized)
        // Roll back the last accepted unit as a whole. An error for an older
        // utterance must leave any later continuation intact.
        guard let lastPart = spokenParts.last, normalizeForCompare(lastPart) == normalized else { return }
        spokenParts.removeLast()
        if state == .spoken { state = .appearing }
    }

    public func reset() {
        episodeID = UUID()
        state = .empty
        currentNormalized = ""
        currentCleaned = ""
        consecutiveCount = 0
        changeTime = 0
        lastSpokenTime = 0
        lastSeenBySpokenText = [:]
        spokenParts.removeAll()
        pendingSpeakText = ""
        episodeHistory = []
        episodeGrew = false
        episodeStarted = false
    }

    public var currentState: SubtitleState { state }
    public var currentText: String { currentCleaned }
    /// Already-spoken cleaned prefix for the active episode (tests / diagnostics).
    public var spokenPrefix: String { spokenCleaned }

    // MARK: - Internals

    private func process(cleaned: String, normalized: String, now: Double) -> StabilizerResult {
        let same = normalized == currentNormalized
        // A short but exact extension of a long line scores as OCR jitter.
        // Treat the added words as growth before comparing fuzzy similarity.
        let exactGrowth = !currentNormalized.isEmpty
            && normalized.count > currentNormalized.count
            && normalized.hasPrefix(currentNormalized)
        let jitter = !same && !exactGrowth && isMinorJitter(currentNormalized, normalized)
        let growing = exactGrowth || (!same && !jitter && isGrowth(old: currentNormalized, new: normalized))
        var dropPending = false

        if same || jitter {
            // OCR still showing this episode — keep presence alive, or expire after gap.
            if expireSpokenIfAbsent(now: now) {
                consecutiveCount = 1
                changeTime = now
                state = .appearing
            } else {
                consecutiveCount += 1
                touchEpisodePresence(now: now)
            }
        } else if growing {
            episodeGrew = true
            consecutiveCount = 1
            currentNormalized = normalized
            currentCleaned = cleaned
            changeTime = now
            if !expireSpokenIfAbsent(now: now) { touchEpisodePresence(now: now) }
            // Keep spokenCleaned — delta-only speak of the extension.
            if state == .spoken {
                state = .appearing
            }
        } else {
            // Unrelated subtitle — new episode.
            dropPending = episodeStarted || !spokenCleaned.isEmpty || state == .spoken
            if episodeStarted { episodeHistory.append(episodeGrew) }
            if episodeHistory.count > maxHistoryCount { episodeHistory.removeFirst() }
            episodeStarted = true
            episodeID = UUID()
            episodeGrew = false
            consecutiveCount = 1
            state = .appearing
            spokenParts.removeAll()
            pendingSpeakText = ""
            currentNormalized = normalized
            currentCleaned = cleaned
            changeTime = now
        }

        if currentCleaned.isEmpty {
            currentCleaned = cleaned
            currentNormalized = normalized
        }

        // Presence: if the *next delta* was already spoken and is still on screen, skip.
        if let delta = nextSpeakableDelta(from: currentCleaned),
           isRecentlySpoken(normalizeForCompare(delta), now: now) {
            touchSpokenPresence(for: normalizeForCompare(delta), now: now)
            return makeResult(
                shouldSpeak: false,
                skipReason: "already spoken this episode",
                dropPendingQueue: dropPending
            )
        }
        if inCooldown(now) {
            return makeResult(
                shouldSpeak: false,
                skipReason: "cooldown",
                dropPendingQueue: dropPending
            )
        }
        if !isSettled(now) {
            return makeResult(
                shouldSpeak: false,
                skipReason: "settling (\(Int(effectiveSettleMs()))ms)",
                dropPendingQueue: dropPending
            )
        }
        if consecutiveCount < stabilityCount {
            return makeResult(
                shouldSpeak: false,
                skipReason: "need \(stabilityCount) stable frames",
                dropPendingQueue: dropPending
            )
        }

        guard let delta = nextSpeakableDelta(from: currentCleaned) else {
            return makeResult(
                shouldSpeak: false,
                skipReason: spokenCleaned.isEmpty ? "no complete sentence yet" : "already spoken",
                dropPendingQueue: dropPending
            )
        }

        var offered = offerSpeak(delta: delta, now: now)
        if dropPending {
            offered = StabilizerResult(
                text: offered.text,
                normalized: offered.normalized,
                state: offered.state,
                shouldSpeak: offered.shouldSpeak,
                skipReason: offered.skipReason,
                dropPendingQueue: true,
                stableToEnqueueMs: offered.stableToEnqueueMs
            )
        }
        return offered
    }

    private func offerSpeak(delta: String, now: Double) -> StabilizerResult {
        pendingSpeakText = delta
        state = .stable
        let latencyMs = max(0, (now - changeTime) * 1000)
        return StabilizerResult(
            text: delta,
            normalized: normalizeForCompare(delta),
            state: .stable,
            shouldSpeak: true,
            skipReason: "",
            dropPendingQueue: false,
            stableToEnqueueMs: latencyMs
        )
    }

    /// Next unspoken sentence/fragment ready for TTS.
    private func nextSpeakableDelta(from cleaned: String) -> String? {
        let remaining: String
        if spokenCleaned.isEmpty {
            remaining = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let suffix = growthSuffix(spoken: spokenCleaned, full: cleaned) {
            remaining = suffix
        } else if isMinorJitter(normalizeForCompare(spokenCleaned), normalizeForCompare(cleaned))
                    || normalizeForCompare(spokenCleaned) == normalizeForCompare(cleaned) {
            return nil
        } else {
            // spokenCleaned no longer prefixes cleaned — treat full text as remaining
            // only when spoken was cleared; otherwise wait for episode replace path.
            return nil
        }
        guard !remaining.isEmpty else { return nil }
        if speaksWholeBlock { return remaining }

        let sentences = splitSubtitleSentences(remaining)
        guard let first = sentences.first else { return nil }

        if sentenceEndsWithTerminator(first) {
            return first
        }
        // Incomplete fragment: speak only when it is the entire remaining text
        // (settled line with no further terminator yet).
        if sentences.count == 1 {
            return first
        }
        // Later incomplete piece while earlier complete sentences exist — emit first complete only.
        if let complete = sentences.first(where: { sentenceEndsWithTerminator($0) }) {
            return complete
        }
        return nil
    }

    private func makeResult(
        shouldSpeak: Bool,
        skipReason: String = "",
        dropPendingQueue: Bool = false
    ) -> StabilizerResult {
        StabilizerResult(
            text: shouldSpeak ? pendingSpeakText : currentCleaned,
            normalized: shouldSpeak ? normalizeForCompare(pendingSpeakText) : currentNormalized,
            state: state,
            shouldSpeak: shouldSpeak,
            skipReason: skipReason,
            dropPendingQueue: dropPendingQueue,
            stableToEnqueueMs: 0
        )
    }

    private func effectiveSettleMs() -> Double {
        guard settleMs > 0 else { return 0 }
        let isIncremental: Bool = {
            guard episodeHistory.count >= 3 else { return false }
            let trueCount = episodeHistory.filter { $0 }.count
            return Double(trueCount) / Double(episodeHistory.count) >= 0.4
        }()
        // Streaming: completed sentences settle quickly; open fragments wait a bit longer.
        let delta = nextSpeakableDelta(from: currentCleaned) ?? currentCleaned
        if !isIncremental {
            return max(90, settleMs * 0.3)
        }
        if sentenceEndsWithTerminator(delta) {
            return settleMs
        }
        return settleMs * 2.5
    }

    private func isSettled(_ t: Double) -> Bool {
        let elapsedMs = (t - changeTime) * 1000
        return elapsedMs >= min(effectiveSettleMs(), 2500)
    }

    /// Retain recent subtitles for the configured window after the last frame that showed them.
    private func isRecentlySpoken(_ normalized: String, now: Double) -> Bool {
        pruneSpokenTexts(now: now)
        return findSpokenKey(matching: normalized) != nil
    }

    /// Returns true when spoken presence expired (gap) and prefix was cleared for re-speak.
    @discardableResult
    private func expireSpokenIfAbsent(now: Double) -> Bool {
        pruneSpokenTexts(now: now)
        guard !spokenCleaned.isEmpty else { return false }
        guard !spokenParts.contains(where: { lastSeenBySpokenText[normalizeForCompare($0)] != nil }) else {
            return false
        }
        clearSpokenPrefixForRespeak(now: now)
        return true
    }

    private func clearSpokenPrefixForRespeak(now: Double) {
        episodeID = UUID()
        spokenParts.removeAll()
        pendingSpeakText = ""
        if state == .spoken {
            state = .appearing
            consecutiveCount = 1
            changeTime = now
        }
    }

    private func touchSpokenPresence(for normalized: String, now: Double) {
        guard let key = findSpokenKey(matching: normalized) else { return }
        lastSeenBySpokenText[key] = now
    }

    private func touchEpisodePresence(now: Double) {
        for part in spokenParts {
            lastSeenBySpokenText[normalizeForCompare(part)] = now
        }
    }

    private func findSpokenKey(matching normalized: String) -> String? {
        if lastSeenBySpokenText[normalized] != nil { return normalized }
        for key in lastSeenBySpokenText.keys {
            if isMinorJitter(key, normalized) { return key }
        }
        return nil
    }

    private func inCooldown(_ t: Double) -> Bool {
        guard cooldownMs > 0, lastSpokenTime > 0 else { return false }
        return (t - lastSpokenTime) * 1000 < cooldownMs
    }

    private func pruneSpokenTexts(now: Double) {
        let cutoff = now - max(gapToleranceSec, textExpirySec)
        lastSeenBySpokenText = lastSeenBySpokenText.filter { $0.value >= cutoff }
    }

    private func now() -> Double {
        nowProvider()
    }
}
