import SwiftUI

/// iPad: the bar on top of the work area (`AppBar` in Sidebar.tsx). It arranges itself by its own width, as the web's
/// does (the sidebar can be shown or hidden, the window narrow or wide):
/// - 860 points and wider: three parts that never crowd each other. On the left, what's on screen: the arrows, then its
///   name and date (the arrows come first, so they stay put however long the date is), and the way back to the present
///   once away from it. In the middle, the switch (Day / Week / Month or Analytics' periods). On the right, the day's
///   count beside Focus.
/// - 560 to 860: the count moves to the end of the left part, before the switch, and Focus keeps just its sign under
///   700 points (where the switch narrows too).
/// - narrower: two rows, the switch across the top.
/// A date that doesn't fit beside its name gives way to its short form, then to the name alone; under 640 points a day
/// far from today is named in one piece. With the sidebar hidden, the button that brings it back is the only thing
/// before the arrows, and saving's status moves to the right. The bar stops growing at the larger text sizes (a long
/// press enlarges a control, as in iOS's own bars).
struct AppBar: View {
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @State private var width: CGFloat = 1000

    var body: some View {
        let bar = BarModel(router: router, today: clock.today, activeGoals: goals.active.count, earliest: store.earliest(clock.today))
        let hasSwitch = router.tab.isPlanner || router.tab == .analytics
        Group {
            if width >= 860 {
                HStack(spacing: 16) {
                    leading(bar)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    BarSwitch()
                    HStack(spacing: 12) {
                        if prefs.sidebarHidden { SyncStatus() }
                        BarActions(wide: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .frame(minHeight: 56)
            } else if width >= 560 || !hasSwitch {
                let roomy = width >= 700
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        leading(bar)
                        Spacer(minLength: 0)
                        BarCount()
                    }
                    .frame(maxWidth: .infinity)
                    BarSwitch(compact: !roomy)
                    HStack(spacing: 12) {
                        if prefs.sidebarHidden { SyncStatus(short: true) }
                        BarActions(wide: roomy, count: false)
                    }
                    .fixedSize()
                }
                .frame(minHeight: 56)
            } else {
                VStack(spacing: 0) {
                    BarSwitch()
                        .padding(.top, 10)
                    HStack(spacing: 12) {
                        leading(bar)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if prefs.sidebarHidden { SyncStatus(short: true) }
                        BarActions(wide: false)
                    }
                    .frame(minHeight: 48)
                }
            }
        }
        .padding(.horizontal, 16)
        .background(.surface)
        .hairline(.bottom)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// The button that brings the sidebar back (when it's hidden), the arrows, the name and date, the way back.
    private func leading(_ bar: BarModel) -> some View {
        HStack(spacing: 8) {
            if prefs.sidebarHidden {
                SidebarButton(hide: false)
            }
            BarLeading(bar: bar, wide: true, narrow: width < 640)
        }
    }
}

/// iPhone: the row on top of every page (`PageBar`). It stays there while the page scrolls, and what goes under it fades into
/// the page's white, as at the bottom bar. It keeps its size at every text size, like iOS's own bars (a long press enlarges a
/// control).
///
/// While the Roadmap shows one goal's route, the row gives its place to the route's banner, as a navigator's screen has
/// nothing over the map but the next turn: the banner hangs from the row's top down over the map.
struct PhoneTopBar: View {
    /// Something has scrolled under the row.
    let scrolled: Bool
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How high the row is: its controls, and the air over and under them.
    private static let height: CGFloat = 56

    var body: some View {
        let route = router.tab == .roadmap ? router.roadmapRoute : nil
        PageBar()
            .dynamicTypeSize(...DynamicTypeSize.large)
            .opacity(route == nil ? 1 : 0)
            // (Out of the banner's way before it is there; back once it has gone.)
            .animation(route == nil ? .easeOut(duration: Tokens.Motion.base).delay(0.08) : .easeOut(duration: Tokens.Motion.press), value: route != nil)
            .allowsHitTesting(route == nil)
            .accessibilityHidden(route != nil)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background { TopRowBackdrop(scrolled: scrolled) }
            .overlay(alignment: .top) {
                if let route {
                    // (As far from the screen's sides as the sheet under the map floats.)
                    RoadmapBanner(map: route)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                        // What of it hangs over the map: the map keeps its farthest thing out from under it.
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { route.banner(takes: max(0, $0 - Self.height)) }
                        // What goes under it fades into the page's white, as under the row itself.
                        .background { TopRowBackdrop(scrolled: true) }
                        // (It comes down into its place, and stays clear of the clock over it.)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .modifier(active: BannerDrop(there: 0), identity: BannerDrop(there: 1)),
                            removal: .opacity.combined(with: .offset(y: -10)).animation(.easeIn(duration: Tokens.Motion.fast))))
                }
            }
            .animation(Motion.choose(Motion.out(Tokens.Motion.move), reduceMotion: reduceMotion), value: route != nil)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: scrolled)
    }
}

