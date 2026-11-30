import SwiftUI

// MARK: - Ad banner shown while OCR is running and the user is NOT ad-free.
// Hidden immediately after a tip purchase (AdFreeEntitlement.shared.isAdFree flips to true).

struct BannerAdView: View {
    @EnvironmentObject var vm: AppViewModel
    @ObservedObject private var adFree = AdFreeEntitlement.shared

    var body: some View {
        Group {
            if vm.isRunning && !adFree.isAdFree {
                adBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: adFree.isAdFree)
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
            Color.clear.frame(height: 0)
        }
#else
        Color.clear.frame(height: 0)
#endif
    }
}
