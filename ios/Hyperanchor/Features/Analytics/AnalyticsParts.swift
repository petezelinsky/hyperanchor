import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// What the cards of Analytics share: the width they fold by, the card, the glyphs, the native way of pointing at a bar,
// a column or a star (and how what is pointed at stands out), the soft band of light over what is still on its way, and
// the column that fits one screen.

// MARK: - The width the page folds by

extension EnvironmentValues {
    /// The width of Analytics' work area. Its blocks fold by it, as the web's fold by their container (`.an`): not by
    /// the device, so an iPad's narrow window or a shown sidebar fold the page the same way.
    @Entry var analyticsWidth: CGFloat = 1024
}

/// The work area's widths at which the blocks fold (analytics.css's container queries): at each, and under it.
enum Fold {
    /// A little less air in the block of numbers and the cards.
    static let snug: CGFloat = 940
    /// The four numbers closer together.
    static let close: CGFloat = 820
    /// Effort and Rhythm one under the other.
    static let lower: CGFloat = 720
    /// The four numbers under the result.
    static let head: CGFloat = 700
    /// A phone's measures: two numbers to a row, the chart's short labels.
    static let phone: CGFloat = 600
    /// The summary's buttons under its words; the band behind a bar fills its lane.
    static let slim: CGFloat = 480
}

/// Says the size of the window a view is in, and again when it changes (the iPad turned, a window resized): what the
/// web's `@media (min-width: 1024px) and (min-height: 700px)` reads.
struct WindowSizeReader: UIViewRepresentable {
    let changed: (CGSize) -> Void

    func makeUIView(context: Context) -> Probe { Probe(changed: changed) }

    func updateUIView(_ view: Probe, context: Context) {
        view.changed = changed
    }

    final class Probe: UIView {
        var changed: (CGSize) -> Void
        private var last: CGSize = .zero

        init(changed: @escaping (CGSize) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        private func report() {
            guard let size = window?.bounds.size, size != last else { return }
            last = size
            // Not in the middle of SwiftUI's own update.
            Task { @MainActor [changed] in changed(size) }
        }
    }
}

// MARK: - The card

extension View {
    /// A card of the page: white (dark: the page's own black) with a hairline edge, 18-point corners.
    func analyticsCard() -> some View {
        background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.line, lineWidth: 1))
    }

    /// A card's title ("Done per day", "Effort", "Rhythm").
    func analyticsTitle() -> some View {
        type(Tokens.Typography.callout, weight: .semibold)
            .foregroundStyle(.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Glyphs

/// The comparison's arrow (12-unit drawing): up; turned over, down.
struct TrendArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 12
        let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(6, 10))
        path.addLine(to: p(6, 2))
        path.move(to: p(2.5, 5.5))
        path.addLine(to: p(6, 2))
        path.addLine(to: p(9.5, 5.5))
        return path
    }
}

// MARK: - Pointing

/// What is pointed at on a chart, the same on every card: it keeps its full strength while the rest fades back, and
/// what it held is said in the card's own heading, where the title or the line under it stands. Nothing floats over
/// the chart, and nothing is covered by the finger.
enum Pointed {
    /// How much of the rest stays while one bar or column is pointed at.
    static let rest: Double = 0.3
    /// The rest fading back, and coming forward again.
    static let fade: Animation = .easeOut(duration: 0.14)
    /// The heading giving its place to what is pointed at, and taking it back.
    static let swap: Animation = .easeOut(duration: 0.12)
}

/// Touch and the iPad's pointer over a chart, the native way (UIKit's own recognizers, so a quick swipe still scrolls
/// the page): a tap points at what's under the finger, touch and hold then slide moves along (the page holds still
/// meanwhile), the pointer points at whatever it's over; a touch anywhere else in the window — a tap, the start of a
/// scroll, a hold on another chart — puts it away (`away`, which says where in the window it was), as the web's
/// `pointerdown` on the page does.
///
/// `scrubs` (a chart of bars): a finger sliding sideways along the pad points at once, without the wait of a hold, as
/// charts on iOS do. Only sideways, so the page under it still scrolls; the place takes the swipe to the right from
/// the side panel (`drawerSwipeYields()` on the pad).
struct PointerPad: UIViewRepresentable {
    enum Event: Equatable {
        case tap(CGPoint)
        case hold(CGPoint)
        case move(CGPoint)
        case lift
        case hover(CGPoint)
        case leave
        /// A touch beginning somewhere else: where, in the window.
        case away(CGPoint)
    }

    var scrubs = false
    let handle: (Event) -> Void

