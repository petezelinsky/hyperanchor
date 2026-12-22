import SwiftUI

/// Touch and the iPad's pointer over a chart (Analytics, Usage), with UIKit's own recognizers, so a quick swipe still scrolls
/// the page: a tap; touch and hold, then slide; the pointer over it; and a touch that begins anywhere else in the window.
struct PointerPad: UIViewRepresentable {
    enum Event {
        case tap(CGPoint), hold(CGPoint), hover(CGPoint), leave, away(CGPoint)
    }

    let handle: (Event) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    func makeUIView(context: Context) -> Pad {
        let pad = Pad()
        let coordinator = context.coordinator
        pad.accessibilityElementsHidden = true
        pad.addGestureRecognizer(UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:))))
        let hold = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.2
        pad.addGestureRecognizer(hold)
        pad.addGestureRecognizer(UIHoverGestureRecognizer(target: coordinator, action: #selector(Coordinator.hovered(_:))))
        pad.away = { [weak coordinator] in coordinator?.handle(.away($0)) }
        return pad
    }

    func updateUIView(_ pad: Pad, context: Context) { context.coordinator.handle = handle }

    @MainActor
    final class Coordinator: NSObject {
        var handle: (Event) -> Void

        init(handle: @escaping (Event) -> Void) { self.handle = handle }

        @objc func tapped(_ tap: UITapGestureRecognizer) { handle(.tap(tap.location(in: tap.view))) }

        @objc func held(_ hold: UILongPressGestureRecognizer) {
            if hold.state == .began || hold.state == .changed { handle(.hold(hold.location(in: hold.view))) }
        }

        @objc func hovered(_ hover: UIHoverGestureRecognizer) {
            handle(hover.state == .began || hover.state == .changed ? .hover(hover.location(in: hover.view)) : .leave)
        }
    }

    final class Pad: UIView, UIGestureRecognizerDelegate {
        var away: ((CGPoint) -> Void)?
        private lazy var elsewhere: TouchDown = {
            let touch = TouchDown()
            touch.cancelsTouchesInView = false
            touch.delaysTouchesEnded = false
            touch.delegate = self
            touch.began = { [weak self] touch in
                guard let self else { return }
                let point = touch.location(in: self)
                if !bounds.contains(point) { away?(point) }
            }
            return touch
        }()

        override func willMove(toWindow new: UIWindow?) {
            super.willMove(toWindow: new)
            window?.removeGestureRecognizer(elsewhere)
            new?.addGestureRecognizer(elsewhere)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    /// Hears a touch begin and lets it go at once: it never recognizes, so it takes nothing from the views and gestures the
    /// touch is meant for.
    private final class TouchDown: UIGestureRecognizer {
        var began: ((UITouch) -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            for touch in touches { began?(touch) }
            state = .failed
        }
    }
}
