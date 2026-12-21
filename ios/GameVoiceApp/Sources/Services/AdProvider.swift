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

public final class AdMobProvider: AdProvider {
    public let bannerUnitID: String
    public let isEnabled: Bool = true

    public init(unitID: String) {
        self.bannerUnitID = unitID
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

    public func makeUIView(context: Context) -> BannerView {
        // Keep the 50 pt camera layout stable. Both waterfall SDKs support 320x50.
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = unitID
        banner.rootViewController = context.coordinator.rootVC
        banner.delegate = context.coordinator
        let req = Request()
        if !isPersonalized {
            let extras = Extras()
            extras.additionalParameters = ["npa": "1"]
            req.register(extras)
        }
        banner.load(req)
        return banner
    }

    public func updateUIView(_ uiView: BannerView, context: Context) {}

    public func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    public final class Coordinator: NSObject, BannerViewDelegate {
        public func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            // The SDK has already tried the eligible waterfall. Do not reload here.
#if DEBUG
            print("[AdMob] Banner unavailable: \(error.localizedDescription)")
#endif
        }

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
