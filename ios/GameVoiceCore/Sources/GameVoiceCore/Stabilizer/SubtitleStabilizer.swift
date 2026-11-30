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

public final class SubtitleStabilizer {
    public var settleMs: Double
    public var stabilityCount: Int
    public var cooldownMs: Double
    public var textExpirySec: Double

    private var state: SubtitleState = .empty
    private var currentNormalized: String = ""
    private var currentCleaned: String = ""
    private var consecutiveCount: Int = 0
    private var changeTime: Double = 0
    private var lastSpokenTime: Double = 0
    private var spokenTexts: [String: Double] = [:]

    private var episodeHistory: [Bool] = []
    private let maxHistoryCount = 8
    private var episodeGrew: Bool = false
    private var episodeStarted: Bool = false

    private static let sentenceEndings: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]

    // When false, non-Cyrillic text is NOT rejected as garbage.
    // Set to false for non-Russian subtitle languages.
    public var requireCyrillic: Bool

    public init(
        settleMs: Double = 250,
        stabilityCount: Int = 2,
        cooldownMs: Double = 200,
        textExpirySec: Double = 4.0,
        requireCyrillic: Bool = true
    ) {
        self.settleMs = settleMs
        self.stabilityCount = stabilityCount
        self.cooldownMs = cooldownMs
        self.textExpirySec = textExpirySec
        self.requireCyrillic = requireCyrillic
    }

    // MARK: - Public API

    @discardableResult
    public func update(rawText: String) -> StabilizerResult {
        if isGarbage(rawText, requireCyrillic: requireCyrillic) {
            return makeResult(shouldSpeak: false, skipReason: "мусор OCR")
        }
        let cleaned = cleanRussianText(rawText)
        guard !cleaned.isEmpty else {
            return makeResult(shouldSpeak: false, skipReason: "пустой текст после очистки")
        }
        let normalized = normalizeForCompare(cleaned)
        guard normalized.count >= 2 else {
            return makeResult(shouldSpeak: false, skipReason: "слишком короткий")
        }
        return process(cleaned: cleaned, normalized: normalized, now: now())
    }

    /// Call when no OCR ran this tick. Returns a ready result if settle timer just fired.
    public func poll() -> StabilizerResult? {
        guard !currentNormalized.isEmpty, state == .appearing else { return nil }
        let t = now()
        guard isSettled(t), consecutiveCount >= stabilityCount else { return nil }
        guard !isRecentlySpoken(currentNormalized), !inCooldown(t) else { return nil }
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
        lastSpokenTime = now()
        spokenTexts[normalized] = now()
        state = .spoken
        pruneSpokenTexts()
    }

    public func unmarkSpoken(_ normalized: String) {
        spokenTexts.removeValue(forKey: normalized)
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

        if isRecentlySpoken(currentNormalized) {
            return makeResult(shouldSpeak: false, skipReason: "уже произнесено в этом эпизоде")
        }
        if inCooldown(now) {
            return makeResult(shouldSpeak: false, skipReason: "кулдаун")
        }
        if !isSettled(now) {
            return makeResult(shouldSpeak: false, skipReason: "ожидание стабилизации (\(Int(effectiveSettleMs()))мс)")
        }
        if consecutiveCount < stabilityCount {
            return makeResult(shouldSpeak: false, skipReason: "нужно \(stabilityCount) последовательных кадра")
        }
        if state == .spoken {
            return makeResult(shouldSpeak: false, skipReason: "уже произнесено")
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

    private func isRecentlySpoken(_ normalized: String) -> Bool {
        pruneSpokenTexts()
        return spokenTexts[normalized] != nil
    }

    private func inCooldown(_ t: Double) -> Bool {
        guard cooldownMs > 0, lastSpokenTime > 0 else { return false }
        return (t - lastSpokenTime) * 1000 < cooldownMs
    }

    private func pruneSpokenTexts() {
        let cutoff = now() - textExpirySec
        spokenTexts = spokenTexts.filter { $0.value > cutoff }
    }

    private func now() -> Double {
        ProcessInfo.processInfo.systemUptime
    }
}
