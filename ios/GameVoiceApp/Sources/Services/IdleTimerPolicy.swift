import Foundation

// MARK: - Pure idle-timer policy (no UIKit)

/// Keeps the screen awake only while a live capture/recognition session is
/// running **and** the app is in the foreground. Pure value logic — unit-tested
/// with an injected setter (no `UIApplication` in tests).
enum IdleTimerPolicy {
    /// `true` → disable system idle timer (screen stays on).
    static func shouldDisableIdleTimer(
        isSessionRunning: Bool,
        isForeground: Bool
    ) -> Bool {
        isSessionRunning && isForeground
    }

    /// Applies the policy through `setDisabled` (injected; maps to
    /// `UIApplication.shared.isIdleTimerDisabled` in production).
    static func apply(
        isSessionRunning: Bool,
        isForeground: Bool,
        setDisabled: (Bool) -> Void
    ) {
        setDisabled(shouldDisableIdleTimer(
            isSessionRunning: isSessionRunning,
            isForeground: isForeground
        ))
    }
}
