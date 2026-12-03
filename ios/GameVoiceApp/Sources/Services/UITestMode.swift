import Foundation
import GameVoiceCore

/// Harness for XCUITests that exercise main-screen hit testing.
/// Enable with launchEnvironment `UITEST_MODE=YES` and/or `-UITestMode YES`.
///
/// Differs from ScreenshotMode: does **not** auto-start recognition, forces a
/// mid-screen ROI (clear of the bottom HUD), and injects mock 0.5×/1×/3× lenses
/// so the lens strip exists on Simulator.
enum UITestMode {
    static var isEnabled: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["UITEST_MODE"]?.uppercased() == "YES" { return true }
        let args = ProcessInfo.processInfo.arguments
        // XCTest sometimes flattens flags; accept both "-UITestMode YES" and lone token forms.
        if args.contains("-UITestModeYES") { return true }
        guard let idx = args.firstIndex(of: "-UITestMode") else { return false }
        let next = args.index(after: idx)
        return next < args.endIndex && args[next].uppercased() == "YES"
    }

    static func applyLaunchOverrides(to settings: inout AppSettings) {
        settings.demoModeEnabled = true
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

