import SwiftUI
import GameVoiceCore

// MARK: - Compatibility wrapper → unified VoicePickerView

struct AppleVoicePickerView: View {
    @EnvironmentObject var vm: AppViewModel
    let selectedID: String
    let onSelect: (AppleVoiceInfo) -> Void

    var body: some View {
        VoicePickerView(
            selectedID: selectedID,
            initialProviderID: "apple",
            onSelect: { catalog in
                let info = AppleVoiceInfo(
                    identifier: catalog.identifier,
                    name: catalog.name,
                    language: catalog.languageCode,
                    qualityRank: {
                        // Catalog uses 4/3/1; AppleVoiceInfo uses 3/2/1
                        switch catalog.qualityRank {
                        case 4: return 3
                        case 3: return 2
                        default: return 1
                        }
                    }(),
                    gender: catalog.gender
                )
                onSelect(info)
            }
        )
        .environmentObject(vm)
    }
}
