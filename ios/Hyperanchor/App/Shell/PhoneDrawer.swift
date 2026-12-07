import SwiftUI
import UIKit

// iPhone: the side panel. A burger at the top left (where the name used to be) opens it, and so does a swipe in from
// the left edge, so it's within reach of the thumb wherever the hand is. Everything there is to switch to lives in it:
// the pages, Search, and at its foot today's tokens and the account, which opens Settings.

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

/// Opens the side panel (iPhone, top left).
struct MenuButton: View {
    @Environment(Router.self) private var router

    var body: some View {
        Button {
            router.openDrawer()
        } label: {
            MenuGlyph()
                .foregroundStyle(.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Menu")
        .accessibilityHint("Pages, search and settings")
        .accessibilityShowsLargeContentViewer { Label("Menu", systemImage: "line.3.horizontal") }
        .accessibilityIdentifier("menu")
    }
}

/// The side panel over the page: it slides in from the left over a dimmed page, follows the finger when dragged, and
/// goes with a tap on the page, a drag to the left, or once something in it is chosen. Reduce Motion: it fades.
struct DrawerLayer: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// While a finger drags the panel: how far it is out, 0…1. Nil at rest.
    @State private var dragged: CGFloat?

    static func width(in total: CGFloat) -> CGFloat { min(320, (total * 0.84).rounded()) }

    var body: some View {
        GeometryReader { g in
            let width = Self.width(in: g.size.width)
            let shown = dragged ?? (router.showDrawer ? 1 : 0)
            ZStack(alignment: .leading) {
                Color.scrim
                    .opacity(Double(shown))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { router.closeDrawer() }
                    .allowsHitTesting(router.showDrawer)
                    .accessibilityElement()
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)
                    // Said outright: the middle of the dimmed page, where VoiceOver would tap, lies under the panel.
                    .accessibilityAction { router.closeDrawer() }
                    .accessibilityHidden(!router.showDrawer)
                PhoneDrawer(user: user)
                    .frame(width: width)
                    .offset(x: reduceMotion ? 0 : -(1 - shown) * (width + 24))
                    .opacity(reduceMotion ? Double(shown) : 1)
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
            // A swipe in from the left edge opens it, and a drag to the left closes it — started anywhere, on a row of
            // the panel too. Either way the panel follows the finger.
            .background {
                PanelDrags(open: router.showDrawer, free: !router.covered, width: width) { shown in
                    dragged = shown
                } settled: { open in
                    settle(open: open)
                }
            }
            .animation(dragged == nil ? Motion.choose(.spring(duration: 0.32, bounce: 0), reduceMotion: reduceMotion) : nil, value: router.showDrawer)
        }
        .ignoresSafeArea(.keyboard)
    }

    private func settle(open: Bool) {
        withAnimation(Motion.choose(.spring(duration: 0.28, bounce: 0), reduceMotion: reduceMotion)) {
            dragged = nil
            if open { router.openDrawer() } else { router.closeDrawer() }
        }
    }
}

/// What the side panel holds: the name; the pages, the one on screen raised; Search; what's coming (Agent, with a card
/// that says what it will do); and at the foot Usage with what's left of today's AI tokens (where the server offers the
/// AI) and who is signed in — a tap there opens Settings.
struct PhoneDrawer: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var agentCard = false
    private let offer = AIOffer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark(size: 19)
                .padding(.horizontal, 22)
                .frame(height: 52)

