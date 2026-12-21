import XCTest
@testable import GameVoiceApp

final class AdMediationTests: XCTestCase {
    // AdMob instantiates these classes by name. A package can resolve and
    // compile while its static adapter is stripped from the app executable.
    func testWaterfallAdaptersAreLinkedIntoHost() {
        // Google reports the waterfall banner with this legacy class name.
        XCTAssertNotNil(NSClassFromString("GADMAdapterVungleInterstitial"))
        XCTAssertNotNil(NSClassFromString("GADMediationAdapterVungle"))
        XCTAssertNotNil(NSClassFromString("GADMediationAdapterMintegral"))
        XCTAssertNil(NSClassFromString("YMAAdMobCustomEventBanner"))
    }

    func testAttributionListsAreInHostBundle() throws {
        let items = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "SKAdNetworkItems") as? [[String: String]])
        let ids = Set(items.compactMap { $0["SKAdNetworkIdentifier"] })
        XCTAssertEqual(ids.count, items.count)
        XCTAssertTrue(ids.contains("gta9lk7p23.skadnetwork"))
        XCTAssertTrue(ids.contains("44jx6755aq.skadnetwork"))
        XCTAssertTrue(ids.contains("cstr6suwn9.skadnetwork"))
        let attribution = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "AdNetworkIdentifiers") as? [String])
        XCTAssertFalse(attribution.isEmpty)
        XCTAssertEqual(Set(attribution).count, attribution.count)
    }

    func testDebugUsesTestUnitsThatReleaseMustReject() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let config = try XCTUnwrap(AdMobConfiguration(info: info, allowsDemoAds: true))
        XCTAssertTrue(config.bannerUnitID.hasPrefix("ca-app-pub-3940256099942544/"))
        XCTAssertNotEqual(config.bannerUnitID, config.appOpenUnitID)
        XCTAssertNil(AdMobConfiguration(info: info, allowsDemoAds: false))
    }

    func testRejectsMixedPublisherAndReusedUnitIDs() {
        var info = [
            "GADApplicationIdentifier": "ca-app-pub-1234567890123456~1234567890",
            "GAD_BANNER_AD_UNIT_ID": "ca-app-pub-1234567890123456/1234567890",
            "GAD_APP_OPEN_AD_UNIT_ID": "ca-app-pub-1234567890123456/0123456789"
        ]
        XCTAssertNotNil(AdMobConfiguration(info: info, allowsDemoAds: false))
        info["GAD_APP_OPEN_AD_UNIT_ID"] = info["GAD_BANNER_AD_UNIT_ID"]
        XCTAssertNil(AdMobConfiguration(info: info, allowsDemoAds: false))
        info["GAD_APP_OPEN_AD_UNIT_ID"] = "ca-app-pub-0000000000000000/0123456789"
        XCTAssertNil(AdMobConfiguration(info: info, allowsDemoAds: false))
    }
}
