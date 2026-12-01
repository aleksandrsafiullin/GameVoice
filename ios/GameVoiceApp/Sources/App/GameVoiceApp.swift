import SwiftUI
import GameVoiceCore

@main
struct GameVoiceApp: App {
    @StateObject private var vm = AppViewModel()
    @StateObject private var languageStore = AppLanguageStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .environmentObject(languageStore)
                // Live UI language: locale + RTL + Bundle.main override (see AppUILanguage).
                .environment(\.locale, languageStore.locale)
                .environment(\.layoutDirection, languageStore.layoutDirection)
                // Remount so String(localized:) call sites re-evaluate after Bundle override.
                .id(languageStore.selection.rawValue)
                .onChange(of: languageStore.selection) { _, _ in
                    vm.relocalizeUserFacingStrings()
                }
        }
    }
}