            // The pages and Search scroll only where they don't fit (a small phone at the largest text sizes).
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Router.Page.allCases) { page in
                        DrawerRow(title: page.label, current: router.page == page) {
                            router.closeDrawer()
                            router.go(to: page, today: clock.today)
                        } icon: {
                            PageGlyph(page: page, size: 20)
                        }
                        .accessibilityIdentifier("page.\(page.rawValue)")
                    }
                    DrawerRow(title: "Search") {
                        router.closeDrawer()
                        router.showSearch = true
                    } icon: {
                        Image(systemName: Icon.search).font(.system(size: 16, weight: .regular))
                    }
                    .accessibilityIdentifier("menu.search")

                    Text("Soon")
                        .font(.token(Tokens.Typography.caption, weight: .medium))
                        .foregroundStyle(.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.top, 18)
                        .padding(.bottom, 4)
                    DrawerRow(title: "Agent", quiet: true, expanded: agentCard) {
                        withAnimation(Motion.choose(.snappy(duration: 0.26), reduceMotion: reduceMotion)) { agentCard.toggle() }
                    } icon: {
                        PageGlyph(.agent, size: 20)
                    }
                    .accessibilityHint("Shows what it will do")
                    .accessibilityIdentifier("page.agent")
                    if agentCard {
                        AgentSoonCard()
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                            .padding(.bottom, 10)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.surface))
                            .elevation(Tokens.Shadow.lift, cornerRadius: 14)
                            .padding(.horizontal, 2)
                            .padding(.top, 4)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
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
            // The sidebar's gray from edge to edge, a hairline where it ends and a soft shadow onto the page.
            Rectangle()
                .fill(Color.canvas)
                .overlay(alignment: .trailing) { Rectangle().fill(Color.line).frame(width: 1) }
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.14), radius: 24, x: 6, y: 0)
                .ignoresSafeArea()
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
                Avatar(user: user, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(user.name)
                        .font(.token(Tokens.Typography.callout, weight: .semibold))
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
            .padding(.horizontal, 12)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: Tokens.Radius.lg, pressed: .line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(user.name), \(user.email)")
        .accessibilityHint("Opens Settings")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("menu.settings")
    }
}

/// A line of the side panel, sized for a thumb: its sign and name, raised when it's the page on screen; quiet (gray) for
/// what isn't open yet.
private struct DrawerRow<Icon: View>: View {
    let title: String
    var current = false
    var quiet = false
    var expanded: Bool? = nil
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                icon()
                    .foregroundStyle(current ? .ink : quiet ? .ink3 : .ink2)
                    .frame(width: 24)
                Text(title)
                    .font(.token(Tokens.Typography.callout, weight: current ? .semibold : .medium))
                    .foregroundStyle(quiet ? .ink3 : .ink)
                Spacer(minLength: 4)
                if let expanded {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.ink3)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background {
                if current {
                    RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                        .fill(.surface)
                        .elevation(Tokens.Shadow.lift, cornerRadius: Tokens.Radius.lg)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: Tokens.Radius.lg, pressed: .line))
        .accessibilityLabel(quiet ? "\(title), soon" : title)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

extension Router {
    /// Something is open over the page (a sheet, Focus, Speak): the side panel stays out of the way.
    var covered: Bool { showSettings || showUsage || showSearch || showDayPicker || showSpeak || showAccount || focus }

    func openDrawer() {
        // The keyboard steps aside for the panel.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        showDrawer = true
    }

    func closeDrawer() {
        showDrawer = false
    }
}

// MARK: - The drags that open and close it

/// The panel's two drags, as the system recognizes them on the window: a swipe in from the screen's left edge while
/// the panel is in (it starts only at the very edge, and scrolling or a row's swipe wait for it to fail, which it does
/// at once anywhere else), and a drag to the left while it is out. The second is the system's own too, not a SwiftUI
/// gesture, for the sake of the rows: a finger that starts on one of them and moves along it never leaves the row, so
/// the row would take the drag for a tap — a recognizer on the window takes the touch away from the row as it begins.
/// `moved`: how far out the panel is, 0…1; `settled`: let go, and whether it comes to rest out.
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
        private var opening: UIScreenEdgePanGestureRecognizer?
        private var closing: UIPanGestureRecognizer?

        func attach(to window: UIWindow) {
            guard opening?.view !== window else { return }
            detach()
            let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handle(_:)))
            edge.edges = .left
            edge.delegate = self
            window.addGestureRecognizer(edge)
            opening = edge
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            window.addGestureRecognizer(pan)
            closing = pan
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

        /// Only on the page itself (not while a sheet, Focus or an alert is over it): the edge swipe while the panel
        /// is in, the drag while it is out — and that one only when it sets off sideways, so the panel's own list
        /// still scrolls. (Sideways to the right too: the panel has nowhere further to go, but a row is not tapped
        /// by a finger that slid along it.)
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let window = gestureRecognizer.view as? UIWindow, window.rootViewController?.presentedViewController == nil else { return false }
            if gestureRecognizer === opening { return free && !open }
            guard open, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: window)
            return abs(speed.x) > abs(speed.y)
        }

        /// Other drags (scrolling, a row's swipe) wait until ours has let the touch go — at once, when it isn't ours.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer, other !== opening, other !== closing else { return false }
            return gestureRecognizer === opening || open
        }
    }
}
