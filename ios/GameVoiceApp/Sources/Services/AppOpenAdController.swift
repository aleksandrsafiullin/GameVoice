import Foundation
import UIKit
import SwiftUI
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif

// MARK: - App Open ad controller
// Loads/presents AdMob App Open ads behind AppOpenAdPolicy. Never blocks the UI:
// if the ad is not ready within `loadTimeout`, the attempt is skipped silently.
// Uses GAD* types to match the GoogleMobileAds version already linked for banners.

@MainActor
final class AppOpenAdController: NSObject, ObservableObject {
    static let shared = AppOpenAdController()

    /// Google official App Open test unit (DEBUG). Release reads `GAD_APP_OPEN_AD_UNIT_ID`.
    static let googleTestAppOpenUnitID = "ca-app-pub-3940256099942544/5575463023"
    static let loadTimeout: TimeInterval = 3.0

    private var launchCount: Int = 0
    private var didHandleColdLaunch = false
    private var suppressForegroundUntil: Date?
    private var isShowing = false
    private var isLoading = false

#if canImport(GoogleMobileAds)
    private var loadedAd: GADAppOpenAd?
    private var loadTime: Date?
#endif

    private override init() {
        super.init()
    }

    // MARK: - Lifecycle hooks

    /// Call once per process start (cold launch).
    func handleColdLaunch(
        isAdFree: Bool,
        isSessionRunning: Bool,
        screenshotMode: Bool
    ) {
        guard !didHandleColdLaunch else { return }
        didHandleColdLaunch = true
        launchCount = AppOpenAdStore.recordColdLaunch()
        // Avoid double-fire with the first scenePhase == .active.
        suppressForegroundUntil = Date().addingTimeInterval(5)

        Task { @MainActor in
            await attemptShowAfterConsent(
                isAdFree: isAdFree,
                isSessionRunning: isSessionRunning,
                screenshotMode: screenshotMode
            )
        }
    }

    /// Call when returning to foreground (scene becomes active).
    func handleForeground(
        isAdFree: Bool,
        isSessionRunning: Bool,
        screenshotMode: Bool
    ) {
        guard didHandleColdLaunch else { return }
        if let until = suppressForegroundUntil, Date() < until { return }

        Task { @MainActor in
            await attemptShowAfterConsent(
                isAdFree: isAdFree,
                isSessionRunning: isSessionRunning,
                screenshotMode: screenshotMode
            )
        }
    }

    // MARK: - Internals

    private func attemptShowAfterConsent(
        isAdFree: Bool,
        isSessionRunning: Bool,
        screenshotMode: Bool
    ) async {
        // Existing consent path is ATT (no separate UMP flow in this app).
        // Wait for ATT to resolve before requesting ads.
        if !isAdFree && !screenshotMode {
            await ATTManager.shared.requestIfNeeded()
        }

        let allowed = AppOpenAdPolicy.shouldShow(
            launchCount: launchCount,
            isAdFree: isAdFree,
            isSessionRunning: isSessionRunning,
            screenshotMode: screenshotMode,
            lastShownAt: AppOpenAdStore.lastShownAt()
        )
        guard allowed else { return }
        guard !isShowing else { return }

#if canImport(GoogleMobileAds)
        await showIfReady(timeout: Self.loadTimeout)
#endif
    }

#if canImport(GoogleMobileAds)
    private func showIfReady(timeout: TimeInterval) async {
        if !isAdAvailable() {
            loadAd()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isAdAvailable() { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard isAdAvailable(), let ad = loadedAd else {
            // Not ready in time — skip silently (no splash / no block).
            return
        }
        guard let root = Self.keyRootViewController() else { return }
        isShowing = true
        ad.fullScreenContentDelegate = self
        ad.present(fromRootViewController: root)
        AppOpenAdStore.markShown()
    }

    private func isAdAvailable() -> Bool {
        guard loadedAd != nil, let loadTime else { return false }
        // App Open ads expire after 4 hours (Google guidance).
        return Date().timeIntervalSince(loadTime) < 4 * 3600
    }

    private func loadAd() {
        guard !isLoading, !isAdAvailable() else { return }
        isLoading = true
        let unitID = Self.resolvedUnitID()
        let request = GADRequest()
        if !ATTManager.shared.status.allowsPersonalizedAds {
            let extras = GADExtras()
            extras.additionalParameters = ["npa": "1"]
            request.register(extras)
        }
        GADAppOpenAd.load(withAdUnitID: unitID, request: request) { [weak self] ad, error in
            Task { @MainActor in
                guard let self else { return }
                self.isLoading = false
                if let error {
                    print("[AdMob] App Open load failed (non-fatal): \(error.localizedDescription)")
                    self.loadedAd = nil
                    self.loadTime = nil
                    return
                }
                self.loadedAd = ad
                self.loadTime = Date()
                ad?.fullScreenContentDelegate = self
            }
        }
    }

    static func resolvedUnitID() -> String {
#if DEBUG
        // Always use Google's public App Open test unit in DEBUG.
        return googleTestAppOpenUnitID
#else
        return Bundle.main.infoDictionary?["GAD_APP_OPEN_AD_UNIT_ID"] as? String
            ?? googleTestAppOpenUnitID
#endif
    }

    private static func keyRootViewController() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .rootViewController
    }
#endif
}

#if canImport(GoogleMobileAds)
extension AppOpenAdController: GADFullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: any GADFullScreenPresentingAd) {
        loadedAd = nil
        loadTime = nil
        isShowing = false
        loadAd() // preload next
    }

    func ad(
        _ ad: any GADFullScreenPresentingAd,
        didFailToPresentFullScreenContentWithError error: Error
    ) {
        print("[AdMob] App Open present failed (non-fatal): \(error.localizedDescription)")
        loadedAd = nil
        loadTime = nil
        isShowing = false
        loadAd()
    }
}
#endif
