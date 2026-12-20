import SwiftUI

// MARK: - Ad banner on the main screen when the user is NOT ad-free.
// Not gated on isRunning — visible on the idle main screen too.
// Hidden immediately after a tip purchase (AdFreeEntitlement.shared.isAdFree flips).

enum BannerAdVisibility {
    /// Root policy: show whenever there is no tip entitlement.
    /// (Previously also required `isRunning`, which hid the banner on the idle main screen.)
    /// Screenshot mode always hides the banner (App Store captures).
    static func shouldShow(isAdFree: Bool, screenshotMode: Bool = false) -> Bool {
        if screenshotMode { return false }
        return !isAdFree
    }
}

struct BannerAdView: View {
    @EnvironmentObject var vm: AppViewModel
    @ObservedObject private var adConsent = AdConsent.shared
    @ObservedObject private var adFree = AdFreeEntitlement.shared

    var body: some View {
        Group {
#if DEBUG
            let screenshot = vm.screenshotModeEnabled
#else
            let screenshot = false
#endif
            if adFree.isLoaded, adConsent.canRequestAds, BannerAdVisibility.shouldShow(isAdFree: adFree.isAdFree, screenshotMode: screenshot) {
                adBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: adFree.isAdFree)
        .accessibilityIdentifier("banner-ad-slot")
        .task(id: vm.isRunning) {
            await adConsent.prepare(for: vm)
        }
    }

    @ViewBuilder
    private var adBanner: some View {
#if canImport(GoogleMobileAds)
        if let provider = vm.adProvider as? AdMobProvider, provider.isEnabled {
            let personalized = ATTManager.shared.status.allowsPersonalizedAds
            AdMobBannerView(unitID: provider.bannerUnitID, isPersonalized: personalized)
                .frame(width: 320, height: 50)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.6))
                .accessibilityIdentifier("banner-ad-view")
        } else if vm.adProvider.isEnabled {
            // Enabled non-AdMob provider (shouldn't happen in prod) — reserve space for tests.
            Color.black.opacity(0.01)
                .frame(height: 50)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("banner-ad-placeholder")
        } else {
            Color.clear.frame(height: 0)
        }
#else
        if vm.adProvider.isEnabled {
            Color.black.opacity(0.01)
                .frame(height: 50)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("banner-ad-placeholder")
        } else {
            Color.clear.frame(height: 0)
        }
#endif
    }
}
