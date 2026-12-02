import SwiftUI
import GameVoiceCore

// MARK: - Draggable / resizable rectangle marking the subtitle OCR region.
// Drawing uses local draft state during the gesture. The shared model /
// UserDefaults / OCR settings are updated once on gesture end.

struct SubtitleRegionOverlay: View {
    @EnvironmentObject var vm: AppViewModel

    @State private var coordinator = SubtitleRegionGestureCoordinator()
    /// Seeded once from vm; thereafter driven by coordinator until commit.
    @State private var didSeed = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let region = coordinator.display
            let rect = Self.pixelRect(region, in: size)

            ZStack {
                // Dimmed outside
                Rectangle()
                    .fill(Color.black.opacity(0.25))
                    .mask(
                        Rectangle()
                            .fill(.black)
                            .overlay(
                                Rectangle()
                                    .frame(width: rect.width, height: rect.height)
                                    .position(x: rect.midX, y: rect.midY)
                                    .blendMode(.destinationOut)
                            )
                    )
                    .allowsHitTesting(false)

                // Selection rect
                Rectangle()
                    .stroke(Color.yellow, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)

                // Corner handles (>=44pt hit targets)
                cornerHandles(rect: rect, size: size)

                // Label
                Text(String(localized: "Subtitle Region"))
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .padding(2)
                    .background(Color.black.opacity(0.5))
                    .position(x: rect.midX, y: rect.minY - 10)
                    .allowsHitTesting(false)

                // Move hit area = interior of the rect (handles take corners)
                Color.clear
                    .frame(width: max(0, rect.width - 44), height: max(0, rect.height - 44))
                    .position(x: rect.midX, y: rect.midY)
                    .contentShape(Rectangle())
                    .gesture(moveGesture(size: size))
            }
            .onAppear { seedIfNeeded() }
            .onChange(of: vm.settings.subtitleRegion) { _, newValue in
                // External changes (settings reset / screenshot mode) — ignore mid-gesture.
                guard !coordinator.isGestureActive else { return }
                coordinator = SubtitleRegionGestureCoordinator(committed: newValue)
            }
        }
    }

    // MARK: - Corner handles (resize)

    private func cornerHandles(rect: CGRect, size: CGSize) -> some View {
        Group {
            handle(at: CGPoint(x: rect.minX, y: rect.minY), size: size) { dx, dy in
                resize(dLeft: dx, dTop: dy, in: size)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.minY), size: size) { dx, dy in
                resize(dRight: dx, dTop: dy, in: size)
            }
            handle(at: CGPoint(x: rect.minX, y: rect.maxY), size: size) { dx, dy in
                resize(dLeft: dx, dBottom: dy, in: size)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.maxY), size: size) { dx, dy in
                resize(dRight: dx, dBottom: dy, in: size)
            }
        }
    }

    private func handle(
        at position: CGPoint,
        size: CGSize,
        onDrag: @escaping (_ dNormX: Double, _ dNormY: Double) -> Void
    ) -> some View {
        // Visual 20pt knob inside a 44×44 hit target (HIG minimum).
        ZStack {
            Circle()
                .fill(Color.yellow)
                .frame(width: 20, height: 20)
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .position(position)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    beginIfNeeded()
                    let dx = Double(value.translation.width / size.width)
                    let dy = Double(value.translation.height / size.height)
                    onDrag(dx, dy)
                }
                .onEnded { _ in commitGesture() }
        )
    }

    // MARK: - Move

    private func moveGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                beginIfNeeded()
                guard let base = coordinator.gestureBase else { return }
                let dx = Double(value.translation.width / size.width)
                let dy = Double(value.translation.height / size.height)
                let next = SubtitleRegionGestureCoordinator.moved(
                    base: base, dNormX: dx, dNormY: dy
                )
                coordinator.updateDraft(next)
            }
            .onEnded { _ in commitGesture() }
    }

    // MARK: - Gesture lifecycle

    private func seedIfNeeded() {
        guard !didSeed else { return }
        coordinator = SubtitleRegionGestureCoordinator(committed: vm.settings.subtitleRegion)
        didSeed = true
    }

    private func beginIfNeeded() {
        if !coordinator.isGestureActive {
            coordinator.beginGesture(from: coordinator.display)
        }
    }

    private func resize(
        dLeft: Double = 0, dRight: Double = 0,
        dTop: Double = 0, dBottom: Double = 0,
        in size: CGSize
    ) {
        guard let base = coordinator.gestureBase else { return }
        let next = SubtitleRegionGestureCoordinator.resized(
            base: base,
            dLeft: dLeft, dRight: dRight,
            dTop: dTop, dBottom: dBottom
        )
        coordinator.updateDraft(next)
    }

    private func commitGesture() {
        let committed = coordinator.endGesture()
        vm.commitSubtitleRegion(committed)
#if DEBUG
        print("[ROI] commit #\(vm.subtitleRegionCommitCount) region=\(committed)")
#endif
    }

    // MARK: - Helpers

    private static func pixelRect(_ r: SubtitleRegion, in size: CGSize) -> CGRect {
        CGRect(
            x: r.x * size.width,
            y: r.y * size.height,
            width: r.width * size.width,
            height: r.height * size.height
        )
    }
}

#Preview {
    SubtitleRegionOverlay()
        .background(Color.gray)
        .environmentObject(AppViewModel())
}
