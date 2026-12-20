import SwiftUI
import GameVoiceCore

#if DEBUG
// A hosted unit test must start its SKTestSession before the first StoreKit
// request. Starting the regular app here would open the sandbox storefront
// from the transaction listener. UI tests launch the regular app separately.
@main
enum DebugLauncher {
    @MainActor
    static func main() {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            UnitTestHost.main()
        } else {
            GameVoiceApp.main()
        }
    }
}

private struct UnitTestHost: App {
    var body: some Scene { WindowGroup { Color.clear } }
}
#endif

#if !DEBUG
@main
#endif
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
                    vm.refreshCamera()
                    AppOpenAdController.shared.handleColdLaunch(vm)
                }
                .onChange(of: scenePhase) { _, phase in
                    // Keep screen awake only while session runs in foreground.
                    IdleTimerController.shared.updateScenePhase(phase)
                    guard phase == .active else { return }
                    vm.refreshCamera()
                    guard vm.visibleStep == .complete else { return }
                    AppOpenAdController.shared.handleForeground(vm)
                }
        }
    }
}
