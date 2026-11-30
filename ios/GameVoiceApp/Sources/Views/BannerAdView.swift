import SwiftUI

// MARK: - Ad banner shown while OCR is running
// Must never cover the camera preview or subtitle region overlay.
// Placed below the content, above the system home indicator.

struct BannerAdView: View {
    @EnvironmentObject var vm: AppViewModel

    var body: some View {
        Group {
            if vm.isRunning {
                adBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: vm.isRunning)
    }

    @ViewBuilder
    private var adBanner: some View {
        if vm.adProvider.isEnabled {
#if canImport(GoogleMobileAds)
            let personalized = ATTManager.shared.status.allowsPersonalizedAds
            AdMobBannerView(unitID: vm.adProvider.bannerUnitID, isPersonalized: personalized)
                .frame(height: 50)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.6))
#else
            noOpBanner
#endif
        } else {
            noOpBanner
        }
    }

    // Shown when no real AdMob provider is configured (test/CI builds)
    private var noOpBanner: some View {
        Color.clear.frame(height: 0)
    }
}
