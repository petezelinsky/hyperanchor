import SwiftUI
import UIKit

// iPhone: the side panel. The round glass menu at the top left opens it, and so does a swipe to the right started
// anywhere on the page (except on a task, whose own swipe marks it done, and on something that scrolls sideways and
// can still go back) or in from the screen's left edge, which always opens it. The page moves aside with soft corners
// and the panel takes most of the screen. Everything there is to switch to lives in it: the pages, and at its foot
// today's tokens and the account, which opens Settings.

/// The burger: two lines, the lower one shorter. Drawn with the icons' line, rounded ends.
struct MenuGlyph: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 1, y: 3))
            path.addLine(to: CGPoint(x: size.width - 1, y: 3))
            path.move(to: CGPoint(x: 1, y: size.height - 3))
            path.addLine(to: CGPoint(x: size.width * 0.62, y: size.height - 3))
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
        }
        .frame(width: 20, height: 14)
        .accessibilityHidden(true)
    }
}

/// Opens the side panel (iPhone, top left): a round glass button.
struct MenuButton: View {
    @Environment(Router.self) private var router

    var body: some View {
        GlassIconButton(label: "Menu") {
            router.openDrawer()
        } glyph: {
            MenuGlyph()
        }
        .accessibilityHint("Pages and settings")
        .accessibilityShowsLargeContentViewer { Label("Menu", systemImage: "line.3.horizontal") }
        .accessibilityIdentifier("menu")
    }
}

/// The side panel beside the page: it comes in from the left as the page moves aside (MainView moves the page by
/// `pageOffset`), follows the finger when dragged, and goes with a tap on the page, a drag to the left, or once
/// something in it is chosen. Reduce Motion: it fades.
struct DrawerLayer: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Most of the screen, leaving a strip of the page to tap back to.
    static func width(in total: CGFloat) -> CGFloat { min(400, (total * 0.86).rounded()) }

    var body: some View {
        GeometryReader { g in
            let width = Self.width(in: g.size.width)
            let shown = router.drawerShown
            ZStack(alignment: .leading) {
                // The page that moved aside: dimmed a little, a tap on it brings it back.
                Color.black
                    .opacity(Double(shown) * 0.12)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { router.closeDrawer() }
                    .allowsHitTesting(router.showDrawer)
                    .accessibilityElement()
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { router.closeDrawer() }
                    .accessibilityHidden(!router.showDrawer)
                PhoneDrawer(user: user)
                    .frame(width: width)
                    .offset(x: reduceMotion ? 0 : -(1 - shown) * width * 0.35)
                    .opacity(reduceMotion ? Double(shown) : Double(min(1, shown * 1.6)))
                    .allowsHitTesting(router.showDrawer)
                    // VoiceOver reads the panel first, then the way out of it.
                    .accessibilityElement(children: .contain)
                    .accessibilitySortPriority(1)
            }
            // To VoiceOver the open panel, with the way to close it, is all there is (the page waits behind it);
            // closed, it isn't there.
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(router.showDrawer ? .isModal : [])
            .accessibilityAction(.escape) { router.closeDrawer() }
            .accessibilityHidden(!router.showDrawer)
            .background {
                PanelDrags(open: router.showDrawer, free: !router.covered, width: width) { shown in
                    router.drawerDrag = shown
                } settled: { open in
                    settle(open: open)
                }
            }
            .animation(router.drawerDrag == nil ? Motion.choose(Self.spring, reduceMotion: reduceMotion) : nil, value: router.showDrawer)
        }
        .ignoresSafeArea(.keyboard)
    }

    static let spring = Animation.spring(duration: 0.38, bounce: 0.08)

    private func settle(open: Bool) {
        withAnimation(Motion.choose(.spring(duration: 0.32, bounce: 0.06), reduceMotion: reduceMotion)) {
            router.drawerDrag = nil
            if open { router.openDrawer() } else { router.closeDrawer() }
        }
    }
}

extension View {
    /// iPhone: the page moves aside while the side panel is out, with the screen's soft corners and a shadow onto the
    /// panel (it only fades with Reduce Motion).
    func movesAsideForDrawer(enabled: Bool) -> some View {
        modifier(MovesAside(enabled: enabled))
    }
}

private struct MovesAside: ViewModifier {
    let enabled: Bool
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var total: CGFloat = 400

    func body(content: Content) -> some View {
        let shown = enabled && !reduceMotion ? router.drawerShown : 0
        let shape = RoundedRectangle(cornerRadius: 44 * min(1, shown * 3), style: .continuous)
        content
            .mask { shape.ignoresSafeArea() }
            .background {
                shape
                    .fill(Color.surface)
                    .shadow(color: .black.opacity(shown > 0 ? (scheme == .dark ? 0.6 : 0.16) : 0), radius: 30, x: -4)
                    .ignoresSafeArea()
            }
            .offset(x: shown * DrawerLayer.width(in: total))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { total = $0 }
    }
}

