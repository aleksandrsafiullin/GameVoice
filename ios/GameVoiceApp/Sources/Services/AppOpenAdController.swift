import Foundation
import UIKit
import SwiftUI
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif

// MARK: - App Open ad controller
// Loads/presents AdMob App Open ads behind AppOpenAdPolicy. Never blocks the UI:
// if the ad is not ready within `loadTimeout`, the attempt is skipped silently.

@MainActor
final class AppOpenAdController: NSObject, ObservableObject {
    static let shared = AppOpenAdController()

    static let loadTimeout: TimeInterval = 3.0

    private var launchCount: Int = 0
    private var didHandleColdLaunch = false
    private var suppressForegroundUntil: Date?
    private var isShowing = false
    private var isLoading = false
    private var isAttempting = false

#if canImport(GoogleMobileAds)
    private var loadedAd: AppOpenAd?
    private var loadTime: Date?
#endif

    private override init() {
        super.init()
    }

    // MARK: - Lifecycle hooks

    /// Call once per process start (cold launch).
    func handleColdLaunch(_ vm: AppViewModel) {
        guard !didHandleColdLaunch else { return }
        didHandleColdLaunch = true
        launchCount = AppOpenAdStore.recordColdLaunch()
        suppressForegroundUntil = Date().addingTimeInterval(5)
        attemptShow(vm)
    }

    func handleForeground(_ vm: AppViewModel) {
        guard didHandleColdLaunch else { return }
        if let until = suppressForegroundUntil, Date() < until { return }
        attemptShow(vm)
    }

    private func attemptShow(_ vm: AppViewModel) {
#if canImport(GoogleMobileAds)
        guard let config = AdMobConfiguration.current, vm.adProvider.isEnabled,
              vm.canPresentAdUI, !isAttempting, !isShowing else { return }
        isAttempting = true
        Task {
            defer { isAttempting = false }
            await AdConsent.shared.prepare(for: vm)
            guard shouldShow(vm) else { return }
            await showIfReady(unitID: config.appOpenUnitID) { self.shouldShow(vm) }
        }
#endif
    }

    private func shouldShow(_ vm: AppViewModel) -> Bool {
        vm.canPresentAdUI && AdConsent.shared.canRequestAds && AppOpenAdPolicy.shouldShow(
            launchCount: launchCount,
            isAdFree: vm.adFree.isAdFree,
            isSessionRunning: vm.isRunning,
            screenshotMode: vm.usesDemoFrames,
            lastShownAt: AppOpenAdStore.lastShownAt()
        )
    }

#if canImport(GoogleMobileAds)
    func discardPreloadedAd() {
        loadedAd = nil
        loadTime = nil
    }

    private func showIfReady(unitID: String, canPresent: () -> Bool) async {
        if !isAdAvailable() {
            loadAd(unitID: unitID)
        }
        let deadline = Date().addingTimeInterval(Self.loadTimeout)
        while Date() < deadline, !Task.isCancelled, canPresent() {
            if isAdAvailable() { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        // The preload may have started before the user became ad-free.
        guard !Task.isCancelled, canPresent(), !isShowing, isAdAvailable(), let ad = loadedAd else {
            return
        }
        guard let root = Self.keyRootViewController() else { return }
        isShowing = true
        ad.fullScreenContentDelegate = self
        ad.present(from: root)
        AppOpenAdStore.markShown()
    }

    private func isAdAvailable() -> Bool {
        guard loadedAd != nil, let loadTime else { return false }
        // App Open ads expire after 4 hours (Google guidance).
        return Date().timeIntervalSince(loadTime) < 4 * 3600
    }

    private func loadAd(unitID: String) {
        guard AdConsent.shared.canRequestAds, !AdFreeEntitlement.shared.isAdFree,
              !isLoading, !isAdAvailable() else { return }
        isLoading = true
        let request = Request()
        if !ATTManager.shared.status.allowsPersonalizedAds {
            let extras = Extras()
            extras.additionalParameters = ["npa": "1"]
            request.register(extras)
        }
        AppOpenAd.load(with: unitID, request: request) { [weak self] ad, error in
            Task { @MainActor in
                guard let self else { return }
                self.isLoading = false
                guard AdConsent.shared.canRequestAds, !AdFreeEntitlement.shared.isAdFree,
                      let ad, error == nil else {
                    if let error {
                        print("[AdMob] App Open load failed (non-fatal): \(error.localizedDescription)")
                    }
                    self.loadedAd = nil
                    self.loadTime = nil
                    return
                }
                self.loadedAd = ad
                self.loadTime = Date()
                ad.fullScreenContentDelegate = self
            }
        }
    }

    private func preloadNextAd() {
        guard let config = AdMobConfiguration.current else { return }
        loadAd(unitID: config.appOpenUnitID)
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
extension AppOpenAdController: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) {
        loadedAd = nil
        loadTime = nil
        isShowing = false
        preloadNextAd()
    }

    func ad(
        _ ad: any FullScreenPresentingAd,
        didFailToPresentFullScreenContentWithError error: Error
    ) {
        print("[AdMob] App Open present failed (non-fatal): \(error.localizedDescription)")
        loadedAd = nil
        loadTime = nil
        isShowing = false
        preloadNextAd()
    }
}
#endif
