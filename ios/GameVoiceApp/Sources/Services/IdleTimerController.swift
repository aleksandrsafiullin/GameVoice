import Foundation
import UIKit
import SwiftUI

// MARK: - Centralized idle-timer owner
// Single place that toggles `isIdleTimerDisabled`. Session start/stop and
// scenePhase updates funnel here — not from settings screens or ad-hoc views.

@MainActor
final class IdleTimerController {
    static let shared = IdleTimerController()

    private var isSessionRunning = false
    private var isForeground = true
    private var lastDisabled: Bool?
    private let setDisabled: (Bool) -> Void

    init(setDisabled: ((Bool) -> Void)? = nil) {
        self.setDisabled = setDisabled ?? { disabled in
            UIApplication.shared.isIdleTimerDisabled = disabled
        }
    }

    /// Call from session start/stop (`AppViewModel.start` / `stop`).
    func updateSession(running: Bool) {
        isSessionRunning = running
        apply()
    }

    /// Call on every `scenePhase` change (active / inactive / background).
    func updateScenePhase(_ phase: ScenePhase) {
        isForeground = (phase == .active)
        apply()
    }

    /// Re-apply current state (e.g. cold launch `onAppear`).
    func refresh() {
        apply()
    }

    private func apply() {
        let disabled = IdleTimerPolicy.shouldDisableIdleTimer(
            isSessionRunning: isSessionRunning,
            isForeground: isForeground
        )
        guard lastDisabled != disabled else { return }
        IdleTimerPolicy.apply(
            isSessionRunning: isSessionRunning,
            isForeground: isForeground,
            setDisabled: setDisabled
        )
        lastDisabled = disabled
    }
}