/// What the side panel holds: the name; the pages, the one on screen raised (Agent, where the server offers the AI, with
/// its mark); and at the foot Usage with what's left of today's AI tokens (where the server offers the
/// AI) and who is signed in — a tap there opens Settings.
struct PhoneDrawer: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let offer = AIOffer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark(size: 22)
                .padding(.horizontal, 26)
                .frame(height: 60)

            // The pages scroll only where they don't fit (a small phone at the largest text sizes).
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Router.Page.shown) { page in
                        DrawerRow(title: page.label, current: router.page == page, agent: page == .agent) {
                            router.closeDrawer()
                            router.go(to: page, today: clock.today)
                        } icon: {
                            PageGlyph(page: page, size: 22)
                        }
                        .accessibilityIdentifier("page.\(page.rawValue)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)

            if offer.voice != false {
                UsageRow(usage: offer.usage, height: 48, font: Tokens.Typography.callout) {
                    router.closeDrawer()
                    router.showUsage = true
                }
                .padding(.horizontal, 12)
            }
            Rectangle().fill(.line).frame(height: 1)
                .padding(.horizontal, 22)
                .padding(.top, 6)
            account
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 8)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            // The sidebar's gray from edge to edge; the page beside it casts its own soft shadow.
            Color.canvas.ignoresSafeArea()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .task(id: router.showDrawer) {
            if router.showDrawer { await offer.refresh(model.session.backend) }
        }
    }

    /// Who is signed in, as a plain circle with a photo or initials beside the name: it opens Settings.
    private var account: some View {
        Button {
            router.closeDrawer()
            router.openSettings()
        } label: {
            HStack(spacing: 12) {
                Avatar(user: user, size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text(user.name)
                        .font(.token(Tokens.Typography.headline, weight: .semibold))
                        .foregroundStyle(.ink)
                    Text(user.email)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: Icon.settings)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.ink2)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: 18, pressed: .line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(user.name), \(user.email)")
        .accessibilityHint("Opens Settings")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("menu.settings")
    }
}

/// A line of the side panel, sized for a thumb: its sign and name, raised when it's the page on screen (the Agent's with
/// its mark at the end).
private struct DrawerRow<Icon: View>: View {
    let title: String
    var current = false
    /// The Agent's row: its mark at the end.
    var agent = false
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                icon()
                    .foregroundStyle(current ? .ink : .ink2)
                    .frame(width: 26)
                Text(title)
                    .font(.token(Tokens.Typography.headline, weight: current ? .semibold : .medium))
                    .foregroundStyle(.ink)
                Spacer(minLength: 4)
                if agent { AgentNavBadge() }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 54)
            .background {
                if current {
                    Capsule()
                        .fill(.surface)
                        .elevation(Tokens.Shadow.lift, cornerRadius: 27)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: 27, pressed: .line))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

extension Router {
    /// Something is open over the page (a sheet, Focus, Speak): the side panel stays out of the way.
    var covered: Bool { showSettings || showUsage || showDayPicker || showSpeak || showAccount || showAgentSettings || focus }

    func openDrawer() {
        // The keyboard steps aside for the panel.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        showDrawer = true
    }

    func closeDrawer() {
        showDrawer = false
    }

    /// How far out the side panel is, 0…1: where the finger has it, else where it rests.
    var drawerShown: CGFloat { drawerDrag ?? (showDrawer ? 1 : 0) }
}

// MARK: - The drags that open and close it

