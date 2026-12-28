import SwiftUI

/// Touch and the iPad's pointer over a chart (Analytics, Usage) or along a line (a goal's deadline), with UIKit's own
/// recognizers, so a quick swipe still scrolls the page: a tap; touch and hold, then slide; the pointer over it; and a touch
/// that begins anywhere else in the window.
struct PointerPad: UIViewRepresentable {
    enum Event {
        /// `hold`: where the finger is, each time it moves; `lift`: it has let go.
        /// `down`: it has just touched; `up`: it isn't there any more, whatever came of it.
        case down(CGPoint), up, tap(CGPoint), hold(CGPoint), lift, hover(CGPoint), leave, away(CGPoint)
    }

    /// A finger sliding sideways points at once, without the wait of a hold, as charts on iOS do. Only sideways: up and
    /// down, the page scrolls.
    var scrubs = false
    /// A finger resting there points, too. Not where that would change something before a scroll (a goal's deadline).
    var holds = true
    let handle: (Event) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    func makeUIView(context: Context) -> Pad {
        let pad = Pad()
        let coordinator = context.coordinator
        pad.accessibilityElementsHidden = true
        pad.addGestureRecognizer(UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:))))
        if holds {
            let hold = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.held(_:)))
            hold.minimumPressDuration = 0.2
            pad.addGestureRecognizer(hold)
        }
        if scrubs {
            let slide = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.held(_:)))
            slide.maximumNumberOfTouches = 1
            slide.delegate = coordinator
            pad.addGestureRecognizer(slide)
        }
        pad.addGestureRecognizer(UIHoverGestureRecognizer(target: coordinator, action: #selector(Coordinator.hovered(_:))))
        pad.away = { [weak coordinator] in coordinator?.handle(.away($0)) }
        // (By a gesture of its own: the pad itself would hear of a touch only once the page knows that it doesn't scroll.)
        let touch = Touches()
        touch.cancelsTouchesInView = false
        touch.delaysTouchesEnded = false
        touch.delegate = pad
        touch.told = { [weak coordinator] in coordinator?.handle($0.map { .down($0) } ?? .up) }
        pad.addGestureRecognizer(touch)
        return pad
    }

    func updateUIView(_ pad: Pad, context: Context) { context.coordinator.handle = handle }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handle: (Event) -> Void

        init(handle: @escaping (Event) -> Void) { self.handle = handle }

        @objc func tapped(_ tap: UITapGestureRecognizer) { handle(.tap(tap.location(in: tap.view))) }

        /// A hold, or a slide: both point at what is under the finger, and follow it.
        @objc func held(_ finger: UIGestureRecognizer) {
            switch finger.state {
            case .began, .changed: handle(.hold(finger.location(in: finger.view)))
            case .ended, .cancelled, .failed: handle(.lift)
            default: break
            }
        }

        @objc func hovered(_ hover: UIHoverGestureRecognizer) {
            handle(hover.state == .began || hover.state == .changed ? .hover(hover.location(in: hover.view)) : .leave)
        }

        /// The slide is the pad's only when it sets off sideways…
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let slide = gesture as? UIPanGestureRecognizer else { return true }
            let speed = slide.velocity(in: slide.view)
            return abs(speed.x) > abs(speed.y)
        }

        /// …and the page's own scrolling waits to hear whose it is (at once, when it isn't the pad's).
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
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

    /// Says where a finger has come down, at once, and (nil) that it isn't there any more: it lifted, or its touch turned out to be a tap,
    /// a slide or the page's scrolling. It recognizes nothing itself.
    private final class Touches: UIGestureRecognizer {
        var told: ((CGPoint?) -> Void)?
        private var down = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard !down, let touch = touches.first else { return }
            down = true
            told?(touch.location(in: view))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }

        override func reset() {
            super.reset()
            guard down else { return }
            down = false
            told?(nil)
        }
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
