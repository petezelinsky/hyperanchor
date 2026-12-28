import SwiftUI
import UIKit

// iPhone: the goals and their Roadmap are two pages side by side. Both names stand on top; a finger drawn sideways turns from one page to
// the other, a tap on a name does the same. As the Roadmap comes, its road is laid from today up to the goals, and as it goes it is taken
// up again; of the two names one grows as the other gets smaller.

/// How far the goals have turned to their Roadmap, 0 to 1: under a finger, or on its way by itself. It has an object of its own: with every
/// frame only the two pages' places, the names and the road are drawn anew, never what is on the pages.
@MainActor
@Observable
final class GoalsTurn {
    var at = 0.0
    /// How much of the road is laid: under the finger as much as the page has come; let go, it goes on to the goals a little after that.
    var road = 0.0
    /// How far down the goals are scrolled, for the row on top as they come back.
    @ObservationIgnored var down: CGFloat = 0
}

struct GoalsPager: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(GoalsTurn.self) private var turn
    @Environment(\.pageTabsRoom) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 402
    /// The Roadmap is there too, out of sight: from a moment after the goals have come, so that it is ready for the first turn.
    @State private var both = false
    /// Where the finger took hold.
    @State private var from: Double?

    var body: some View {
        let road = router.tab == .roadmap
        ZStack {
            GoalsScreen(user: user)
                .modifier(GoalsDown(turn: turn))
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: room) }
                .fadesIntoPageTabs()
                // (They go on under the pages' row, and a message stands over it.)
                .preference(key: ToastInsetKey.self, value: road ? nil : room)
                .modifier(PageBeside(place: 0, width: width))
                .allowsHitTesting(!road)
                .accessibilityHidden(road)
            if both || road {
                RoadmapScreen(user: user)
                    .environment(\.goalsTurn, turn)
                    .transformPreference(ToastInsetKey.self) { if !road { $0 = nil } }
                    .modifier(PageBeside(place: 1, width: width))
                    .allowsHitTesting(road)
                    .accessibilityHidden(!road)
            }
        }
        // (Each has its own ground at its foot.)
        .pageGround(nil)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { SidePan(takes: takes, atEdge: !onRoute, moved: moved, ended: ended) }
        .onAppear { (turn.at, turn.road) = road ? (1, 1) : (0, 0) }
        .onChange(of: road) { _, road in settle(road ? 1 : 0) }
        .task(id: goals.goals.isEmpty) {
            guard !goals.goals.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { both = true }
        }
    }

    // MARK: Turning

    /// Whether a finger drawn sideways here is the pages'. (On a goal's route too, where they stay: else what the finger set off from would
    /// take it for a tap.)
    private var takes: Bool {
        guard router.moment == nil, router.askAI == nil, goals.ready, !goals.goals.isEmpty else { return false }
        return !router.covered || onRoute
    }
    private var onRoute: Bool { router.roadmapRoute != nil && !router.goalOpen && !router.focus && !router.showSpeak }

    private func moved(_ by: CGFloat) {
        guard !onRoute else { return }
        both = true
        let start = from ?? turn.at
        from = start
        let to = start - by / max(1, width)
        // (Past its own edge it gives way only a little.)
        turn.at = to < 0 ? to * 0.16 : to > 1 ? 1 + (to - 1) * 0.16 : to
        turn.road = min(1, max(0, to))
    }

    private func ended(_ speed: CGFloat) {
        guard from != nil else { return }
        from = nil
        // Where it would come to rest: a flick is enough, and so is half the way.
        let goes = turn.at - speed / max(1, width) * 0.22 > 0.5, to: Router.Tab = goes ? .roadmap : .goals
        let way = (goes ? 1 : 0) - turn.at, pace = abs(way) > 0.01 ? min(12, max(0, -speed / max(1, width) / way)) : 0
        if router.tab == to {
            settle(goes ? 1 : 0, pace: pace)
        } else {
            Haptics.select()
            settle(goes ? 1 : 0, pace: pace)
            router.places.back(to: .goals)
            router.tab = to
        }
    }

    private func settle(_ to: Double, pace: Double = 0) {
        guard turn.at != to || turn.road != to else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .interpolatingSpring(duration: 0.36, bounce: 0, initialVelocity: pace)) { turn.at = to }
        withAnimation(reduceMotion ? nil : to > 0 ? .timingCurve(0.36, 0.14, 0.24, 1, duration: 0.74) : .easeOut(duration: 0.3)) { turn.road = to }
    }
}

extension EnvironmentValues {
    /// The turning from the goals to the page this is (nil: the page stands by itself).
    @Entry var goalsTurn: GoalsTurn?
}

/// Tells how much of the road is laid, frame by frame, also while that is on its way by itself.
struct RoadLaid: ViewModifier, Animatable {
    nonisolated var share: Double
    let lay: (Double) -> Void

    init(share: Double, lay: @escaping (Double) -> Void) { (self.share, self.lay) = (share, lay) }

    nonisolated var animatableData: Double { get { share } set { share = newValue } }

    func body(content: Content) -> some View { content.onChange(of: share, initial: true) { _, now in lay(now) } }
}

