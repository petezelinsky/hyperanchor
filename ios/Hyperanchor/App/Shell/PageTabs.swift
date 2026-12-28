import SwiftUI
import UIKit

// iPhone: the pages in a row at the foot of the screen, where the thumb is, as in the Claude app: their signs and nothing
// else, right on the page (no bar, no glass, no line over it). The page on screen has its sign full of ink, on a flat gray
// capsule. There are four: Tasks, Goals (with the way to its Roadmap in the row on top), the Agent, and the person's own page.

/// The row itself. A tap opens a page as it was left (`PagePlaces`); on the page that is open already it goes back to where
/// that page begins: today, the period running now, where you are on the road, the top of the list. A sheet that leaves the page in reach (the Roadmap's
/// tray) stands in the row's place: its signs go for that long.
struct PageTabs: View {
    /// The home indicator's room.
    let foot: CGFloat
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A sign's place: as high as every control of the app's bars, and as wide as it takes for a capsule to lie, not stand.
    private static let place = CGSize(width: 68, height: 44)
    /// Between the row and what stands over it.
    private static let air: CGFloat = 3

    /// How far over the screen's edge the row stands: a little into the home indicator's room; where there is none, clear
    /// of the edge.
    private static func lift(_ foot: CGFloat) -> CGFloat { max(6, foot - 4) }
    /// What the row takes of the page, over the home indicator's room.
    static func room(_ foot: CGFloat) -> CGFloat { air + place.height + lift(foot) - foot }

    var body: some View {
        let away = router.roadmapSheet
        Evenly {
            ForEach(Router.Page.row) { sign($0) }
        }
        .frame(height: Self.place.height)
        .opacity(away ? 0 : 1)
        .animation(.easeOut(duration: Tokens.Motion.base), value: away)
        .allowsHitTesting(!away)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Pages"))
        .accessibilityAddTraits(.isTabBar)
        .outOfReach(away)
        .padding(.top, Self.air)
        .padding(.bottom, Self.lift(foot) - foot)
        .background {
            // Nothing under the row answers a finger, down to the screen's edge.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {}
                .ignoresSafeArea(edges: .bottom)
                .accessibilityHidden(true)
        }
    }

    private func sign(_ page: Router.Page) -> some View {
        let current = router.page == page
        return Button {
            open(page)
        } label: {
            TabGlyph(page: page, filled: current)
                .foregroundStyle(current ? .ink : .ink3)
                // (The page is there at once; its sign takes the ink in its own time.)
                .transaction(value: current) {
                    $0.disablesAnimations = false
                    $0.animation = reduceMotion ? nil : .easeOut(duration: Tokens.Motion.base)
                }
                .frame(width: Self.place.width, height: Self.place.height)
        }
        .buttonStyle(PageTabStyle(current: current))
        .accessibilityLabel(page.phoneLabel)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(page.phoneLabel, systemImage: page.symbol) }
        .accessibilityIdentifier("page.\(page.rawValue)")
    }

    private func open(_ page: Router.Page) {
        guard router.page != page else { return again(page) }
        Haptics.select()
        // The page is there at once, with nothing of its own moving.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            router.places.back(to: page)
            router.go(to: page, today: clock.today)
        }
    }

    /// The page on screen, tapped again.
    private func again(_ page: Router.Page) {
        let there = (router.tab, router.showsPresent(clock.today))
        switch page {
        case .tasks, .analytics: router.go(to: page, today: clock.today)
        // (From the Roadmap back to the goals themselves.)
        case .goals, .roadmap:
            if router.tab == .roadmap {
                Haptics.select()
                router.places.back(to: .goals)
                router.tab = .goals
                return
            }
        case .agent: break
        }
        // (Nothing to go back to: it is already where it begins, and only its list may be further down.)
        if there == (router.tab, true) { PageTop.show() }
    }
}

/// A place in the row: the capsule comes under a finger as soon as it is down. Let go, the page and the capsule are there in
/// one frame.
private struct PageTabStyle: ButtonStyle {
    let current: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Capsule()
                    // (Laid over the page's own color: as clear on Goals' paper as on white.)
                    .fill(.ink.opacity(contrast == .increased ? 0.15 : 0.09))
                    .opacity(current || configuration.isPressed ? 1 : 0)
                    .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            }
            // The whole of its share of the row takes the tap, and a little over and under it.
            .frame(maxWidth: .infinity)
            .contentShape(TallerShape(by: 4))
    }
}

/// Side by side, as far from each other as from the screen's sides.
private struct Evenly: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 320, height: proposal.height ?? subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let slot = bounds.width / CGFloat(subviews.count + 1)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + slot * CGFloat(i + 1), y: bounds.midY), anchor: .center,
                       proposal: ProposedViewSize(width: slot, height: bounds.height))
        }
    }
}

extension Router.Page {
    /// iPhone's four.
    static let row: [Router.Page] = [.tasks, .goals, .agent, .analytics]

