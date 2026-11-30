import SwiftUI
import GameVoiceCore

struct ContentView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var showSettings = false
    @State private var showStats = false

    var body: some View {
        NavigationStack {
            ZStack {
                CameraPreviewView()
                    .ignoresSafeArea()

                // Language error banner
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
                }

                // Subtitle region overlay
                SubtitleRegionOverlay()

                // Bottom HUD + ad banner (banner must not cover preview or subtitle region)
                VStack {
                    Spacer()
                    bottomHUD
                    BannerAdView()
                }
            }
            .navigationTitle("GameVoice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showStats = true } label: {
                        Image(systemName: "chart.bar")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(vm)
            }
            .sheet(isPresented: $showStats) {
                StatsView()
                    .environmentObject(vm)
            }
        }
    }

    // MARK: - Bottom HUD

    private var bottomHUD: some View {
        VStack(spacing: 8) {
            // Last subtitle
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
            }

            // Status bar
            HStack(spacing: 12) {
                // Audio route
                HStack(spacing: 4) {
                    Image(systemName: "speaker.wave.2")
                    Text(vm.routeDescription)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.9))

                Spacer()

                // Status
                Text(vm.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)

                Spacer()

                // Stats counters
                HStack(spacing: 4) {
                    Image(systemName: "waveform")
                    Text("\(vm.statsTracker.spokenCount)")
                }
                .font(.caption)
                .foregroundStyle(.green.opacity(0.9))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial)

            // Start/Stop + route picker
            HStack(spacing: 16) {
                // AVAudioRoutePickerView for Bluetooth speaker selection
                AudioRoutePickerButton()
                    .frame(width: 44, height: 44)

                Spacer()

                Button {
                    if vm.isRunning { vm.stop() } else { vm.start() }
                } label: {
                    HStack {
                        Image(systemName: vm.isRunning ? "stop.fill" : "play.fill")
                        Text(vm.isRunning ? "Стоп" : "Старт")
                            .fontWeight(.semibold)
                    }
                    .frame(minWidth: 120)
                    .padding(.vertical, 12)
                    .background(vm.isRunning ? Color.red : Color.green)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Spacer()

                // Demo mode indicator
                if vm.settings.demoModeEnabled {
                    Image(systemName: "play.rectangle")
                        .foregroundStyle(.orange)
                        .frame(width: 44, height: 44)
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppViewModel())
}