/// Behind the first row, up under the status bar: the page's white. Once something of the page is under the row, the
/// page fades into that white just below it, with no line and no shadow, as it does above the bar at the bottom.
struct TopRowBackdrop: View {
    let scrolled: Bool

    private static let fade: CGFloat = 16

    var body: some View {
        VStack(spacing: 0) {
            Color.surface
            LinearGradient(colors: [.surface, Color.surface.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
                .opacity(scrolled ? 1 : 0)
        }
        .padding(.bottom, -Self.fade)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }
}

/// The arrows, the name and the date, and the way back to the present.
struct BarLeading: View {
    let bar: BarModel
    /// iPad: the date in full where it fits.
    let wide: Bool
    /// A bar under 640 points (a narrow window's): a day far from today is named in one piece.
    var narrow = false
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            if let nav = bar.nav {
                StepperArrows(prevLabel: nav.prev, nextLabel: nav.next, prevDisabled: nav.prevDisabled, nextDisabled: nav.nextDisabled,
                              onPrev: { step(-1) }, onNext: { step(1) })
            }
            BarTitle(head: bar.head, wide: wide, narrow: narrow)
                .layoutPriority(1)
            if let back = bar.nav?.back {
                ReturnButton(label: back) {
                    animated(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { router.goToToday(clock.today) }
                }
                // It pops in (just fades with Reduce Motion) and leaves in 110 ms.
                .transition(.asymmetric(insertion: reduceMotion ? .opacity.animation(Motion.reduced)
                                            : .opacity.combined(with: .scale(scale: 0.96)).animation(Motion.out(Tokens.Motion.fast)),
                                        removal: .opacity.animation(Motion.exit)))
            }
        }
        // Without arrows the name lines up with the edge.
        .padding(.leading, bar.nav == nil ? -8 : 0)
    }

    private func step(_ direction: Int) {
        router.selectedTask = nil
        router.step(direction, today: clock.today, earliest: store.earliest(clock.today))
    }
}

/// The page's name and the date beside it, on one baseline (Day: "Today  Friday, November 13"). Day's and Week's are a
/// button that opens the month to pick a day from. The date is given in full where there's room, else short, else cut.
/// In a narrow bar a day far from today is named in one piece ("Wed, Nov 11"), as on the web.
struct BarTitle: View {
    let head: BarModel.Head
    let wide: Bool
    var narrow = false
    @Environment(Router.self) private var router

