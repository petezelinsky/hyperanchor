import SwiftUI
import UIKit

// iPhone: the side panel. The round glass menu at the top left opens it, and so does a swipe to the right started
// anywhere on the page (except on a task, whose own swipe marks it done, and on something that scrolls sideways and
// can still go back) or in from the screen's left edge, which always opens it. The page moves aside with soft corners,
// dimmed and edged with a thin line, and the panel takes most of the screen. Everything there is to switch to lives in
// it: the pages, and at its foot the account's round glass button, which opens Settings.

/// The burger: two equal lines with round ends, in the bars' line (`Icon.barLine`). They stand 10 pixels either side of
/// the middle on a 3x screen, so each lies on whole pixels there.
struct MenuGlyph: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for dy in [-10.0 / 3, 10.0 / 3] {
                path.move(to: CGPoint(x: 1, y: size.height / 2 + dy))
                path.addLine(to: CGPoint(x: size.width - 1, y: size.height / 2 + dy))
            }
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: Icon.barLine, lineCap: .round))
        }
        .frame(width: 18, height: 10)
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
        .accessibilityShowsLargeContentViewer { Label("Menu", systemImage: "line.2.horizontal") }
        .accessibilityIdentifier("menu")
    }
}

/// The side panel, as in the Claude app: it lies under the page, and the page slides off it to the right — full height,
/// with the screen's round corners and a thin line for an edge, dimming as it goes (no shadow) — while the panel's rows
/// come in from a little to the left. It follows the finger when dragged (caught in the middle of a move too) and goes
/// with a tap on the page, a drag to the left, or once something in it is chosen. MainView puts it under the page and
/// moves the page (`movesAsideForDrawer`). Reduce Motion: the page stays and the panel fades in over it.
struct DrawerLayer: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Four fifths of the screen (400 points at most), leaving a strip of the page to tap back to.
    static func width(in total: CGFloat) -> CGFloat { min(400, (total * 0.8).rounded()) }

    /// Opening and closing, by a tap or let go by a finger: one spring without a bounce, as iOS moves its own sheets.
    static let spring = Animation.spring(duration: response, bounce: 0)
    private static let response = 0.38

    /// The same spring, going on at the speed the finger had: `speed` in ways a second (all the way across is 1), with
    /// `left` of the way still to go. Faster than the spring itself it would shoot past its end, so it is held under that.
    static func spring(speed: CGFloat, left: CGFloat) -> Animation {
        let most = 2 * Double.pi / response * 0.95
        let start = abs(left) > 0.001 ? min(max(Double(speed / left), 0), most) : 0
        return .interpolatingSpring(duration: response, bounce: 0, initialVelocity: start)
    }

    var body: some View {
        GeometryReader { g in
            let width = Self.width(in: g.size.width)
            let shown = router.drawerShown
            ZStack(alignment: .leading) {
                if reduceMotion {
                    // The page stays where it is: a shade over it, a tap on it closes the panel.
                    Color.scrim
                        .opacity(Double(shown))
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { router.closeDrawer() }
                        .allowsHitTesting(router.showDrawer)
                        .accessibilityHidden(true)
                } else {
                    Color.canvas.ignoresSafeArea()
                }
                PhoneDrawer(user: user)
                    .frame(width: width)
                    .background { if reduceMotion { Color.canvas.ignoresSafeArea() } }
                    .offset(x: reduceMotion ? 0 : -(1 - shown) * width * 0.22)
                    .opacity(reduceMotion ? Double(shown) : 1)
                    // VoiceOver reads the panel first, then the way out of it.
                    .accessibilityElement(children: .contain)
                    .accessibilitySortPriority(1)
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { router.closeDrawer() }
            }
            // No fading in or out of its own: under the page it is simply covered (with Reduce Motion the panel's own
            // opacity follows `shown` above). Everything here moves with `shown`, so it keeps step with the page.
            .allowsHitTesting(router.showDrawer)
            // To VoiceOver the open panel, with the way to close it, is all there is (the page waits beside it);
            // closed, it isn't there.
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(router.showDrawer ? .isModal : [])
            .accessibilityAction(.escape) { router.closeDrawer() }
            .accessibilityHidden(!router.showDrawer)
            .background {
                PanelDrags(open: router.showDrawer, free: !router.covered, width: width) {
                    router.drawerPlace
                } moved: { shown in
                    router.drawerDrag = shown
                } settled: { open, speed in
                    let left = (open ? 1 : 0) - router.drawerShown
                    withAnimation(Motion.choose(Self.spring(speed: speed, left: left), reduceMotion: reduceMotion)) {
                        router.drawerDrag = nil
                        router.showDrawer = open
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard)
    }
}

extension View {
    /// iPhone: the side panel, under the page (the page slides off it); with Reduce Motion over it.
    func sidePanel(user: AppUser, enabled: Bool) -> some View {
        modifier(SidePanelPlace(user: user, enabled: enabled))
    }

    /// iPhone: the page slides off the side panel while it is out, with the screen's round corners, dimming as it goes
    /// (it stays put with Reduce Motion).
    func movesAsideForDrawer(enabled: Bool) -> some View {
        modifier(MovesAside(enabled: enabled))
    }
}

private struct SidePanelPlace: ViewModifier {
    let user: AppUser
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background {
                if enabled && !reduceMotion { DrawerLayer(user: user) }
            }
            .overlay {
                if enabled && reduceMotion { DrawerLayer(user: user) }
            }
    }
}

private struct MovesAside: ViewModifier {
    let enabled: Bool
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var total: CGFloat = 400
    /// The page's corners: the screen's own (`screenCorner`).
    @State private var corner: CGFloat = 54

    func body(content: Content) -> some View {
        content
            .modifier(PageAside(shown: enabled && !reduceMotion ? router.drawerShown : 0, width: DrawerLayer.width(in: total),
                                corner: corner, dark: scheme == .dark, router: router))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { total = $0 }
            .onAppear { corner = Self.screenCorner() }
    }

    /// The screen's own corner radius: near enough on the iPhones with Face ID (they keep room at the bottom for the
    /// Home indicator); none on those with a Home button, whose screen is square (an iPhone SE). Read from the window,
    /// whose insets don't count the keyboard.
    private static func screenCorner() -> CGFloat {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return (window?.safeAreaInsets.bottom ?? 1) > 0 ? 54 : 0
    }
}

/// The page while it moves aside: its place, its corners, its dimming and its edge, all worked out from one number on
/// every frame (`shown`, 0 to 1), so they cannot come apart.
///
/// The page moves as one piece (`geometryGroup`). Without it every text, row and glass button in the page is given its
/// end place at once and each animates there by itself; whatever has an animation of its own, or none (the day's name in
/// the bar, a list's rows), leaves the others behind. Every layer is always there and only its values change, for the
/// same reason.
private struct PageAside: ViewModifier, Animatable {
    var shown: CGFloat
    /// How far the page goes: the panel's width.
    let width: CGFloat
    let corner: CGFloat
    let dark: Bool
    let router: Router

    /// How dark the page gets once it's aside: as iOS dims what one of its sheets covers (measured on its own Settings
    /// sheet: white goes to 204 in light). In dark the page sinks into the panel's black, as under a sheet.
    private static let dim = (light: 0.2, dark: 0.5)
    /// Its edge, drawn over the dim: a line a little darker than the dimmed page in light, a little lighter in dark
    /// (where the dimmed page and the panel's black are nearly one color), so the page always stands apart.
    private static let edge = (light: Color.black.opacity(0.12), dark: Color.white.opacity(0.16))

    nonisolated var animatableData: CGFloat {
        get { shown }
        set { shown = newValue }
    }

    func body(content: Content) -> some View {
        // Where the page is right now, for a finger that catches it on its way.
        let _ = router.drawerPlace = shown
        let shape = RoundedRectangle(cornerRadius: corner * min(1, max(0, shown) * 6), style: .continuous)
        content
            // Dimmed, and a tap anywhere on the page that's left closes the panel. No shadow.
            .overlay {
                Color.black
                    .opacity(Double(shown) * (dark ? Self.dim.dark : Self.dim.light))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { router.closeDrawer() }
                    .allowsHitTesting(router.showDrawer)
                    .accessibilityHidden(true)
            }
            // Its edge: one point, all round the page, in with the first of the move.
            .overlay {
                shape
                    .strokeBorder(dark ? Self.edge.dark : Self.edge.light, lineWidth: 1)
                    .opacity(Double(min(1, max(0, shown) * 4)))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .mask { shape.ignoresSafeArea() }
            .geometryGroup()
            .offset(x: max(0, shown) * width)
    }
}

/// What the side panel holds: the name; the pages, the one on screen on a quiet gray (Agent, where the server offers the
/// AI, with its mark); and at the foot who is signed in — their initials on a round glass button that opens Settings
/// (Usage is there too).
struct PhoneDrawer: View {
    /// The account's glass button: the composer's round buttons' size (`ComposerBar`), growing with the text as they do.
    @ScaledMetric(relativeTo: .callout) private var accountSize: CGFloat = 50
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
            ScrollView { pages }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)

            // Under the pages' signs (its middle on theirs: 12 + 14 + 26 / 2 = 39), and as large and as low as the round
            // buttons at the page's foot (the composer's), in line with them.
            account
                .padding(.leading, max(0, 39 - accountSize / 2))
                .padding(.top, 8)
                .padding(.bottom, 8)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            // The sidebar's gray from edge to edge; the page beside it has its own edge.
            Color.canvas.ignoresSafeArea()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .task(id: router.showDrawer) {
            if router.showDrawer { await offer.refresh(model.session.backend) }
        }
    }

    private var pages: some View {
        VStack(spacing: 2) {
            ForEach(Router.Page.shown) { page in
                DrawerRow(title: page.label, current: router.page == page, agent: page == .agent) {
                    choose(page)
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

    /// A page picked in the panel, as the apps with a side panel do it (Claude, Mail, Gmail): the row lights up and the
    /// page beside it turns into the new one at once, with nothing of its own moving; as soon as that is on screen the
    /// page slides back. (Drawing a new page can take longer than a frame: a move started together with it would skip its
    /// beginning.) What was there already: the panel just closes.
    private func choose(_ page: Router.Page) {
        let tab = router.tab, day = router.selected
        if router.page != page { Haptics.select() }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { router.go(to: page, today: clock.today) }
        guard router.tab != tab || router.selected != day else { return router.closeDrawer() }
        Task { @MainActor in
            await NextFrame.drawn()
            router.closeDrawer()
        }
    }

    /// Who is signed in, and nothing more: their initials (or photo) on a round glass button, as the page's own round
    /// buttons. It opens Settings, where the name, the email and Sign out are.
    private var account: some View {
        GlassIconButton(label: "\(user.name), \(user.email)", size: accountSize) {
            router.closeDrawer()
            router.openSettings()
        } glyph: {
            AccountGlyph(user: user, size: accountSize)
        }
        .accessibilityHint("Opens Settings")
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
            // The page on screen: a flat gray, the color a row takes while pressed (no shadow).
            .background {
                if current { Capsule().fill(.line) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: 27, pressed: .line))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

extension Router {
    /// Something is open over the page (a sheet, a goal, Focus, Speak): the side panel and a shake stay out of the way.
    var covered: Bool { sheetOpen || focus }

    func openDrawer() {
        // The keyboard steps aside for the panel.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(Self.drawerMotion) { showDrawer = true }
    }

    /// Only the panel and the page's place move with it: what the page shows next (a page picked in the panel) comes
    /// without animation.
    func closeDrawer() {
        withAnimation(Self.drawerMotion) { showDrawer = false }
    }

    private static var drawerMotion: Animation? {
        UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : DrawerLayer.spring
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
/// it always opens the panel. `place`: how far out the panel is as the finger takes it, 0…1 (it may be on its way);
/// `moved`: where the finger has it; `settled`: let go, whether it comes to rest out, and how fast it was going (all the
/// way across in a second is 1).
private struct PanelDrags: UIViewRepresentable {
    let open: Bool
    /// Nothing is open over the page (a sheet, Focus, Speak).
    let free: Bool
    let width: CGFloat
    let place: () -> CGFloat
    let moved: (CGFloat) -> Void
    let settled: (Bool, CGFloat) -> Void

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
        context.coordinator.place = place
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
        var place: () -> CGFloat = { 0 }
        var moved: (CGFloat) -> Void = { _ in }
        var settled: (Bool, CGFloat) -> Void = { _, _ in }
        /// How far out the panel was when the finger took it.
        private var from: CGFloat = 0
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
            if pan.state == .began {
                // From where the page is, at rest or on its way, and from where the finger is now: the few points it
                // went before this was a drag would make the page jump.
                from = place()
                pan.setTranslation(.zero, in: view)
                // The keyboard steps aside for the panel, as it does for the button.
                if pan === opening { view.endEditing(true) }
            }
            let x = pan.translation(in: view).x
            let shown = max(0, min(1, from + x / width))
            switch pan.state {
            case .began, .changed:
                moved(shown)
            case .ended:
                // Where it would come to rest, let go at this speed: past two fifths of the way, it goes on.
                let speed = pan.velocity(in: view).x / width
                let rest = from + x / width + speed * 0.15
                settled(pan === closing ? rest > 0.6 : rest > 0.4, speed)
            case .cancelled, .failed:
                // Called off (a second finger, a call coming in): to whichever side it is nearer.
                settled(shown > 0.5, 0)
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

        /// A task's row left swiped open closes at the first touch anywhere else, and the system counts that touch as done
        /// the moment it lands: it would take the whole drag away from the panel and leave it to the row under the finger
        /// (in from the screen's edge, that row's task was marked done). The two go together.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other.state == .ended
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

/// What the account's glass button holds: the initials in ink, as large as the round buttons' signs; a photo, where there
/// is one, inside the glass's rim.
private struct AccountGlyph: View {
    let user: AppUser
    /// The glass button's.
    let size: CGFloat

    var body: some View {
        if let image = user.image, let url = URL(string: image) {
            AsyncImage(url: url) { phase in
                if let img = phase.image { img.resizable().scaledToFill() } else { initials }
            }
            .frame(width: size - 8, height: size - 8)
            .clipShape(Circle())
        } else {
            initials
        }
    }

    private var initials: some View {
        Text(verbatim: Avatar.initials(user.name))
            .font(.system(size: (size * 0.34).rounded(), weight: .semibold))
            .tracking(0.3)
            .foregroundStyle(.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}
