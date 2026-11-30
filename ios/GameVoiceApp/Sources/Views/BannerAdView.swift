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
#if canImport(GoogleMobileAds)
        if let provider = vm.adProvider as? AdMobProvider {
            let personalized = ATTManager.shared.status.allowsPersonalizedAds
            AdMobBannerView(unitID: provider.bannerUnitID, isPersonalized: personalized)
                .frame(height: 50)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.6))
        } else {
            noOpBanner
        }
#else
        noOpBanner
#endif
    }

    // Shown when no real AdMob provider is configured (test/CI builds)
    private var noOpBanner: some View {
        Color.clear.frame(height: 0)
    }
}
