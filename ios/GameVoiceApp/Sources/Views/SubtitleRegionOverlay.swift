import SwiftUI
import GameVoiceCore

// MARK: - Draggable / resizable rectangle marking the subtitle OCR region.
// Drawing uses local draft state during the gesture. The shared model /
// UserDefaults / OCR settings are updated once on gesture end.
//
// Hit-testing: one location-based drag on the ROI+handle rect only. Decorative
// layers use allowsHitTesting(false). ContentView keeps the HUD above this
// overlay (Spacer is non-interactive) so Start/lens stay tappable.

struct SubtitleRegionOverlay: View {
    @EnvironmentObject var vm: AppViewModel

    @State private var coordinator = SubtitleRegionGestureCoordinator()
    @State private var didSeed = false
    /// Which part of the ROI the active drag started on. Corners/edges win over move.
    @State private var activeHandle: ROIHandle = .none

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

                Text(L10n.t("Subtitle Region"))
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .padding(2)
                    .background(Color.black.opacity(0.5))
                    .position(x: rect.midX, y: max(8, rect.minY - 10))
                    .allowsHitTesting(false)

                // Visual-only corner knobs (hit testing is location-based on the unified gesture).
                ForEach(ROIHandle.corners, id: \.self) { corner in
                    Circle()
                        .fill(Color.yellow)
                        .frame(width: Self.handleVisual, height: Self.handleVisual)
                        .position(corner.anchor(in: rect))
                        .allowsHitTesting(false)
                }

                // Single interactive surface covering the ROI + handle hit slop.
                // One DragGesture avoids move-vs-resize competition; start location picks the handle.
                // Gesture coords are local to this view (origin = expanded frame top-left).
                Color.clear
                    .frame(
                        width: rect.width + Self.handleHit,
                        height: rect.height + Self.handleHit
                    )
                    .contentShape(Rectangle())
                    .position(x: rect.midX, y: rect.midY)
                    .gesture(unifiedDrag(rect: rect, size: size))
            }
            .onAppear { seedIfNeeded() }
            .onChange(of: vm.settings.subtitleRegion) { _, newValue in
                guard !coordinator.isGestureActive else { return }
                coordinator = SubtitleRegionGestureCoordinator(committed: newValue)
            }
        }
        // No full-rect contentShape on GeometryReader — only the ROI Color.clear
        // (with its own contentShape + gesture) is interactive. Empty space
        // passes through to the HUD above.
    }

    // MARK: - Unified drag (handles take priority via hit-test at gesture start)

    private func unifiedDrag(rect: CGRect, size: CGSize) -> some Gesture {
        // Interactive view is the ROI inset expanded by handleHit/2 on each side.
        // Local (0,0) ↔ parent (rect.minX - handleHit/2, rect.minY - handleHit/2).
        let originInParent = CGPoint(
            x: rect.minX - Self.handleHit / 2,
            y: rect.minY - Self.handleHit / 2
        )
        return DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !coordinator.isGestureActive {
                    let parentPoint = CGPoint(
                        x: value.startLocation.x + originInParent.x,
                        y: value.startLocation.y + originInParent.y
                    )
                    activeHandle = Self.hitTest(point: parentPoint, rect: rect)
                    guard activeHandle != .none else { return }
                    coordinator.beginGesture(from: coordinator.display)
                }
                guard let base = coordinator.gestureBase else { return }
                let dx = Double(value.translation.width / size.width)
                let dy = Double(value.translation.height / size.height)
                applyDrag(handle: activeHandle, base: base, dx: dx, dy: dy)
            }
            .onEnded { _ in
                if coordinator.isGestureActive {
                    commitGesture()
                }
                activeHandle = .none
            }
    }

    private func applyDrag(handle: ROIHandle, base: SubtitleRegion, dx: Double, dy: Double) {
        switch handle {
        case .none:
            break
        case .move:
            coordinator.updateDraft(
                SubtitleRegionGestureCoordinator.moved(base: base, dNormX: dx, dNormY: dy)
            )
        case .topLeft:
            resize(base: base, dLeft: dx, dTop: dy)
        case .topRight:
            resize(base: base, dRight: dx, dTop: dy)
        case .bottomLeft:
            resize(base: base, dLeft: dx, dBottom: dy)
        case .bottomRight:
            resize(base: base, dRight: dx, dBottom: dy)
        case .top:
            resize(base: base, dTop: dy)
        case .bottom:
            resize(base: base, dBottom: dy)
        case .left:
            resize(base: base, dLeft: dx)
        case .right:
            resize(base: base, dRight: dx)
        }
    }

    /// Corners first (≥44pt), then edges, then move — so resize always wins near handles.
    static func hitTest(point: CGPoint, rect: CGRect) -> ROIHandle {
        let hit = handleHit
        let corners: [(ROIHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
        ]
        for (handle, anchor) in corners {
            let zone = CGRect(
                x: anchor.x - hit / 2, y: anchor.y - hit / 2,
                width: hit, height: hit
            )
            if zone.contains(point) { return handle }
        }

        let edge = edgeThickness
        let inset = hit / 2
        let edges: [(ROIHandle, CGRect)] = [
            (.top, CGRect(x: rect.minX + inset, y: rect.minY - edge / 2,
                          width: max(0, rect.width - hit), height: edge)),
            (.bottom, CGRect(x: rect.minX + inset, y: rect.maxY - edge / 2,
                             width: max(0, rect.width - hit), height: edge)),
            (.left, CGRect(x: rect.minX - edge / 2, y: rect.minY + inset,
                           width: edge, height: max(0, rect.height - hit))),
            (.right, CGRect(x: rect.maxX - edge / 2, y: rect.minY + inset,
                            width: edge, height: max(0, rect.height - hit))),
        ]
        for (handle, zone) in edges where zone.contains(point) {
            return handle
        }

        // Interior (inset so corners stay exclusive to handles).
        let interior = rect.insetBy(dx: hit / 2, dy: hit / 2)
        if interior.contains(point) || rect.contains(point) {
            return .move
        }
        return .none
    }

    // MARK: - Lifecycle

    private func seedIfNeeded() {
        guard !didSeed else { return }
        coordinator = SubtitleRegionGestureCoordinator(committed: vm.settings.subtitleRegion)
        didSeed = true
    }

    private func resize(
        base: SubtitleRegion,
        dLeft: Double = 0, dRight: Double = 0,
        dTop: Double = 0, dBottom: Double = 0
    ) {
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

// MARK: - Handle hit targets

enum ROIHandle: Equatable, Hashable {
    case none, move
    case topLeft, topRight, bottomLeft, bottomRight
    case top, bottom, left, right

    static let corners: [ROIHandle] = [.topLeft, .topRight, .bottomLeft, .bottomRight]

    func anchor(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .move, .none: return CGPoint(x: rect.midX, y: rect.midY)
        }
    }
}

#Preview {
    SubtitleRegionOverlay()
        .background(Color.gray)
        .environmentObject(AppViewModel())
}
