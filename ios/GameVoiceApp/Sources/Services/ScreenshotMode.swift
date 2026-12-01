import Foundation
import UIKit
import GameVoiceCore

#if DEBUG
/// DEBUG-only App Store screenshot harness.
/// Enable with launch argument: `-ScreenshotMode YES`
/// Optional: `-AppUILanguage ru` (en|ru|es|fr|zh-Hans|ar) to pin in-app UI language.
enum ScreenshotMode {
    static var isEnabled: Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-ScreenshotMode") else { return false }
        let next = args.index(after: idx)
        return next < args.endIndex && args[next].uppercased() == "YES"
    }

    /// Forced in-app UI language code from `-AppUILanguage <code>`, if present.
    static var forcedUILanguageCode: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-AppUILanguage") else { return nil }
        let next = args.index(after: idx)
        guard next < args.endIndex else { return nil }
        return args[next]
    }

    static let sceneImageName = "ScreenshotScene"
    static let fakeGoogleKeyDisplay = "••••••••demokey••••••••"

    static func applyLaunchOverrides(to settings: inout AppSettings) {
        settings.demoModeEnabled = true
        settings.showDebugOverlay = false
        settings.selectedProviderID = .apple
        settings.subtitleLanguage = .english
        // Comfortable lower-third ROI matching the dialogue plate on ScreenshotScene.png
        settings.subtitleRegion = SubtitleRegion(x: 0.06, y: 0.78, width: 0.88, height: 0.10)
    }

    static func loadSceneImage(from bundle: Bundle = .main) -> UIImage? {
        if let img = UIImage(named: sceneImageName, in: bundle, compatibleWith: nil) {
            return img
        }
        if let url = bundle.url(forResource: sceneImageName, withExtension: "png"),
           let data = try? Data(contentsOf: url) {
            return UIImage(data: data)
        }
        return nil
    }

    /// Original characters (not real-game IP) for screenshot seeding.
    static func voicePreset(providerID: TTSProviderID = .apple) -> VoiceMapping {
        let pid = providerID.rawValue
        let mira = VoiceAssignment(
            providerID: pid,
            voiceID: "female_en",
            displayName: "Mira (Apple, Female)",
            gender: .female,
            languageCode: "en-US"
        )
        let kai = VoiceAssignment(
            providerID: pid,
            voiceID: "male_en",
            displayName: "Kai (Apple, Male)",
            gender: .male,
            languageCode: "en-US"
        )
        let narrator = VoiceAssignment(
            providerID: pid,
            voiceID: "female_en",
            displayName: "Narrator (Apple, Female)",
            gender: .female,
            languageCode: "en-US"
        )
        return VoiceMapping(
            narrator: narrator,
            initialTable: [
                "mira": mira,
                "kai": kai,
            ],
            activeProviderID: pid
        )
    }

    /// Lines cycled on the main HUD while screenshot mode is “live”.
    static let mockDialogue: [(speaker: String, text: String)] = [
        ("Mira", "We need to move — now."),
        ("Kai", "I've got the exit covered."),
        ("Mira", "Stay low. Lights ahead."),
        ("", "The alley falls quiet for a moment."),
    ]
}
#endif
