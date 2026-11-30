import SwiftUI
import GameVoiceCore

// MARK: - Draggable / resizable rectangle marking the subtitle OCR region.
// Coordinates are stored normalized [0,1] in AppSettings.subtitleRegion.

struct SubtitleRegionOverlay: View {
    @EnvironmentObject var vm: AppViewModel

    private var region: Binding<SubtitleRegion> {
        Binding(
            get: { vm.settings.subtitleRegion },
            set: { vm.settings.subtitleRegion = $0; vm.saveSettings() }
        )
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let rect = regionRect(in: size)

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

                // Selection rect
                Rectangle()
                    .stroke(Color.yellow, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)

                // Corner handles
                cornerHandles(rect: rect, size: size)

                // Label
                Text(String(localized: "Subtitle Region"))
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .padding(2)
                    .background(Color.black.opacity(0.5))
                    .position(x: rect.midX, y: rect.minY - 10)
            }
            .gesture(dragGesture(size: size))
        }
    }

    // MARK: - Corner handles (resize)

    private func cornerHandles(rect: CGRect, size: CGSize) -> some View {
        Group {
            handle(at: CGPoint(x: rect.minX, y: rect.minY)) { delta in
                adjustRegion(dLeft: delta.width, dTop: delta.height, in: size)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.minY)) { delta in
                adjustRegion(dRight: delta.width, dTop: delta.height, in: size)
            }
            handle(at: CGPoint(x: rect.minX, y: rect.maxY)) { delta in
                adjustRegion(dLeft: delta.width, dBottom: delta.height, in: size)
            }
            handle(at: CGPoint(x: rect.maxX, y: rect.maxY)) { delta in
                adjustRegion(dRight: delta.width, dBottom: delta.height, in: size)
            }
        }
    }

    private func handle(at position: CGPoint, onDrag: @escaping (CGSize) -> Void) -> some View {
        Circle()
            .fill(Color.yellow)
            .frame(width: 20, height: 20)
            .position(position)
            .gesture(
                DragGesture()
                    .onChanged { value in onDrag(value.translation) }
            )
    }

    // MARK: - Drag to move (stores baseline region at gesture start)

    @State private var dragBaseRegion: SubtitleRegion? = nil

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if dragBaseRegion == nil {
                    dragBaseRegion = vm.settings.subtitleRegion
                }
                guard let base = dragBaseRegion else { return }
                let dx = value.translation.width / size.width
                let dy = value.translation.height / size.height
                var r = base
                r.x = max(0, min(1 - base.width, base.x + dx))
                r.y = max(0, min(1 - base.height, base.y + dy))
                region.wrappedValue = r
            }
            .onEnded { _ in
                dragBaseRegion = nil
                vm.saveSettings()
            }
    }

    // MARK: - Helpers

    private func regionRect(in size: CGSize) -> CGRect {
        let r = vm.settings.subtitleRegion
        return CGRect(
            x: r.x * size.width,
            y: r.y * size.height,
            width: r.width * size.width,
            height: r.height * size.height
        )
    }

    private func adjustRegion(
        dLeft: CGFloat = 0, dRight: CGFloat = 0,
        dTop: CGFloat = 0, dBottom: CGFloat = 0,
        in size: CGSize
    ) {
        var r = vm.settings.subtitleRegion
        let minSize = 0.05
        if dLeft != 0 {
            let d = dLeft / size.width
            let newX = max(0, r.x + d)
            let newW = max(minSize, r.width - d)
            r.x = newX; r.width = newW
        }
        if dRight != 0 {
            let d = dRight / size.width
            r.width = max(minSize, min(1 - r.x, r.width + d))
        }
        if dTop != 0 {
            let d = dTop / size.height
            let newY = max(0, r.y + d)
            let newH = max(minSize, r.height - d)
            r.y = newY; r.height = newH
        }
        if dBottom != 0 {
            let d = dBottom / size.height
            r.height = max(minSize, min(1 - r.y, r.height + d))
        }
        region.wrappedValue = r
    }
}

#Preview {
    SubtitleRegionOverlay()
        .background(Color.gray)
        .environmentObject(AppViewModel())
}
