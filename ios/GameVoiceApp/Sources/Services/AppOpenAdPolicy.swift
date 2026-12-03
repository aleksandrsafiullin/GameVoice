import Foundation

// MARK: - Pure gating for App Open ads (no SDK)

/// Decides whether an App Open ad may be shown. Pure value logic — unit-tested without AdMob.
enum AppOpenAdPolicy {
    static let minimumLaunchCount = 3
    static let minimumInterval: TimeInterval = 4 * 60

    enum DenyReason: String, Equatable, CaseIterable {
        case launchCountTooLow
        case adFree
        case sessionRunning
        case screenshotMode
        case frequencyCapped
    }

    /// Returns `nil` when the ad may show; otherwise the first failing gate.
    static func denyReason(
        launchCount: Int,
        isAdFree: Bool,
        isSessionRunning: Bool,
        screenshotMode: Bool,
        lastShownAt: Date?,
        now: Date = Date(),
        minInterval: TimeInterval = minimumInterval
    ) -> DenyReason? {
        if screenshotMode { return .screenshotMode }
        if isAdFree { return .adFree }
        if isSessionRunning { return .sessionRunning }
        if launchCount < minimumLaunchCount { return .launchCountTooLow }
        if let last = lastShownAt, now.timeIntervalSince(last) < minInterval {
            return .frequencyCapped
        }
        return nil
    }

    static func shouldShow(
        launchCount: Int,
        isAdFree: Bool,
        isSessionRunning: Bool,
        screenshotMode: Bool,
        lastShownAt: Date?,
        now: Date = Date(),
        minInterval: TimeInterval = minimumInterval
    ) -> Bool {
        denyReason(
            launchCount: launchCount,
            isAdFree: isAdFree,
            isSessionRunning: isSessionRunning,
            screenshotMode: screenshotMode,
            lastShownAt: lastShownAt,
            now: now,
            minInterval: minInterval
        ) == nil
    }
}

// MARK: - Persistence (launch count + last shown)

enum AppOpenAdStore {
    static let launchCountKey = "AppOpenAd_LaunchCount_v1"
    static let lastShownKey = "AppOpenAd_LastShown_v1"

    /// Increments and returns the cold-launch counter.
    @discardableResult
    static func recordColdLaunch(defaults: UserDefaults = .standard) -> Int {
        let next = defaults.integer(forKey: launchCountKey) + 1
        defaults.set(next, forKey: launchCountKey)
        return next
    }

    static func launchCount(defaults: UserDefaults = .standard) -> Int {
        defaults.integer(forKey: launchCountKey)
    }

    static func lastShownAt(defaults: UserDefaults = .standard) -> Date? {
        let t = defaults.double(forKey: lastShownKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static func markShown(at date: Date = Date(), defaults: UserDefaults = .standard) {
        defaults.set(date.timeIntervalSince1970, forKey: lastShownKey)
    }

    /// Test helper.
    static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: launchCountKey)
        defaults.removeObject(forKey: lastShownKey)
    }
}
