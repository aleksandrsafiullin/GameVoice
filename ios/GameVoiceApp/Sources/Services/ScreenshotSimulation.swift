import Foundation
import GameVoiceCore

#if DEBUG
@MainActor
final class ScreenshotSimulation {
    private weak var vm: AppViewModel?
    private var timer: Timer?
    private var index = 0

    init(vm: AppViewModel) {
        self.vm = vm
    }

    func start() {
        guard let vm else { return }
        vm.isRunning = true
        vm.statusMessage = String(localized: "Capturing subtitles\u{2026}")
        applyLine(at: 0)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        index = (index + 1) % ScreenshotMode.mockDialogue.count
        applyLine(at: index)
    }

    private func applyLine(at i: Int) {
        guard let vm else { return }
        let line = ScreenshotMode.mockDialogue[i]
        if line.speaker.isEmpty {
            vm.lastSubtitle = line.text
        } else {
            vm.lastSubtitle = "\(line.speaker): \(line.text)"
        }
        vm.statsTracker.record(
            PipelineEvent(kind: .spoken, text: line.text, speaker: line.speaker.isEmpty ? nil : line.speaker)
        )
        vm.debugInfo.lastParsedSpeaker = line.speaker.isEmpty ? nil : line.speaker
        vm.debugInfo.lastParsedText = line.text
        vm.debugInfo.lastOCRText = vm.lastSubtitle
    }
}
#endif
