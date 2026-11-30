import SwiftUI
import AVFoundation
import GameVoiceCore

// MARK: - Full-screen Apple voice picker (NavigationStack push destination)

struct AppleVoicePickerView: View {
    @EnvironmentObject var vm: AppViewModel
    let selectedID: String
    let onSelect: (AppleVoiceInfo) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var voices: [AppleVoiceInfo] = []
    @State private var filter: AppleVoiceAssigner.GenderFilter = .all
    @State private var previewingID: String? = nil
    @State private var showDownloadHelp = false

    var body: some View {
        List {
            Section {
                Button(String(localized: "Download More Voices")) {
                    showDownloadHelp = true
                }
            }

            Section {
                Picker(String(localized: "Voice filter"), selection: $filter) {
                    Text(String(localized: "Voice filter: All")).tag(AppleVoiceAssigner.GenderFilter.all)
                    Text(String(localized: "Voice gender: Male")).tag(AppleVoiceAssigner.GenderFilter.male)
                    Text(String(localized: "Voice gender: Female")).tag(AppleVoiceAssigner.GenderFilter.female)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            Section {
                ForEach(displayedVoices, id: \.identifier) { info in
                    voiceRow(info)
                }
                if displayedVoices.isEmpty {
                    Text(String(localized: "Voice not installed"))
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button(String(localized: "Download More Voices")) {
                    showDownloadHelp = true
                }
            }
        }
        .navigationTitle(String(localized: "Select Apple Voice"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Done")) { dismiss() }
            }
        }
        .onAppear { refreshVoices() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshVoices() }
        }
        .alert(String(localized: "Download More Voices"), isPresented: $showDownloadHelp) {
            Button(String(localized: "Open Settings")) { openSettings() }
            Button(String(localized: "Done"), role: .cancel) {}
        } message: {
            Text(String(format: NSLocalizedString(
                "Voice download path", bundle: .main, comment: ""
            ), vm.settings.subtitleLanguage.displayName))
        }
    }

    private var displayedVoices: [AppleVoiceInfo] {
        AppleVoiceAssigner.sortedForPicker(
            AppleVoiceAssigner.filter(voices, by: filter)
        )
    }

    private func voiceRow(_ info: AppleVoiceInfo) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name)
                    .fontWeight(info.identifier == selectedID ? .semibold : .regular)
                Text(qualityBadge(info.qualityRank))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Preview")) {
                preview(info)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(previewingID == info.identifier)

            if info.identifier == selectedID {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect(info)
            dismiss()
        }
    }

    private func qualityBadge(_ rank: Int) -> String {
        switch rank {
        case 3: return String(localized: "Voice quality: Premium")
        case 2: return String(localized: "Voice quality: Enhanced")
        default: return String(localized: "Voice quality: Default")
        }
    }

    private func refreshVoices() {
        voices = vm.appleVoicesForSubtitleLanguage()
    }

    private func preview(_ info: AppleVoiceInfo) {
        previewingID = info.identifier
        Task {
            let p = AppleTTSProvider()
            guard p.selectVoice(identifier: info.identifier) else {
                previewingID = nil
                return
            }
            do {
                let data = try await p.synthesize(text: info.name)
                try await AudioSessionManager.shared.play(data: data)
            } catch {}
            previewingID = nil
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
