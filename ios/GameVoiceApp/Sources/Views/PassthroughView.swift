import SwiftUI
import UIKit

/// UIView that ignores hits on itself so SwiftUI siblings underneath remain tappable,
/// while subviews (ROI handles / move area) still receive touches.
final class PassthroughHitUIView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

struct PassthroughContainer<Content: View>: UIViewRepresentable {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeUIView(context: Context) -> PassthroughHitUIView {
        let host = PassthroughHitUIView()
        host.backgroundColor = .clear
        let child = UIHostingController(rootView: content)
        child.view.backgroundColor = .clear
        child.view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            child.view.topAnchor.constraint(equalTo: host.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        context.coordinator.hosting = child
        return host
    }

    func updateUIView(_ uiView: PassthroughHitUIView, context: Context) {
        context.coordinator.hosting?.rootView = content
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var hosting: UIHostingController<Content>?
    }
}
