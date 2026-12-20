import SwiftUI
import UIKit
import GameVoiceCore

struct ContentView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var languageStore: AppLanguageStore
    @ObservedObject private var adFree = AdFreeEntitlement.shared
    @State private var showSettings = false
    @State private var showStats = false
    @State private var showStatusSummary = false
    @State private var showFramingHint = false
    /// Bumped on size / orientation change so portrait→landscape→portrait
    /// re-applies frames. Do NOT remount the camera via `.id(size)` — that left
    /// a stale landscape-sized host and shifted portrait UI half off-screen.
    @State private var layoutEpoch: Int = 0
    /// Last GeometryReader size we reacted to (orientation / split changes).
    @State private var lastLaidOutSize: CGSize = .zero

    var body: some View {
        let _ = languageStore.selection
        let step = vm.visibleStep
        NavigationStack {
            Group {
                if step == .region || step == .complete {
                    cameraScreen(adjusting: step == .region)
                } else {
                    RecognitionSetupView(step: step)
                        .id(step)
                }
            }
            .navigationTitle(navigationTitle(step))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step == .complete {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showStats = true } label: {
                            Image(systemName: "chart.bar")
                        }
                        .accessibilityIdentifier("stats-button")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if !vm.settings.showDebugOverlay {
                            Button {
                                showStatusSummary.toggle()
                            } label: {
                                Image(systemName: showStatusSummary ? "info.circle.fill" : "info.circle")
                            }
                            .accessibilityLabel(L10n.t(showStatusSummary ? "Hide voice details" : "Show voice details"))
                            .accessibilityIdentifier("status-summary-toggle")
                        }
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityIdentifier("settings-button")
                    }
                } else if step != .interfaceLanguage && vm.settings.setupStep != .complete {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: vm.previousSetupStep) { Image(systemName: "chevron.backward") }
                            .disabled(vm.cameraState == .starting || vm.isSwitchingLens)
                            .accessibilityLabel(L10n.t("setup.back"))
                            .accessibilityIdentifier("setup-back")
                    }
                    if step == .region {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                vm.commitSubtitleRegion(.centered)
                            } label: {
                                Image(systemName: "viewfinder")
                            }
                            .accessibilityLabel(L10n.t("setup.center"))
                            .accessibilityIdentifier("setup-center")
                        }
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showStats) {
                StatsView().environmentObject(vm)
            }
            .alert(L10n.t("Lens unavailable"), isPresented: $vm.lensSwitchFailed) {
                Button(L10n.t("OK"), role: .cancel) {}
            }
        }
    }

    private func navigationTitle(_ step: RecognitionSetupStep) -> String {
        if step == .complete { return "GameVoice  ·  " + vm.settings.subtitleLanguage.displayName }
        guard vm.settings.setupStep != .complete,
              let index = RecognitionSetupStep.allCases.firstIndex(of: step) else { return "GameVoice" }
        return "GameVoice  ·  " + L10n.format("setup.step", index + 1, RecognitionSetupStep.allCases.count - 1)
    }

    /// Leave identical space for controls during region selection and capture.
    /// An ad, caption or voice card must never move the chosen camera crop.
    private func cameraScreen(adjusting: Bool) -> some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let bannerHeight: CGFloat = vm.adProvider.isEnabled && adFree.isLoaded && !adFree.isAdFree ? 50 : 0
            let controlsHeight: CGFloat = (wide ? 88 : 136) + bannerHeight
            let size = CGSize(width: geo.size.width.rounded(),
                              height: max(1, geo.size.height.rounded() - controlsHeight))
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    // Same frame as SubtitleRegionOverlay — keep bounds identical for OCR.
                    CameraPreviewContainer()
                        .frame(width: size.width, height: size.height)
                        .allowsHitTesting(false)
                        // layoutEpoch is part of a11y value so SwiftUI re-runs updateUIView
                        // after rotation without remounting (remount left stale landscape frames).
                        .accessibilityIdentifier("camera-preview-host")
                        .accessibilityValue("\(Int(size.width))x\(Int(size.height))#\(layoutEpoch)")

                    if !adjusting && vm.settings.showDebugOverlay {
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
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(width: size.width, height: size.height)
                        .accessibilityElement(children: .contain)

                    if !adjusting {
                        VStack(spacing: 0) {
                            if showStatusSummary && !vm.settings.showDebugOverlay {
                                statusSummary.allowsHitTesting(false)
                            } else if showFramingHint && vm.isRunning && vm.lastSubtitle.isEmpty {
                                Text(L10n.t("capture.check") + "  ·  " + vm.settings.subtitleLanguage.displayName)
                                    .font(.footnote.weight(.medium))
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(.white)
                                    .padding(10)
                                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                                    .padding(8)
                                    .accessibilityIdentifier("capture-hint")
                                    .allowsHitTesting(false)
                            }
                            Spacer(minLength: 0)
                            if !vm.lastSubtitle.isEmpty {
                                caption(height: size.height * 0.32)
                            }
                        }
                        .frame(width: size.width, height: size.height)
                    }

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

                Group {
                    if adjusting {
                        regionControls(wide: wide)
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            if !wide && vm.availableLenses.count > 1 { lensPicker() }
                            bottomHUD(wide: wide)
                            BannerAdView()
                        }
                    }
                }
                .frame(width: size.width, height: controlsHeight)
                .background(Color.black)
            }
        }
        .background(Color.black.ignoresSafeArea(edges: [.bottom, .horizontal]))
        .onAppear { if vm.usesDemoFrames && UITestMode.setupScenario == nil { showStatusSummary = true } }
        .task(id: vm.isRunning) {
            showFramingHint = false
            guard vm.isRunning else { return }
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled && vm.lastSubtitle.isEmpty { showFramingHint = true }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIDevice.orientationDidChangeNotification
        )) { _ in
            layoutEpoch &+= 1
            vm.cameraService?.refreshOrientation()
        }
    }

    private func regionControls(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 3))
        return layout {
            if vm.availableLenses.count > 1 {
                let row = wide ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
                row {
                    Text(L10n.t("setup.defaultCamera"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.8)
                    lensPicker(adjusting: true)
                }
                .frame(maxWidth: wide ? 180 : nil)
            }
            ViewThatFits(in: .vertical) {
                Text(L10n.t("setup.regionHelp")).fixedSize(horizontal: false, vertical: true)
                ScrollView { Text(L10n.t("setup.regionHelp")) }
                    .accessibilityIdentifier("setup-region-help-scroll")
            }
            .font(.footnote)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            SetupAction(title: "setup.confirmRegion", icon: "checkmark", id: "setup-confirm-region",
                        controlSize: .regular) {
                vm.setSetupStep(.voice)
            }
            .disabled(vm.isSwitchingLens)
            .frame(maxWidth: wide ? 255 : 540)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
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
        case .openAI: return "OpenAI Realtime"
        }
    }

    // MARK: - Lens picker

    private func lensPicker(adjusting: Bool = false) -> some View {
        HStack(spacing: 6) {
            ForEach(vm.availableLenses) { lens in
                let selected = vm.selectedLensKind == lens.kind
                Button {
                    vm.selectLens(lens.kind)
                } label: {
                    Text(lens.label)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? .black : .white)
                        .frame(minWidth: 44, minHeight: 32)
                        .background(selected ? Color.yellow : .white.opacity(0.15), in: Capsule())
                        .frame(minHeight: adjusting ? 44 : 40)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("lens-\(lens.kind.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityValue(UITestMode.isEnabled ? (selected ? "selected" : "unselected") : "")
            }
        }
        .buttonStyle(.plain)
        .disabled(vm.isSwitchingLens)
        .fixedSize()
        .background {
            // Keep the test marker separate so lens-* buttons stay queryable.
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityIdentifier("lens-picker")
                .accessibilityValue("\(vm.availableLenses.count)")
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Bottom HUD

    private func caption(height: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            Text(vm.lastSubtitle)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(vm.lastSubtitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.headline)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 24)
        .accessibilityIdentifier("live-subtitle")
        .frame(maxHeight: height, alignment: .bottom)
    }

    private func bottomHUD(wide: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                if wide && vm.availableLenses.count > 1 { lensPicker() }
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
            .padding(.horizontal, 16).padding(.vertical, wide ? 0 : 4)
            .background(Color.white.opacity(0.12))

            HStack(spacing: 16) {
                AudioRoutePickerButton().frame(width: 44, height: 44)
                Spacer()
                Button {
                    if vm.isRunning { vm.stop() } else { vm.start() }
                } label: {
                    HStack {
                        Image(systemName: vm.isRunning ? "stop.fill" : "play.fill")
                        Text(vm.isRunning ? L10n.t("Stop") : L10n.t("setup.start"))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .fontWeight(.semibold)
                    }
                    .frame(minWidth: 120, maxWidth: 320)
                    .padding(.vertical, 12)
                    .background(vm.isRunning ? Color.red : Color.green)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .disabled(!vm.speechReady)
                .accessibilityIdentifier("start-stop-button")
                .accessibilityValue(vm.isRunning ? "running" : "stopped")
                Spacer()
                if vm.usesDemoFrames {
                    Image(systemName: "play.rectangle").foregroundStyle(.orange).frame(width: 44, height: 44)
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, wide ? 0 : 6)
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppViewModel())
        .environmentObject(AppLanguageStore())
}
