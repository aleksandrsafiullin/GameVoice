import SwiftUI
import GameVoiceCore

// MARK: - Draggable / resizable rectangle marking the subtitle OCR region.
// Drawing uses local draft state during the gesture. The shared model /
// UserDefaults / OCR settings are updated once on gesture end.
//
// Hit-testing: move is under the handles; handles use highPriorityGesture so
// corners/edges win over move. The overlay sits above the bottom HUD in
// ContentView so bottom-corner handles are reachable.

struct SubtitleRegionOverlay: View {
    @EnvironmentObject var vm: AppViewModel

    @State private var coordinator = SubtitleRegionGestureCoordinator()
    @State private var didSeed = false

    private static let handleHit: CGFloat = 44
    private static let handleVisual: CGFloat = 18
    private static let edgeThickness: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let region = coordinator.display
            let rect = Self.pixelRect(region, in: size)

            ZStack {
                // Dimmed outside — never interactive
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

                Rectangle()
                    .stroke(Color.yellow, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)

                Text(String(localized: "Subtitle Region"))
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .padding(2)
                    .background(Color.black.opacity(0.5))
                    .position(x: rect.midX, y: max(8, rect.minY - 10))
                    .allowsHitTesting(false)

                // Move FIRST (under handles). Inset so corners belong to handles.
                Color.clear
                    .frame(
                        width: max(0, rect.width - Self.handleHit),
                        height: max(0, rect.height - Self.handleHit)
                    )
                    .position(x: rect.midX, y: rect.midY)
                    .contentShape(Rectangle())
                    .gesture(moveGesture(size: size))

                // Edges then corners ON TOP with highPriorityGesture.
                edgeHandles(rect: rect, size: size)
                cornerHandles(rect: rect, size: size)
            }
            .onAppear { seedIfNeeded() }
            .onChange(of: vm.settings.subtitleRegion) { _, newValue in
                guard !coordinator.isGestureActive else { return }
                coordinator = SubtitleRegionGestureCoordinator(committed: newValue)
            }
        }
        // No full-rect contentShape — empty areas must pass hits through to the HUD.
    }

    // MARK: - Corner handles

    private func cornerHandles(rect: CGRect, size: CGSize) -> some View {
        Group {
            handle(at: CGPoint(x: rect.minX, y: rect.minY), size: size, visual: true) { dx, dy in
                resize(dLeft: dx, dTop: dy)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.minY), size: size, visual: true) { dx, dy in
                resize(dRight: dx, dTop: dy)
            }
            handle(at: CGPoint(x: rect.minX, y: rect.maxY), size: size, visual: true) { dx, dy in
                resize(dLeft: dx, dBottom: dy)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.maxY), size: size, visual: true) { dx, dy in
                resize(dRight: dx, dBottom: dy)
            }
        }
    }

    // MARK: - Edge handles (mid-side)

    private func edgeHandles(rect: CGRect, size: CGSize) -> some View {
        let inset = Self.handleHit / 2
        return Group {
            // Top
            edgeHit(
                frame: CGRect(
                    x: rect.minX + inset, y: rect.minY - Self.edgeThickness / 2,
                    width: max(0, rect.width - Self.handleHit), height: Self.edgeThickness
                ),
                size: size
            ) { _, dy in resize(dTop: dy) }
            // Bottom
            edgeHit(
                frame: CGRect(
                    x: rect.minX + inset, y: rect.maxY - Self.edgeThickness / 2,
                    width: max(0, rect.width - Self.handleHit), height: Self.edgeThickness
                ),
                size: size
            ) { _, dy in resize(dBottom: dy) }
            // Left
            edgeHit(
                frame: CGRect(
                    x: rect.minX - Self.edgeThickness / 2, y: rect.minY + inset,
                    width: Self.edgeThickness, height: max(0, rect.height - Self.handleHit)
                ),
                size: size
            ) { dx, _ in resize(dLeft: dx) }
            // Right
            edgeHit(
                frame: CGRect(
                    x: rect.maxX - Self.edgeThickness / 2, y: rect.minY + inset,
                    width: Self.edgeThickness, height: max(0, rect.height - Self.handleHit)
                ),
                size: size
            ) { dx, _ in resize(dRight: dx) }
        }
    }

    private func handle(
        at position: CGPoint,
        size: CGSize,
        visual: Bool,
        onDrag: @escaping (_ dNormX: Double, _ dNormY: Double) -> Void
    ) -> some View {
        ZStack {
            if visual {
                Circle()
                    .fill(Color.yellow)
                    .frame(width: Self.handleVisual, height: Self.handleVisual)
            }
        }
        .frame(width: Self.handleHit, height: Self.handleHit)
        .contentShape(Rectangle())
        .position(position)
        .highPriorityGesture(dragGesture(size: size, onDrag: onDrag))
    }

    private func edgeHit(
        frame: CGRect,
        size: CGSize,
        onDrag: @escaping (_ dNormX: Double, _ dNormY: Double) -> Void
    ) -> some View {
        Color.clear
            .frame(width: frame.width, height: frame.height)
            .contentShape(Rectangle())
            .position(x: frame.midX, y: frame.midY)
            .highPriorityGesture(dragGesture(size: size, onDrag: onDrag))
    }

    private func dragGesture(
        size: CGSize,
        onDrag: @escaping (_ dNormX: Double, _ dNormY: Double) -> Void
    ) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                beginIfNeeded()
                let dx = Double(value.translation.width / size.width)
                let dy = Double(value.translation.height / size.height)
                onDrag(dx, dy)
            }
            .onEnded { _ in commitGesture() }
    }

    private func moveGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                beginIfNeeded()
                guard let base = coordinator.gestureBase else { return }
                let dx = Double(value.translation.width / size.width)
                let dy = Double(value.translation.height / size.height)
                coordinator.updateDraft(
                    SubtitleRegionGestureCoordinator.moved(base: base, dNormX: dx, dNormY: dy)
                )
            }
            .onEnded { _ in commitGesture() }
    }

    // MARK: - Lifecycle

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
        dTop: Double = 0, dBottom: Double = 0
    ) {
        guard let base = coordinator.gestureBase else { return }
        coordinator.updateDraft(
            SubtitleRegionGestureCoordinator.resized(
                base: base, dLeft: dLeft, dRight: dRight, dTop: dTop, dBottom: dBottom
            )
        )
    }

    private func commitGesture() {
        let committed = coordinator.endGesture()
        vm.commitSubtitleRegion(committed)
#if DEBUG
        print("[ROI] commit #\(vm.subtitleRegionCommitCount) region=\(committed)")
#endif
    }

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
