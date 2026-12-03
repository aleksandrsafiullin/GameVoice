import SwiftUI
import GameVoiceCore

@main
struct GameVoiceApp: App {
    @StateObject private var vm = AppViewModel()
    @StateObject private var languageStore = AppLanguageStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .environmentObject(languageStore)
                // Live UI language: locale + RTL; strings resolve via L10n → pinned .lproj.
                .environment(\.locale, languageStore.locale)
                .environment(\.layoutDirection, languageStore.layoutDirection)
                // Do NOT `.id(language)` the root — that remounts ContentView and
                // dismisses the Settings sheet. Views observe languageStore instead.
                .onChange(of: languageStore.selection) { _, _ in
                    vm.relocalizeUserFacingStrings()
                }
                .onAppear {
                    vm.relocalizeUserFacingStrings()
                    IdleTimerController.shared.updateSession(running: vm.isRunning)
                    IdleTimerController.shared.updateScenePhase(scenePhase)
                    AppOpenAdController.shared.handleColdLaunch(
                        isAdFree: vm.adFree.isAdFree,
                        isSessionRunning: vm.isRunning,
                        screenshotMode: isScreenshotMode
                    )
                }
                .onChange(of: scenePhase) { _, phase in
                    // Keep screen awake only while session runs in foreground.
                    IdleTimerController.shared.updateScenePhase(phase)
                    guard phase == .active else { return }
                    AppOpenAdController.shared.handleForeground(
                        isAdFree: vm.adFree.isAdFree,
                        isSessionRunning: vm.isRunning,
                        screenshotMode: isScreenshotMode
                    )
                }
        }
    }

    private var isScreenshotMode: Bool {
#if DEBUG
        vm.screenshotModeEnabled
#else
        false
#endif
    }
}
