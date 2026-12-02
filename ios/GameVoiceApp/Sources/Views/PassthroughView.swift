import SwiftUI
import UIKit

/// UIView that forwards hits only to interactive descendants.
/// A bare hosting-controller root (full-screen, no SwiftUI hit target) returns
/// `nil` so siblings underneath (Start / lens) stay tappable.
final class PassthroughHitUIView: UIView {
    /// The UIHostingController root view embedded as a subview, if any.
    weak var hostingRoot: UIView?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit !== self else {
            return nil
        }
        // Hosting roots claim their full bounds even when SwiftUI content does
        // not; treat "hosting root alone" as a miss so HUD underneath works.
        if let hostingRoot, hit === hostingRoot {
            return nil
        }
        return hit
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
        host.isUserInteractionEnabled = true
        let child = UIHostingController(rootView: content)
        child.view.backgroundColor = .clear
        child.view.isOpaque = false
        child.view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(child.view)
        host.hostingRoot = child.view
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
        uiView.hostingRoot = context.coordinator.hosting?.view
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var hosting: UIHostingController<Content>?
    }
}