/// The panel's two drags, as the system recognizes them on the window: a swipe to the right while the panel is in, and
/// a drag to the left while it is out. Both are the system's own, not SwiftUI gestures, for the sake of the rows: a
/// finger that starts on one of them and moves along it never leaves the row, so the row would take the drag for a tap
/// — a recognizer on the window takes the touch away from the row as it begins.
///
/// The swipe that opens it starts anywhere, as long as it sets off to the right more than up or down — but a task's
/// row keeps its own swipe (it marks the task done), something that scrolls sideways keeps the swipe while it can
/// still go back, and so does a place that swipes between months (`drawerSwipeYields()`). From the screen's left edge
/// it always opens the panel. `moved`: how far out the panel is, 0…1; `settled`: let go, and whether it comes to rest
/// out.
private struct PanelDrags: UIViewRepresentable {
    let open: Bool
    /// Nothing is open over the page (a sheet, Focus, Speak).
    let free: Bool
    let width: CGFloat
    let moved: (CGFloat) -> Void
    let settled: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        context.coordinator.open = open
        context.coordinator.free = free
        context.coordinator.width = width
        context.coordinator.moved = moved
        context.coordinator.settled = settled
    }

    static func dismantleUIView(_ view: Anchor, coordinator: Coordinator) {
        coordinator.detach()
    }

    /// Sits in the page; once it's in a window, the recognizers go on that window, where every touch passes.
    final class Anchor: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { coordinator?.attach(to: window) } else { coordinator?.detach() }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var open = false
        var free = true
        var width: CGFloat = 320
        var moved: (CGFloat) -> Void = { _ in }
        var settled: (Bool) -> Void = { _ in }
        private var opening: UIPanGestureRecognizer?
        private var closing: UIPanGestureRecognizer?

        /// From this close to the screen's left edge, the swipe always opens the panel.
        private static let edge: CGFloat = 24

        func attach(to window: UIWindow) {
            guard opening?.view !== window else { return }
            detach()
            for _ in 0..<2 {
                let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
                pan.maximumNumberOfTouches = 1
                pan.delegate = self
                window.addGestureRecognizer(pan)
                if opening == nil { opening = pan } else { closing = pan }
            }
        }

        func detach() {
            for recognizer in [opening, closing] as [UIGestureRecognizer?] {
                if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            }
            opening = nil
            closing = nil
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view, width > 0 else { return }
            // Out all the way when the drag that closes it starts; in when the swipe that opens it does.
            let from: CGFloat = pan === closing ? 1 : 0
            let x = pan.translation(in: view).x
            let shown = max(0, min(1, from + x / width))
            switch pan.state {
            case .began, .changed:
                moved(shown)
            case .ended:
                // Where it would come to rest, let go at this speed: past two fifths of the way, it goes on.
                let rest = from + (x + pan.velocity(in: view).x * 0.15) / width
                settled(pan === closing ? rest > 0.6 : rest > 0.4)
            case .cancelled, .failed:
                // Called off (a second finger, a call coming in): to whichever side it is nearer.
                settled(shown > 0.5)
            default:
                break
            }
        }

        /// Only on the page itself (not while a sheet, Focus or an alert is over it): the swipe to the right while the
        /// panel is in, the drag while it is out — each only when it sets off sideways, so lists still scroll.
        /// (Sideways to the right too while it is out: the panel has nowhere further to go, but a row is not tapped by
        /// a finger that slid along it.)
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let window = gestureRecognizer.view as? UIWindow, window.rootViewController?.presentedViewController == nil,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: window)
            if pan === opening {
                guard free, !open, speed.x > 0, speed.x > abs(speed.y) * 1.2 else { return false }
                let start = pan.location(in: window) - pan.translation(in: window)
                return start.x <= Self.edge || !yields(at: start, in: window)
            }
            return open && abs(speed.x) > abs(speed.y)
        }

        /// Whether what lies under the finger keeps a swipe to the right for itself: a task's row (a list's cell), a
        /// sideways scroll that can still go back, or a place marked with `drawerSwipeYields()`.
        private func yields(at point: CGPoint, in window: UIWindow) -> Bool {
            if DrawerSwipeZones.shared.contains(point) { return true }
            var view = window.hitTest(point, with: nil)
            while let v = view, v !== window {
                if v is UICollectionViewCell || v is UITableViewCell { return true }
                if let scroll = v as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1,
                   scroll.contentOffset.x > -scroll.adjustedContentInset.left + 1 {
                    return true
                }
                view = v.superview
            }
            return false
        }

        /// Other drags (scrolling, a row's swipe) wait until ours has let the touch go — at once, when it isn't ours.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer, other !== opening, other !== closing else { return false }
            return gestureRecognizer === opening ? free && !open : open
        }
    }
}

private func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }

/// Places on the page that swipe sideways themselves (Month's numbers, between months): a swipe to the right started
/// there doesn't open the side panel.
@MainActor
final class DrawerSwipeZones {
    static let shared = DrawerSwipeZones()
    private var frames: [UUID: CGRect] = [:]

    func set(_ id: UUID, _ frame: CGRect?) { frames[id] = frame }
    func contains(_ point: CGPoint) -> Bool { frames.values.contains { $0.contains(point) } }
}

extension View {
    /// This place swipes sideways itself: a swipe to the right started here doesn't open the side panel (iPhone).
    func drawerSwipeYields() -> some View {
        modifier(DrawerSwipeYields())
    }
}

private struct DrawerSwipeYields: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { DrawerSwipeZones.shared.set(id, $0) }
            .onDisappear { DrawerSwipeZones.shared.set(id, nil) }
    }
}
