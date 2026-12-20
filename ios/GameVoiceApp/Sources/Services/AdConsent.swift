import SwiftUI
import AppTrackingTransparency
#if canImport(GoogleMobileAds)
import GoogleMobileAds
import UserMessagingPlatform
import VungleAdsSDK
import MTGSDK
#endif

/// One consent/initialization path shared by both formats. AdMob owns the
/// country filter, order, timeouts and fallback between banner adapters.
@MainActor
final class AdConsent: ObservableObject {
    static let shared = AdConsent()

    @Published private(set) var canRequestAds = false
    @Published private(set) var requiresPrivacyOptions = false
    private var preparation: Task<Void, Never>?
    private var updated = false
    private var started = false
    private var presentingOptions = false

    func prepare(for vm: AppViewModel) async {
#if canImport(GoogleMobileAds)
        guard vm.adProvider.isEnabled, !vm.usesDemoFrames, vm.visibleStep == .complete,
              !vm.adFree.isAdFree, !presentingOptions else { return }
        if let preparation {
            await preparation.value
            return
        }
        let task = Task {
            await vm.adFree.loadIfNeeded()
            guard vm.adFree.isLoaded, !vm.adFree.isAdFree, vm.visibleStep == .complete else { return }
            let consent = ConsentInformation.shared
            if !updated {
                do {
                    try await consent.requestConsentInfoUpdate(with: RequestParameters())
                    updated = true
                } catch {
                    // A valid prior consent decision may still be available.
                }
            }
            // Never interrupt automatic recognition or the first spoken line.
            // While busy, use a prior decision or serve only if no form is needed.
            if vm.canPresentAdUI, consent.consentStatus == .required {
                try? await ConsentForm.loadAndPresentIfRequired(from: nil)
            }
            requiresPrivacyOptions = consent.privacyOptionsRequirementStatus == .required
            guard consent.canRequestAds, !vm.adFree.isAdFree, vm.visibleStep == .complete else { return }
            if vm.canPresentAdUI || ATTrackingManager.trackingAuthorizationStatus != .notDetermined {
                await ATTManager.shared.requestIfNeeded()
            }
            await startAdsIfAllowed()
        }
        preparation = task
        await task.value
        preparation = nil
#endif
    }

    func showPrivacyOptions() async {
#if canImport(GoogleMobileAds)
        guard !presentingOptions, requiresPrivacyOptions else { return }
        presentingOptions = true
        defer { presentingOptions = false }
        await preparation?.value
        canRequestAds = false
        AppOpenAdController.shared.discardPreloadedAd()
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
        requiresPrivacyOptions = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        await startAdsIfAllowed()
#endif
    }

#if canImport(GoogleMobileAds)
    private func startAdsIfAllowed() async {
        let consent = ConsentInformation.shared
        guard consent.canRequestAds, AdFreeEntitlement.shared.isLoaded, !AdFreeEntitlement.shared.isAdFree else {
            canRequestAds = false
            return
        }
        if !started {
            // The adapters consume the CMP's TCF signal. ATT alone does not
            // grant permission to sell data or track across other apps.
            VunglePrivacySettings.setCCPAStatus(false)
            MTGSDK.sharedInstance().doNotTrackStatus = true
            MobileAds.shared.requestConfiguration.maxAdContentRating = .general
            _ = await MobileAds.shared.start()
            started = true
        }
        canRequestAds = consent.canRequestAds && !AdFreeEntitlement.shared.isAdFree
    }
#endif
}

extension AppViewModel {
    var canPresentAdUI: Bool {
        visibleStep == .complete && !usesDemoFrames && !adFree.isAdFree &&
            !isRunning && !pendingAutomaticStart && UIApplication.shared.applicationState == .active
    }
}