    func makeUIView(context: Context) -> Pad {
        let view = Pad()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.2
        let hover = UIHoverGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hovered(_:)))
        for recognizer in [tap, hold, hover] { view.addGestureRecognizer(recognizer) }
        if scrubs {
            let slide = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held(_:)))
            slide.maximumNumberOfTouches = 1
            slide.delegate = context.coordinator
            view.addGestureRecognizer(slide)
        }
        view.away = { [weak coordinator = context.coordinator] point in coordinator?.handle(.away(point)) }
        return view
    }

    func updateUIView(_ view: Pad, context: Context) {
        context.coordinator.handle = handle
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    /// The pad, which also hears every touch in its window begin (without taking it from anything) to tell one outside
    /// it.
    final class Pad: UIView, UIGestureRecognizerDelegate {
        var away: ((CGPoint) -> Void)?
        private lazy var elsewhere: TouchDown = {
            let r = TouchDown()
            r.cancelsTouchesInView = false
            r.delaysTouchesEnded = false
            r.delegate = self
            r.began = { [weak self] touch in
                guard let self else { return }
                if !self.bounds.contains(touch.location(in: self)) { self.away?(touch.location(in: nil)) }
            }
            return r
        }()

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            window?.removeGestureRecognizer(elsewhere)
            newWindow?.addGestureRecognizer(elsewhere)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }

    /// Hears a touch begin and lets it go at once: it never recognizes, so it takes nothing from the views and gestures
    /// the touch is meant for.
    final class TouchDown: UIGestureRecognizer {
        var began: ((UITouch) -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            for touch in touches { began?(touch) }
            state = .failed
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handle: (Event) -> Void

        init(handle: @escaping (Event) -> Void) {
            self.handle = handle
        }

        @objc func tapped(_ r: UITapGestureRecognizer) {
            handle(.tap(r.location(in: r.view)))
        }

        /// A hold, or a slide along the bars: both point at what is under the finger and follow it.
        @objc func held(_ r: UIGestureRecognizer) {
            switch r.state {
            case .began: handle(.hold(r.location(in: r.view)))
            case .changed: handle(.move(r.location(in: r.view)))
            case .ended, .cancelled, .failed: handle(.lift)
            default: break
            }
        }

        /// The slide is ours only when it sets off sideways: up and down, the page scrolls.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let slide = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = slide.velocity(in: slide.view)
            return abs(speed.x) > abs(speed.y)
        }

        /// The page's own scrolling waits to hear whose the slide is (at once, when it isn't ours).
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }

        @objc func hovered(_ r: UIHoverGestureRecognizer) {
            switch r.state {
            case .began, .changed: handle(.hover(r.location(in: r.view)))
            default: handle(.leave)
            }
        }
    }
}

/// What a chart is pointing at, from the pad's events: `index(at:)` finds the item under a point (nil: none).
/// A tap picks an item; holding picks what's under the finger and follows it; the pointer picks what it's over and lets
/// go when it leaves; a touch elsewhere lets go. Tapping the picked item again lets go of it — or, where items open
/// (`activates`), opens it, as does a click with the pointer: `apply` then returns the item to open.
struct Pointing: Equatable {
    private(set) var picked: Int?
    private var hovering = false

    @discardableResult
    mutating func apply(_ event: PointerPad.Event, activates: Bool = false, index: (CGPoint) -> Int?) -> Int? {
        switch event {
        case .tap(let p):
            let i = index(p)
            // A click under the pointer: it opens what the pointer shows, or keeps showing it.
            if hovering { return activates ? i : nil }
            if let i, i == picked {
                if activates { return i }
                picked = nil
            } else {
                picked = i
            }
        case .hold(let p), .move(let p):
            if let i = index(p) { picked = i }
        case .lift:
            break
        case .hover(let p):
            hovering = true
            picked = index(p)
        case .leave:
            hovering = false
            picked = nil
        case .away:
            if !hovering { picked = nil }
        }
        return nil
    }

    mutating func clear() { picked = nil }
}

// MARK: - Still on its way

/// Where something is still on its way: its shape in a soft gray, with a band of light passing over it every 1.3
/// seconds (the web's `.skeleton`); `delay` staggers it against its neighbours. Still with Reduce Motion.
struct Skeleton: View {
    var radius: CGFloat = 99
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(.surface3)
            .overlay {
                if !reduceMotion {
                    TimelineView(.animation) { timeline in
                        GeometryReader { geo in
                            let w = geo.size.width
                            let t = ((timeline.date.timeIntervalSinceReferenceDate - delay) / 1.3).truncatingRemainder(dividingBy: 1)
                            let eased = t * t * (3 - 2 * t)
                            // `background-size: 220%`, from `background-position: 120%` to `-100%`.
                            LinearGradient(stops: [.init(color: .surface3, location: 0), .init(color: .line2, location: 0.45),
                                                   .init(color: .surface3, location: 0.9)], startPoint: .leading, endPoint: .trailing)
                                .frame(width: w * 2.2)
                                .offset(x: -1.44 * w + 2.64 * w * eased)
                        }
                    }
                    .clipShape(shape)
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - One screen

/// Marks the view of a `PageColumn` that takes the height the others leave (the chart).
struct FillsColumn: LayoutValueKey {
    static let defaultValue = false
}

/// The page's blocks one under the other. With a `height` (iPad), the column is that tall and the view marked
/// `FillsColumn` takes whatever height the others leave, down to its own least; when even that doesn't fit, the column
/// grows past it and the page scrolls. Without one (iPhone), every block is as tall as it needs.
struct PageColumn: Layout {
    var spacing: CGFloat
    var height: CGFloat?

    private func heights(_ width: CGFloat, _ subviews: Subviews) -> (fixed: [CGFloat?], least: CGFloat) {
        var least: CGFloat = 0
        let fixed = subviews.map { view -> CGFloat? in
            if height != nil && view[FillsColumn.self] {
                least = view.sizeThatFits(ProposedViewSize(width: width, height: 0)).height
                return nil
            }
            return view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return (fixed, least)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 920
        let (fixed, least) = heights(width, subviews)
        let stacked = fixed.reduce(0) { $0 + ($1 ?? least) } + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: width, height: max(stacked, height ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (fixed, least) = heights(bounds.width, subviews)
        let taken = fixed.reduce(0) { $0 + ($1 ?? 0) } + spacing * CGFloat(max(0, subviews.count - 1))
        let rest = max(least, bounds.height - taken)
        var y = bounds.minY
        for (view, h) in zip(subviews, fixed) {
            let height = h ?? rest
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