    var body: some View {
        if head.picksDay {
            Button {
                router.showDayPicker.toggle()
            } label: {
                words
                    .background(router.showDayPicker ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                    .contentShape(TallerShape(by: 6))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(spoken)
            .accessibilityHint(tr("Pick a day"))
            .accessibilityShowsLargeContentViewer { Text(spoken) }
            .accessibilityIdentifier("bar.title")
            .popover(isPresented: Binding(get: { wide && router.showDayPicker }, set: { router.showDayPicker = $0 }), arrowEdge: .top) {
                DayPicker(large: false)
                    .padding(16)
                    .frame(width: 320)
                    .modifier(PopoverSurface())
                    .presentationCompactAdaptation(.popover)
            }
        } else {
            words
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("bar.title")
        }
    }

    private var words: some View {
        let onepiece = narrow ? head.titleNarrow : nil
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(onepiece ?? head.title)
                .font(.token(Tokens.Typography.headline, weight: .semibold))
                .tracking(-0.014 * 17)
                .foregroundStyle(.ink)
                .lineLimit(1)
                .fixedSize()
            if onepiece == nil, let soft = head.soft {
                // In full where it fits, else short, else as much of the short one as fits ("Sat, …"); the name alone
                // only when there's no room for even that.
                ViewThatFits(in: .horizontal) {
                    if wide { date(soft) }
                    date(head.softShort ?? soft)
                    date(head.softShort ?? soft).frame(minWidth: 36, idealWidth: 36, maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        }
        // Another day or period is named at once: two names never show through each other on the way. (Only a new name:
        // when the page itself moves, its name moves with it.)
        .transaction(value: spoken) { $0.animation = nil }
        .padding(.horizontal, 8)
        .frame(minHeight: 32)
    }

    private func date(_ text: String) -> some View {
        Text(text)
            .font(.token(Tokens.Typography.body))
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .lineLimit(1)
    }

    private var spoken: String {
        head.soft.map { "\(head.title), \($0)" } ?? head.title
    }
}

/// The switch in the middle: Day / Week / Month, or Analytics' periods. Nothing on Goals and on the Roadmap.
struct BarSwitch: View {
    var compact = false
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock

    var body: some View {
        if router.tab == .analytics {
            SegmentedSwitch(label: tr("Period"), options: Stats.Period.allCases.map { ($0, $0.label) },
                            selection: Binding(get: { router.period }, set: { router.period = $0 }),
                            compact: compact, floats: true)
                .accessibilityIdentifier("periodSwitch")
        } else if router.tab.isPlanner {
            SegmentedSwitch(label: tr("View"), options: Router.Tab.planner.map { ($0, $0.label) },
                            selection: Binding(get: { router.tab }, set: { router.show($0, today: clock.today) }),
                            compact: compact, floats: true)
                .accessibilityIdentifier("viewSwitch")
        }
    }
}

/// What the planner offers on the right: how much of the day on screen is done (Day), beside Focus; on Goals and on the
/// Roadmap, New goal.
struct BarActions: View {
    let wide: Bool
    /// The day's count (a narrower iPad bar has it before the switch instead).
    var count = true
    @Environment(Router.self) private var router

    @Environment(Preferences.self) private var prefs
    private let dock = SummaryDock.shared

    var body: some View {
        if router.tab.isPlanner {
            if count { BarCount() }
            FocusButton(wide: wide)
        } else if router.tab == .analytics, AIOffer.shared.summary != false, dock.place == .sheet || !dock.open(prefs) {
            // The AI summary: its button stands where the page's actions do; open, the sidebar takes its corner.
            SummaryToggle()
        } else if router.tab == .agent {
            RulesButton()
        } else if router.tab == .goals || router.tab == .roadmap {
            NewGoalButton(wide: wide)
        }
    }
}

/// Goals and the Roadmap: New goal (on Goals, as N does): a glass capsule with its words where there's room, a round glass + where the bar is
/// narrow. There once the goals are read.
struct NewGoalButton: View {
    let wide: Bool
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals

    var body: some View {
        if goals.ready {
            BarGlassButton(title: tr("New goal"), wide: wide) {
                router.newGoalRequest = UUID()
            } glyph: {
                // Round, the bars' size; beside the word, the word's own size, as a Label draws it.
                Image(systemName: Icon.plus).font(.icon(wide ? 13 : Icon.barSize))
            }
            .accessibilityShowsLargeContentViewer { Label(tr("New goal"), systemImage: Icon.plus) }
            .accessibilityIdentifier("goals.newGoal")
        }
    }
}

/// A button of the bar: a glass capsule with a sign and words (`wide`), or just the sign in a glass circle.
struct BarGlassButton<Glyph: View>: View {
    let title: String
    let wide: Bool
    let action: () -> Void
    @ViewBuilder let glyph: () -> Glyph

    var body: some View {
        if wide {
            Button(action: action) {
                HStack(spacing: 6) {
                    glyph()
                    Text(title).font(.token(Tokens.Typography.footnote, weight: .semibold))
                }
                .foregroundStyle(.ink)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .contentShape(Capsule())
                .glassSurface(Capsule())
            }
            .buttonStyle(GlassPressStyle())
            .accessibilityLabel(title)
        } else {
            GlassIconButton(label: title, size: 44, action: action, glyph: glyph)
        }
    }
}

/// How much of the day on screen is done: a small ring and "2/7" (Day only).
struct BarCount: View {
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store

    var body: some View {
        if router.tab == .day {
            let list = store.tasks(on: router.selected)
            DayCount(done: list.count { $0.done }, total: list.count)
                // Each day has a count of its own: a day already finished opens with its ring full, and only the last
                // task ticked on the day in front is celebrated.
                .id(router.selected)
                .transition(.identity)
                .accessibilityIdentifier("bar.count")
        }
    }
}

/// Focus: one task at a time, on the day it is meant for (a glass button; just the sign where the bar is narrow). Off when
/// that day has nothing left to do.
struct FocusButton: View {
    let wide: Bool
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock

    var body: some View {
        let day = router.dayMeant(today: clock.today, picked: router.selectedTask.flatMap(store.task)?.date)
        let hasOpen = store.tasks(on: day).contains { !$0.done }
        BarGlassButton(title: tr("Focus"), wide: wide) {
            router.startFocus(on: day, hasOpen: hasOpen)
        } glyph: {
            FocusGlyph(size: wide ? 13 : 16)
        }
        .opacity(hasOpen ? 1 : 0.4)
        .disabled(!hasOpen)
        .accessibilityHint(tr("One task at a time"))
        .accessibilityShowsLargeContentViewer { Label(tr("Focus"), systemImage: Icon.focus) }
        .accessibilityIdentifier("focus")
    }
}

/// Shows or hides the sidebar (iPad); `[` does the same. In the sidebar's head it's a plain gray sign, as the other
/// panels' heads; in the bar it's round glass like everything beside it, the sign drawn in the bars' line.
struct SidebarButton: View {
    /// In the sidebar's head (it hides it); otherwise in the bar (it brings it back).
    let hide: Bool
    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if hide {
                Button(action: toggle) {
                    LineGlyph(.sidebarLeading)
                        .foregroundStyle(.ink3)
                        .frame(width: 28, height: 28)
                        .tapArea(8)
                }
                .buttonStyle(PressableStyle())
            } else {
                GlassIconButton(label: tr("Show sidebar"), action: toggle) {
                    LineGlyph(.sidebarLeading, size: 20, line: Icon.barLine)
                }
            }
        }
        .accessibilityLabel(hide ? tr("Hide sidebar") : tr("Show sidebar"))
        .accessibilityShowsLargeContentViewer { Label(hide ? tr("Hide sidebar") : tr("Show sidebar"), systemImage: Icon.sidebar) }
        .accessibilityIdentifier(hide ? "sidebar.hide" : "sidebar.show")
    }

    private func toggle() {
        animated(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { prefs.sidebarHidden.toggle() }
    }
}

extension Router {
    /// The switch and D / W / M (`showView` on the web): a planner view, picking no task. Month shows the chosen day's month;
    /// from a month the chosen day isn't in, Day and Week go to a day of that month.
    func show(_ view: Tab, today: DayKey) {
        if view == .month {
            month = selected.startOfMonth
        } else if view.isPlanner, tab == .month {
            select(dayMeant(today: today))
        }
        selectedTask = nil
        if view != .day { focus = false }
        tab = view
    }

    /// The day a new task or Focus is meant for (`dayMeant` on the web): the one on screen. In Week's lanes, where no day is
    /// marked, it is the picked task's (`picked`), or today if it is there; `marked`: iPhone's Week, whose bar says which
    /// day it writes to. In Month it is the chosen day if the month on screen has it, else today or the 1st.
    func dayMeant(today: DayKey, picked: DayKey? = nil, marked: Bool = false) -> DayKey {
        switch tab {
        case .week where !marked: picked ?? (selected.startOfWeek == today.startOfWeek ? today : selected)
        case .month where selected.startOfMonth != month: month == today.startOfMonth ? today : month
        default: selected
        }
    }

    /// Tasks (sidebar, the row at iPhone's foot): from another page, the planner view last on screen; from Tasks itself, today.
    func goHome(today: DayKey) {
        focus = false
        if page == .tasks {
            goToToday(today)
            show(.day, today: today)
        } else {
            open(.tasks)
        }
    }

    /// Focus, from the bar or `F`, on `day`'s page: when there's something left to do. `first`: the task it starts with.
    func startFocus(on day: DayKey, hasOpen: Bool, first: String? = nil) {
        guard hasOpen else { return }
        focusFirst = first
        if tab != .day || selected != day {
            open(day)
            selectedTask = nil
        }
        focus = true
    }
}

extension View {
    /// Room at the top of what scrolls on a page. (A margin of what scrolls, not an inset: iOS 26 and 27 keep the rows that
    /// scroll into a top inset out of reach.)
    func pageTopMargin(_ room: CGFloat = 0) -> some View { contentMargins(.top, room, for: .scrollContent) }
}

/// A popover's surface: the system's glass on iOS 26, the raised surface before.
struct PopoverSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content } else { content.presentationBackground(.elevated) }
    }
}

/// The route's banner comes down into its place: there at once, never half see-through over the row it takes the place of.
private struct BannerDrop: ViewModifier, Animatable {
    nonisolated var there: Double
    nonisolated var animatableData: Double {
        get { there }
        set { there = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(0.94 + 0.06 * there, anchor: .top)
            .offset(y: -26 * (1 - there))
            .opacity(min(1, there * 5))
    }
}
