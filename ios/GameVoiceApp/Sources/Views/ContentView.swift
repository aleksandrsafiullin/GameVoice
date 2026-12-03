import SwiftUI
import UIKit
import GameVoiceCore

struct ContentView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var languageStore: AppLanguageStore
    @State private var showSettings = false
    @State private var showStats = false
    /// Bumped on size / orientation change so portrait→landscape→portrait
    /// re-applies frames. Do NOT remount the camera via `.id(size)` — that left
    /// a stale landscape-sized host and shifted portrait UI half off-screen.
    @State private var layoutEpoch: Int = 0
    /// Last GeometryReader size we reacted to (orientation / split changes).
    @State private var lastLaidOutSize: CGSize = .zero

    var body: some View {
        // Observe selection so L10n.t call sites re-evaluate without remounting.
        let _ = languageStore.selection
        NavigationStack {
            GeometryReader { geo in
                // Always use live GeometryReader size. Caching a PreferenceKey
                // measured from a ZStack already framed to the old size stuck at
                // landscape width after rotate-back, clipping status/caption panels.
                let size = CGSize(
                    width: geo.size.width.rounded(),
                    height: geo.size.height.rounded()
                )
                // Bottom-aligned ZStack: HUD keeps intrinsic height (no maxHeight:.infinity
                // frame that claims the whole screen for hits). Camera never steals taps.
                ZStack(alignment: .bottom) {
                    // Same frame as SubtitleRegionOverlay — keep bounds identical for OCR.
                    CameraPreviewContainer()
                        .frame(width: size.width, height: size.height)
                        .allowsHitTesting(false)
                        // layoutEpoch is part of a11y value so SwiftUI re-runs updateUIView
                        // after rotation without remounting (remount left stale landscape frames).
                        .accessibilityIdentifier("camera-preview-host")
                        .accessibilityValue("\(Int(size.width))x\(Int(size.height))#\(layoutEpoch)")

                    if let err = vm.languageError {
                        VStack {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .padding(8)
                                .background(Color.red.opacity(0.85))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .padding(.horizontal, 16)
                            Spacer()
                        }
                        .padding(.top, 60)
                        .frame(width: size.width, height: size.height)
                        .allowsHitTesting(false)
                    }

                    if vm.settings.showDebugOverlay {
                        DebugOverlayView()
                            .frame(width: size.width, height: size.height)
                            .allowsHitTesting(false)
                    }

                    // Pure SwiftUI ROI: hit region is contentShape(ROI+handles) only.
                    // No UIKit PassthroughContainer — that hosting view ate every tap.
                    // Do NOT put accessibilityIdentifier on this wrapper — it collapses
                    // the inner roi-hit-target out of the XCUITest tree.
                    SubtitleRegionOverlay()
                        .environmentObject(vm)
                        .frame(width: size.width, height: size.height)
                        .accessibilityElement(children: .contain)

                    VStack(spacing: 0) {
                        if !vm.settings.showDebugOverlay {
                            statusSummary
                        }
                        if vm.availableLenses.count > 1 {
                            lensPicker
                        }
                        bottomHUD
                        BannerAdView()
                    }
                    // Do NOT put accessibilityIdentifier/value on this VStack —
                    // SwiftUI propagates them onto every child and stomps lens/Start ids.
                    .accessibilityElement(children: .contain)
                    // Constrain HUD to the live canvas width so voice/caption cards
                    // reflow after rotation (not leftover landscape frames).
                    .frame(width: size.width)

                    if UITestMode.isEnabled {
                        Color.clear
                            .frame(width: 1, height: 1)
                            .accessibilityIdentifier("uitest-mode-flag")
                            .accessibilityValue("uitest")
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: size.width, height: size.height)
                .onChange(of: size) { _, newSize in
                    guard newSize.width > 0, newSize.height > 0 else { return }
                    if abs(newSize.width - lastLaidOutSize.width) > 0.5
                        || abs(newSize.height - lastLaidOutSize.height) > 0.5 {
                        lastLaidOutSize = newSize
                        layoutEpoch &+= 1
                        vm.cameraService?.refreshOrientation()
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIDevice.orientationDidChangeNotification
            )) { _ in
                layoutEpoch &+= 1
                vm.cameraService?.refreshOrientation()
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("GameVoice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showStats = true } label: {
                        Image(systemName: "chart.bar")
                    }
                    .accessibilityIdentifier("stats-button")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityIdentifier("settings-button")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showStats) {
                StatsView().environmentObject(vm)
            }
        }
    }

    // MARK: - Compact status

    private var statusSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Label(providerLabel(vm.settings.selectedProviderID), systemImage: "waveform")
                Spacer(minLength: 8)
                Label(vm.settings.subtitleLanguage.displayName, systemImage: "text.bubble")
            }
            .font(.caption.weight(.semibold))

            ForEach(statusVoiceRows, id: \.label) { row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.label)
                        .fontWeight(.medium)
                        .frame(minWidth: 56, idealWidth: 72, alignment: .leading)
                        .layoutPriority(1)
                    Text("→")
                        .opacity(0.5)
                    Text(row.voice)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(0)
                }
                .font(.caption2)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .accessibilityIdentifier("status-summary")
    }

    private var statusVoiceRows: [(label: String, voice: String)] {
        let pid = vm.settings.selectedProviderID.rawValue
        var rows: [(String, String)] = []
        if vm.voiceMapping.narrator.providerID == pid {
            rows.append((L10n.t("Narrator"), shortVoiceName(vm.voiceMapping.narrator)))
        }
        for entry in vm.voiceMapping.allMappedNames.prefix(6)
        where entry.assignment.providerID == pid {
            rows.append((entry.normalizedName.capitalized, shortVoiceName(entry.assignment)))
        }
        return rows
    }

    private func shortVoiceName(_ a: VoiceAssignment) -> String {
        if let open = a.displayName.firstIndex(of: "("),
           let close = a.displayName.firstIndex(of: ")") {
            let inner = a.displayName[a.displayName.index(after: open)..<close]
                .trimmingCharacters(in: .whitespaces)
            if !inner.isEmpty { return inner }
        }
        if !a.displayName.isEmpty { return a.displayName }
        return a.voiceID.split(separator: ".").last.map(String.init) ?? a.voiceID
    }

    private func providerLabel(_ id: TTSProviderID) -> String {
        switch id {
        case .apple: return "Apple"
        case .googleCloud: return "Google Cloud TTS"
        case .azureNeural: return "Azure Neural TTS"
        }
    }

    // MARK: - Lens picker

    private var lensPicker: some View {
        HStack(spacing: 8) {
            ForEach(vm.availableLenses) { lens in
                let selected = vm.selectedLensKind == lens.kind
                Button {
                    vm.selectLens(lens.kind)
                } label: {
                    Text(lens.label)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? .yellow : .white)
                        .frame(minWidth: 40, minHeight: 32)
                        .background(
                            Capsule()
                                .fill(selected
                                      ? Color.white.opacity(0.22)
                                      : Color.black.opacity(0.35))
                        )
                }
                .accessibilityIdentifier("lens-\(lens.kind.rawValue)")
                .accessibilityValue(selected ? "selected" : "unselected")
            }
            // Marker only — keep it off the button HStack so lens-* children stay queryable.
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityIdentifier("lens-picker")
                .accessibilityValue("\(vm.availableLenses.count)")
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Bottom HUD

    private var bottomHUD: some View {
        VStack(spacing: 8) {
            if !vm.lastSubtitle.isEmpty {
                Text(vm.lastSubtitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("live-subtitle")
            }

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "speaker.wave.2")
                    Text(vm.routeDescription).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.white.opacity(0.9))

                Spacer()

                Text(vm.statusMessage)
                    .font(.caption).foregroundStyle(.white.opacity(0.9)).lineLimit(1)

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "waveform")
                    Text("\(vm.statsTracker.spokenCount)")
                }
                .font(.caption).foregroundStyle(.green.opacity(0.9))
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(.ultraThinMaterial)

            HStack(spacing: 16) {
                AudioRoutePickerButton().frame(width: 44, height: 44)
                Spacer()
                Button {
                    if vm.isRunning { vm.stop() } else { vm.start() }
                } label: {
                    HStack {
                        Image(systemName: vm.isRunning ? "stop.fill" : "play.fill")
                        Text(vm.isRunning ? L10n.t("Stop") : L10n.t("Start"))
                            .fontWeight(.semibold)
                    }
                    .frame(minWidth: 120)
                    .padding(.vertical, 12)
                    .background(vm.isRunning ? Color.red : Color.green)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityIdentifier("start-stop-button")
                .accessibilityValue(vm.isRunning ? "running" : "stopped")
                Spacer()
                if vm.settings.demoModeEnabled {
                    Image(systemName: "play.rectangle").foregroundStyle(.orange).frame(width: 44, height: 44)
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 8)
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppViewModel())
        .environmentObject(AppLanguageStore())
}