    /// The system's nearest sign, for where it shows its own (the large one a long press brings up at the largest text sizes).
    var symbol: String {
        switch self {
        case .tasks: "checkmark.square"
        case .goals: Icon.goals
        case .roadmap: "location.north"
        case .analytics: "person"
        case .agent: "ellipsis.bubble"
        }
    }
}

// MARK: - Its place under the page

extension View {
    /// iPhone: the pages' row at the foot of the screen, under this page. The page keeps clear of it as it does of the home
    /// indicator. The keyboard comes over the row, and takes the row's room as it comes: what stands at the page's foot goes
    /// from the one to the other in a single move, the keyboard's own.
    func standsOverPageTabs(_ on: Bool, foot: CGFloat) -> some View { modifier(PageTabsPlace(on: on, foot: foot)) }

    /// What scrolls toward the row fades into the page before it gets there. (Said of the page alone: toasts float over it.)
    func fadesIntoPageTabs() -> some View { modifier(PageTabsFade()) }

    /// The page's color at its foot, which the row stands on; nil: there is a bar with a ground of its own there, down to
    /// the screen's edge. (Unless a page says so, its foot is as white as the rest of it.)
    func pageGround(_ color: Color?) -> some View { preference(key: PageGroundKey.self, value: .some(color)) }

    /// The home indicator's room at the window's foot, whatever the keyboard does.
    func readsFoot(_ foot: Binding<CGFloat>) -> some View {
        background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { foot.wrappedValue = $0 }
                .ignoresSafeArea(.keyboard)
                .accessibilityHidden(true)
        }
    }
}

extension EnvironmentValues {
    /// iPhone: what the pages' row takes of the page's foot (none: there is no row), for a page that goes on under it (the
    /// Roadmap's map).
    @Entry var pageTabsRoom: CGFloat = 0
    /// The home indicator's room under that.
    @Entry fileprivate var pageTabsFoot: CGFloat = 0
    /// How much of that is left while the keyboard comes over it, 1 to 0.
    @Entry fileprivate var pageTabsShare: CGFloat = 1
}

private struct PageGroundKey: PreferenceKey {
    static let defaultValue: Color?? = nil
    static func reduce(value: inout Color??, nextValue: () -> Color??) { value = nextValue() ?? value }
}

/// The page's color at its foot, down to the screen's edge: it comes in a short way over the row, and under the row there is
/// nothing else. Laid over the page.
struct PageGround: View {
    var color = Color.surface
    @Environment(\.pageTabsRoom) private var room
    @Environment(\.pageTabsFoot) private var foot

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom)
                .frame(height: 32)
            color
        }
        .frame(height: 28 + room + foot)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PageTabsFade: ViewModifier {
    @Environment(\.pageTabsRoom) private var room
    @Environment(\.pageTabsShare) private var share

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(PageGroundKey.self) { said in
            if room > 0, let color = said ?? Color.surface {
                PageGround(color: color).opacity(share)
            }
        }
    }
}

private struct PageTabsPlace: ViewModifier {
    let on: Bool
    let foot: CGFloat
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        let whole = on ? PageTabs.room(foot) : 0
        GeometryReader { g in
            let room = max(0, whole - max(0, g.safeAreaInsets.bottom - foot)), share = room / max(whole, 1)
            content
                .environment(\.pageTabsRoom, whole)
                .environment(\.pageTabsFoot, on ? foot : 0)
                .environment(\.pageTabsShare, share)
                // (The Roadmap's map goes on under the row, and leaves the room itself; so do the goals beside it.)
                .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: router.tab == .roadmap || router.tab == .goals ? 0 : room) }
                .overlay {
                    if on {
                        PageTabs(foot: foot)
                            // (Nothing of it shows through the keyboard's glass; it goes as the keyboard covers it.)
                            .opacity(share)
                            .animation(.easeOut(duration: Tokens.Motion.fast), value: share == 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .ignoresSafeArea(.keyboard)
                    }
                }
        }
    }
}

/// The list on the page goes back to its top, as after a tap on the clock.
@MainActor
enum PageTop {
    static func show() {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let root = window?.rootViewController?.view, let list = list(in: root) else { return }
        let top = -list.adjustedContentInset.top
        if list.contentOffset.y > top + 1 { list.setContentOffset(CGPoint(x: list.contentOffset.x, y: top), animated: !UIAccessibility.isReduceMotionEnabled) }
    }

    /// What scrolls down the page: the largest there is, as wide as the page.
    private static func list(in root: UIView) -> UIScrollView? {
        var found: [UIScrollView] = [], left = [root]
        while let view = left.popLast() {
            guard !view.isHidden, view.alpha > 0.01 else { continue }
            // (Not one on the page beside this one.)
            if let scroll = view as? UIScrollView, scroll.scrollsToTop, scroll.bounds.width > root.bounds.width * 0.8,
               root.bounds.contains(CGPoint(x: scroll.convert(scroll.bounds, to: root).midX, y: root.bounds.midY)),
               scroll.contentSize.width <= scroll.bounds.width + 1 {
                found.append(scroll)
            }
            left.append(contentsOf: view.subviews)
        }
        return found.max { $0.bounds.height < $1.bounds.height }
    }
}
