import SwiftUI
import GameVoiceCore

// MARK: - Draggable / resizable rectangle marking the subtitle OCR region.
// Drawing uses local draft state during the gesture. The shared model /
// UserDefaults / OCR settings are updated once on gesture end.
//
// Hit-testing: full-bleed Color.clear with contentShape limited to the
// ROI + handle slop. Empty space passes through to the HUD. No UIKit
// passthrough host — those hosting views claimed the whole screen.

struct SubtitleRegionOverlay: View {
    @EnvironmentObject var vm: AppViewModel

    @State private var coordinator = SubtitleRegionGestureCoordinator()
    @State private var didSeed = false
    @State private var activeHandle: ROIHandle = .none

    private static let handleHit: CGFloat = 44
    private static let handleVisual: CGFloat = 18
    private static let edgeThickness: CGFloat = 44

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let region = coordinator.display
            let rect = Self.pixelRect(region, in: size)
            let hitRect = rect.insetBy(dx: -Self.handleHit / 2, dy: -Self.handleHit / 2)

            ZStack {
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

                ForEach(ROIHandle.corners, id: \.self) { corner in
                    Circle()
                        .fill(Color.yellow)
                        .frame(width: Self.handleVisual, height: Self.handleVisual)
                        .position(corner.anchor(in: rect))
                        .allowsHitTesting(false)
                }

                // Full-size clear view; contentShape confines hits to ROI+handles.
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Path(hitRect))
                    .gesture(unifiedDrag(rect: rect, size: size))
                    .accessibilityHidden(true)

                // A11y probe sized to the ROI (not full-bleed) so XCUITest can
                // read frame + value and drag via element coordinates.
                Color.white.opacity(0.001)
                    .frame(width: max(1, rect.width), height: max(1, rect.height))
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("roi-hit-target")
                    .accessibilityValue(
                        "\(Self.regionAccessibilityValue(region))#\(vm.subtitleRegionCommitCount)"
                    )
                    .accessibilityLabel("Subtitle Region")
                    .accessibilityAddTraits(.allowsDirectInteraction)

                // Marker only — keep it OFF the ZStack/wrapper so roi-hit-target
                // stays queryable. ScreenshotCaptureTests looks for this id.
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityIdentifier("subtitle-region-overlay")
                    .accessibilityLabel("Subtitle Region Overlay")
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .contain)
            .onAppear { seedIfNeeded() }
            .onChange(of: vm.settings.subtitleRegion) { _, newValue in
                guard !coordinator.isGestureActive else { return }
                coordinator = SubtitleRegionGestureCoordinator(committed: newValue)
            }
        }
    }

    // MARK: - Unified drag

    private func unifiedDrag(rect: CGRect, size: CGSize) -> some Gesture {
        // Locations are in GeometryReader / full-bleed Color.clear space.
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !coordinator.isGestureActive {
                    activeHandle = Self.hitTest(point: value.startLocation, rect: rect)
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

    static func regionAccessibilityValue(_ r: SubtitleRegion) -> String {
        String(
            format: "%.3f,%.3f,%.3f,%.3f",
            r.x, r.y, r.width, r.height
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
