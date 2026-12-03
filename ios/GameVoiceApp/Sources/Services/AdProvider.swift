import Foundation
import SwiftUI
import AppTrackingTransparency
import AdSupport

// MARK: - AdProvider protocol
// Keeps AdMob behind a protocol so tests use NoOpAdProvider and
// ad-load failures never block OCR or TTS.

public protocol AdProvider: AnyObject {
    var bannerUnitID: String { get }
    var isEnabled: Bool { get }
}

// MARK: - No-op provider (tests and builds without real ad config)

public final class NoOpAdProvider: AdProvider {
    public let bannerUnitID: String = ""
    public let isEnabled: Bool = false
    public init() {}
}

// MARK: - ATT permission helper

public enum ATTStatus {
    case authorized, denied, restricted, notDetermined

    public var allowsPersonalizedAds: Bool { self == .authorized }
}

@MainActor
public final class ATTManager {
    public static let shared = ATTManager()
    private init() {}

    @Published public private(set) var status: ATTStatus = .notDetermined

    public func requestIfNeeded() async {
        guard #available(iOS 14.0, *) else { status = .authorized; return }
        let current = ATTrackingManager.trackingAuthorizationStatus
        if current != .notDetermined {
            status = map(current)
            return
        }
        let result = await ATTrackingManager.requestTrackingAuthorization()
        status = map(result)
    }

    private func map(_ raw: ATTrackingManager.AuthorizationStatus) -> ATTStatus {
        switch raw {
        case .authorized:    return .authorized
        case .denied:        return .denied
        case .restricted:    return .restricted
        case .notDetermined: return .notDetermined
        @unknown default:    return .notDetermined
        }
    }
}

// MARK: - Real AdMob provider (conditional on SDK availability)

#if canImport(GoogleMobileAds)
import GoogleMobileAds

public final class AdMobProvider: NSObject, AdProvider, GADBannerViewDelegate {
    public let bannerUnitID: String
    public let isEnabled: Bool = true

    public init(unitID: String) {
        self.bannerUnitID = unitID
        super.init()
        // Initialize the SDK; failure must not crash the app
        GADMobileAds.sharedInstance().start(completionHandler: nil)
    }

    // MARK: - GADBannerViewDelegate (errors must never propagate to pipeline)
    public func bannerView(_ bannerView: GADBannerView,
                           didFailToReceiveAdWithError error: Error) {
        print("[AdMob] Banner load failed (non-fatal): \(error.localizedDescription)")
    }
}

// MARK: - SwiftUI banner wrapper

public struct AdMobBannerView: UIViewRepresentable {
    public let unitID: String
    public let isPersonalized: Bool

    public init(unitID: String, isPersonalized: Bool) {
        self.unitID = unitID
        self.isPersonalized = isPersonalized
    }

    public func makeUIView(context: Context) -> GADBannerView {
        let adSize = GADCurrentOrientationAnchoredAdaptiveBannerAdSizeWithWidth(
            UIScreen.main.bounds.width
        )
        let banner = GADBannerView(adSize: adSize)
        banner.adUnitID = unitID
        banner.rootViewController = context.coordinator.rootVC
        banner.delegate = context.coordinator.delegate
        let req = GADRequest()
        if !isPersonalized {
            let extras = GADExtras()
            extras.additionalParameters = ["npa": "1"]
            req.register(extras)
        }
        banner.load(req)
        return banner
    }

    public func updateUIView(_ uiView: GADBannerView, context: Context) {}

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public final class Coordinator {
        let delegate = AdMobProvider(unitID: "")  // just for delegate; unitID unused here

        var rootVC: UIViewController {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow }?
                .rootViewController ?? UIViewController()
        }
    }
}
#endif