/// A page's place: in sight, or a window's width aside. (With Reduce Motion nothing travels, one fades into the other.)
private struct PageBeside: ViewModifier {
    let place: Double
    let width: CGFloat
    @Environment(GoalsTurn.self) private var turn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(x: reduceMotion ? 0 : (place - turn.at) * width)
            .opacity(reduceMotion ? 1 - min(1, abs(place - turn.at)) : 1)
    }
}

/// Remembers how far down the goals are (iOS 18 and later, as the row on top does).
private struct GoalsDown: ViewModifier {
    let turn: GoalsTurn

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat?.self) { g in
                g.contentSize.width > g.containerSize.width + 1 ? nil : g.contentOffset.y + g.contentInsets.top
            } action: { _, y in if let y { turn.down = y } }
        } else {
            content
        }
    }
}

// MARK: - The names

/// "Goals  Roadmap": the page on screen as large and black as any page's name, the other one small and gray beside it. On the way between
/// them the one grows as the other gets smaller, with the finger.
struct GoalsNames: View {
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(GoalsTurn.self) private var turn

    var body: some View {
        // (With no goal yet there is no road to one.)
        Names(at: turn.at, both: router.tab == .roadmap || (goals.ready && !goals.goals.isEmpty), on: router.tab) { tab in
            guard router.tab != tab else { return }
            Haptics.select()
            router.places.back(to: .goals)
            router.tab = tab
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private struct Names: View, Animatable {
        nonisolated var at: Double
        let both: Bool
        let on: Router.Tab
        let pick: (Router.Tab) -> Void

        init(at: Double, both: Bool, on: Router.Tab, pick: @escaping (Router.Tab) -> Void) { (self.at, self.both, self.on, self.pick) = (at, both, on, pick) }

        nonisolated var animatableData: Double { get { at } set { at = newValue } }

        var body: some View {
            let k = min(1, max(0, at))
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                name(.goals, 1 - k)
                if both { name(.roadmap, k).transition(.opacity) }
            }
        }

        /// `is`: how much this is the page on screen.
        private func name(_ tab: Router.Tab, _ is: Double) -> some View {
            let size = 17 + 7 * `is`
            return Button { pick(tab) } label: {
                Text(tab.label)
                    .font(.system(size: size, weight: .semibold))
                    .tracking(-0.5 * (size - 12) / 12)
                    .lineLimit(1)
                    .foregroundStyle(.ink.opacity(0.42 + 0.58 * `is`))
                    .padding(.trailing, 14)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on == tab ? [.isHeader, .isSelected] : .isHeader)
            .accessibilityIdentifier(on == tab ? "page.name" : "goals.\(tab.rawValue)")
        }
    }
}

// MARK: - The finger

/// A finger drawn sideways over the page, by a recognizer of UIKit's on the window: it sets off only sideways, on the page itself and not
/// on what is over it, and leaves a row alone that can still go that way itself (the goals' cards).
private struct SidePan: UIViewRepresentable {
    let takes: Bool
    /// Also from the screen's left edge (on a route a finger from there goes back to the whole road).
    let atEdge: Bool
    let moved: (CGFloat) -> Void
    /// How fast it was going.
    let ended: (CGFloat) -> Void

    func makeUIView(context: Context) -> Pad { Pad() }

    func updateUIView(_ pad: Pad, context: Context) { (pad.takes, pad.atEdge, pad.moved, pad.ended) = (takes, atEdge, moved, ended) }

    final class Pad: UIView, UIGestureRecognizerDelegate {
        var takes = false, atEdge = true
        var moved: (CGFloat) -> Void = { _ in }
        var ended: (CGFloat) -> Void = { _ in }

        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            return pan
        }()

        override func willMove(toWindow new: UIWindow?) {
            super.willMove(toWindow: new)
            window?.removeGestureRecognizer(pan)
            new?.addGestureRecognizer(pan)
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed: moved(pan.translation(in: self).x)
            case .ended: ended(pan.velocity(in: self).x)
            case .cancelled, .failed: ended(0)
            default: break
            }
        }

        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard gesture === pan, let window else { return super.gestureRecognizerShouldBegin(gesture) }
            let speed = pan.velocity(in: self), at = pan.location(in: self)
            guard takes, abs(speed.x) > abs(speed.y) * 1.2, bounds.contains(at), atEdge || at.x > 40 else { return false }
            let way = speed.x < 0 ? 1 : -1
            // (A sheet stands beside the page in the window, not in it.)
            var page: UIView = self
            while let over = page.superview, over !== window { page = over }
            var view = window.hitTest(pan.location(in: window), with: nil)
            guard view?.isDescendant(of: page) == true else { return false }
            while let one = view {
                if let row = one as? UIScrollView, row.isScrollEnabled, row.contentSize.width > row.bounds.width + 1 {
                    let inset = row.adjustedContentInset, x = row.contentOffset.x
                    let least = -inset.left, most = max(least, row.contentSize.width + inset.right - row.bounds.width)
                    if way > 0 ? x < most - 1 : x > least + 1 { return false }
                }
                view = one.superview
            }
            return true
        }

        /// (What a finger has pressed on its way lets go of it: its touches end with the turn.)
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other.view is UIScrollView)
        }

        /// The page's own scrolling waits to hear whose the finger is (at once, when it goes up or down).
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
