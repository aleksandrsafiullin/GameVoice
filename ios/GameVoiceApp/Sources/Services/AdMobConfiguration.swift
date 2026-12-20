import Foundation

struct AdMobConfiguration {
    let bannerUnitID: String
    let appOpenUnitID: String

    static var current: Self? {
#if DEBUG
        let allowsDemoAds = true
#else
        let allowsDemoAds = false
#endif
        return Self(info: Bundle.main.infoDictionary ?? [:], allowsDemoAds: allowsDemoAds)
    }

    init?(info: [String: Any], allowsDemoAds: Bool) {
        guard let appID = info["GADApplicationIdentifier"] as? String,
              let publisher = Self.publisher(for: appID, separator: "~"),
              allowsDemoAds || publisher != "ca-app-pub-3940256099942544",
              let banner = info["GAD_BANNER_AD_UNIT_ID"] as? String,
              let appOpen = info["GAD_APP_OPEN_AD_UNIT_ID"] as? String,
              Self.publisher(for: banner, separator: "/") == publisher,
              Self.publisher(for: appOpen, separator: "/") == publisher,
              banner != appOpen
        else { return nil }

        bannerUnitID = banner
        appOpenUnitID = appOpen
    }

    private static func publisher(for identifier: String, separator: Character) -> Substring? {
        let parts = identifier.split(separator: separator, omittingEmptySubsequences: false)
        let prefix = "ca-app-pub-"
        guard parts.count == 2, parts[0].hasPrefix(prefix) else { return nil }
        let publisherID = parts[0].dropFirst(prefix.count)
        guard publisherID.count == 16, parts[1].count == 10,
              publisherID.utf8.allSatisfy({ (48...57).contains($0) }),
              parts[1].utf8.allSatisfy({ (48...57).contains($0) })
        else { return nil }
        return parts[0]
    }
}
