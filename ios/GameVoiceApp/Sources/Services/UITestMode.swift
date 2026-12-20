import Foundation
import UIKit
import GameVoiceCore

/// Harness for XCUITests that exercise main-screen hit testing.
/// Enable with launchEnvironment `UITEST_MODE=YES` and/or `-UITestMode YES`.
///
/// Differs from ScreenshotMode: does **not** auto-start recognition, forces a
/// mid-screen ROI (clear of the bottom HUD), and injects mock 0.5×/1×/3× lenses
/// so the lens strip exists on Simulator.
enum UITestMode {
    /// Exercise the real first-run flow with a controlled camera outcome.
    static var setupScenario: String? {
#if DEBUG
        if isEnabled { return ProcessInfo.processInfo.environment["UITEST_SETUP"] }
#endif
        return nil
    }

    static var isEnabled: Bool {
#if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["UITEST_MODE"]?.uppercased() == "YES" { return true }
        let args = ProcessInfo.processInfo.arguments
        // XCTest sometimes flattens flags; accept both "-UITestMode YES" and lone token forms.
        if args.contains("-UITestModeYES") { return true }
        guard let idx = args.firstIndex(of: "-UITestMode") else { return false }
        let next = args.index(after: idx)
        return next < args.endIndex && args[next].uppercased() == "YES"
#else
        return false
#endif
    }

#if DEBUG
    /// A fixed frame, independent of the selected ROI. The real Vision and
    /// speech pipeline must read only the line inside the centered rectangle.
    static func setupFrame(language: SubtitleLanguage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 720, height: 1080)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.08, green: 0.13, blue: 0.2, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let lines = [(200, "Outside the frame"), (510, language == .russian ? "Мы на месте." : "Ready to go.")]
            for (y, line) in lines {
                (line as NSString).draw(in: CGRect(x: 0, y: y, width: 720, height: 80), withAttributes: [
                    .paragraphStyle: style, .font: UIFont.boldSystemFont(ofSize: 48), .foregroundColor: UIColor.white
                ])
            }
        }
    }
#endif

    static func applyLaunchOverrides(to settings: inout AppSettings) {
        if let scenario = setupScenario {
            if scenario != "resume" { settings = AppSettings() }
            return
        }
        settings.setupStep = .complete
        settings.showDebugOverlay = false
        settings.selectedProviderID = .apple
        settings.subtitleLanguage = .english
        settings.selectedCameraLens = CameraLensKind.wide.rawValue
        // Mid-screen ROI — clear of the bottom HUD so drag tests aren't covered.
        settings.subtitleRegion = SubtitleRegion(x: 0.25, y: 0.32, width: 0.50, height: 0.22)
    }

    /// Stable lens strip for Simulator / devices without multi-cam discovery.
    static var mockLenses: [CameraLensOption] {
        CameraLensCatalog.options(
            hasUltraWide: true,
            hasWide: true,
            hasTelephoto: true,
            ultraWideFactor: 0.5,
            telephotoFactor: 3.0
        )
    }
}

