import Foundation

enum SupportLinks {
    static let home = URL(string: "https://game-voiceover-support.aleksandrs.chatgpt.site/")!
    static let privacy = home.appending(path: "privacy")
    static let reportAd = URL(string: "#report-ad", relativeTo: home)!.absoluteURL
}
