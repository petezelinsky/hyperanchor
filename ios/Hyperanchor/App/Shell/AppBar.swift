import SwiftUI

/// iPad: the bar on top of the work area (`AppBar` in Sidebar.tsx). It arranges itself by its own width, as the web's
/// does (the sidebar can be shown or hidden, the window narrow or wide):
/// - 860 points and wider: three parts that never crowd each other. On the left, what's on screen: the arrows, then its
///   name and date (the arrows come first, so they stay put however long the date is), and the way back to the present
///   once away from it. In the middle, the switch (Day / Week / Month, Analytics' periods or the Roadmap's zoom). On the
///   right, the day's count beside Focus.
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
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @State private var width: CGFloat = 1000

    var body: some View {
        let bar = BarModel(router: router, today: clock.today, activeGoals: goals.active.count)
        let hasSwitch = router.tab.isPlanner || router.tab == .analytics || router.tab == .roadmap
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
                    .padding(.leading, -4)
            }
            BarLeading(bar: bar, wide: true, narrow: width < 640)
        }
    }
}

/// iPhone, the first row: the burger that opens the side panel, the switch in the middle, and the account (a plain circle
/// with the photo or initials; it opens Settings). It stays on top while the page scrolls and draws its edge only once
/// something is under it. It keeps its size at every text size, like iOS's own bars (a long press enlarges a control).
struct PhoneTopBar: View {
    let user: AppUser
    /// Something has scrolled under the row.
    let scrolled: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let glass = scrolled && Self.usesGlass(reduceTransparency: reduceTransparency)
        ZStack {
            // The switch sits in the middle of the row, whatever is at its ends.
            ViewThatFits(in: .horizontal) {
                BarSwitch(compact: false)
                BarSwitch(compact: true)
            }
            .padding(.horizontal, 52)
            HStack(spacing: 0) {
                // The burger's lines start at the page's edge; the 44-point target reaches past it.
                MenuButton().padding(.leading, -12)
                Spacer(minLength: 0)
                AccountButton(user: user).padding(.trailing, -6)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background { TopRowBackdrop(glass: glass) }
        .overlay(alignment: .bottom) {
            Rectangle().fill(.line).frame(height: 1).opacity(scrolled && !glass ? 1 : 0)
        }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: scrolled)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// iOS 26 and later, unless Reduce Transparency is on: once the page is under the row, Liquid Glass instead of the
    /// hairline.
    static func usesGlass(reduceTransparency: Bool) -> Bool {
        if #available(iOS 26, *) { return !reduceTransparency }
        return false
    }

}

/// Behind the first row, up under the status bar: the page's white, or the glass.
private struct TopRowBackdrop: View {
    let glass: Bool

    var body: some View {
        if #available(iOS 26, *) {
            if glass {
                Color.clear
                    .glassEffect(.regular, in: .rect)
                    .ignoresSafeArea(edges: .top)
                    .transition(.opacity)
            } else {
                white
            }
        } else {
            white
        }
    }

    private var white: some View {
        Color.surface
            .ignoresSafeArea(edges: .top)
            .transition(.opacity)
    }
}

/// iPhone, the second row: the arrows, the page's name and date and the way back; saving and the day's count. (Focus
/// is at the bottom of the screen on iPhone, beside the new-task field, where the thumb is.) It scrolls away with the
/// page (MainView slides it up under the first row).
struct PhoneDateBar: View {
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock

    var body: some View {
        let bar = BarModel(router: router, today: clock.today, activeGoals: goals.active.count)
        HStack(spacing: 12) {
            BarLeading(bar: bar, wide: false, narrow: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                SyncStatus(short: true)
                DaySortButton()
                BarActions(wide: false, focus: false)
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .background(.surface)
        .hairline(.bottom)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The arrows, the name and the date, and the way back to the present.
struct BarLeading: View {
    let bar: BarModel
    /// iPad: the date in full where it fits.
    let wide: Bool
    /// A bar under 640 points (a phone's, a narrow window's): a day far from today is named in one piece.
    var narrow = false
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            if let nav = bar.nav {
                StepperArrows(prevLabel: nav.prev, nextLabel: nav.next, nextDisabled: nav.nextDisabled,
                              onPrev: { step(-1) }, onNext: { step(1) })
            }
            BarTitle(head: bar.head, wide: wide, narrow: narrow)
                .layoutPriority(1)
            if let back = bar.nav?.back {
                ReturnButton(label: back) {
                    withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { router.goToToday(clock.today) }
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
        router.step(direction)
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
            .accessibilityHint("Pick a day")
            .accessibilityShowsLargeContentViewer { Text(spoken) }
            .accessibilityIdentifier("bar.title")
            .popover(isPresented: Binding(get: { wide && router.showDayPicker }, set: { router.showDayPicker = $0 }), arrowEdge: .top) {
                DayPicker(large: false)
                    .padding(12)
                    .frame(width: 284)
                    .presentationBackground(.elevated)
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

/// The switch in the middle: Day / Week / Month, Analytics' periods, or the Roadmap's zoom (Week / Month / Year; picking
/// the one already on brings its span back, as the web's does). Nothing on Goals.
struct BarSwitch: View {
    var compact = false
    @Environment(Router.self) private var router

    var body: some View {
        if router.tab == .analytics {
            SegmentedSwitch(label: "Period", options: Stats.Period.allCases.map { ($0, $0.label) },
                            selection: Binding(get: { router.period }, set: { router.period = $0; router.periodOffset = 0 }),
                            compact: compact)
                .accessibilityIdentifier("periodSwitch")
        } else if router.tab == .roadmap {
            SegmentedSwitch(label: "Zoom", options: Router.RoadmapScale.allCases.map { ($0, $0.label) },
                            selection: Binding(get: { router.roadmapScale }, set: { scale in
                                router.roadmapScale = scale
                                router.roadmapRequest = .zoom(scale, UUID())
                            }),
                            compact: compact,
                            reselect: { router.roadmapRequest = .zoom(router.roadmapScale, UUID()) })
                .accessibilityIdentifier("zoomSwitch")
        } else if router.tab.isPlanner {
            SegmentedSwitch(label: "View", options: Router.Tab.planner.map { ($0, $0.label) },
                            selection: Binding(get: { router.tab }, set: { router.show($0) }),
                            compact: compact)
                .accessibilityIdentifier("viewSwitch")
        }
    }
}

/// What the planner offers on the right: how much of the day on screen is done (Day), beside Focus; on Goals, New goal.
struct BarActions: View {
    let wide: Bool
    /// The day's count (a narrower iPad bar has it before the switch instead).
    var count = true
    /// The Focus button (iPad; iPhone keeps it at the bottom of the screen).
    var focus = true
    @Environment(Router.self) private var router

    @Environment(Preferences.self) private var prefs
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if router.tab.isPlanner {
            if count { BarCount() }
            if focus { FocusButton(wide: wide) }
        } else if router.tab == .analytics, AIOffer.shared.summary != false,
                  SummaryDock.shared.context != nil, sizeClass != .regular || !prefs.summaryOpen {
            // The AI summary: its button stands where the page's actions do; open, the sidebar takes its corner.
            SummaryToggle()
        } else if router.tab == .agent {
            AgentBarActions(wide: wide)
        } else if router.tab == .goals {
            NewGoalButton(wide: wide)
        }
    }
}

/// Goals: New goal (as N does), a plain outlined button like Focus; just the + where the bar is narrow. There once the
/// goals are read.
struct NewGoalButton: View {
    let wide: Bool
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals

    var body: some View {
        if goals.ready {
            let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
            Button {
                router.newGoalRequest = UUID()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: Icon.plus)
                        .font(.system(size: 14, weight: .medium))
                    if wide {
                        Text("New goal").font(.token(Tokens.Typography.footnote, weight: .medium))
                    }
                }
                .foregroundStyle(.ink)
                .padding(.leading, wide ? 10 : 0)
                .padding(.trailing, wide ? 12 : 0)
                .frame(width: wide ? nil : 32, height: 32)
                .background(.surface, in: shape)
                .overlay(shape.strokeBorder(.line2, lineWidth: 1))
                .tapArea()
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("New goal")
            .accessibilityShowsLargeContentViewer { Label("New goal", systemImage: Icon.plus) }
            .accessibilityIdentifier("goals.newGoal")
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
                .accessibilityIdentifier("bar.count")
        }
    }
}

/// Focus: one task at a time, on the day picked (a plain outlined button; just the sign on iPhone). Off when the day has
/// nothing left to do.
struct FocusButton: View {
    let wide: Bool
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store

    var body: some View {
        let hasOpen = store.tasks(on: router.selected).contains { !$0.done }
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        Button {
            router.startFocus(hasOpen: hasOpen)
        } label: {
            HStack(spacing: 6) {
                FocusGlyph(size: 15)
                if wide {
                    Text("Focus").font(.token(Tokens.Typography.footnote, weight: .medium))
                }
            }
            .foregroundStyle(.ink)
            .padding(.leading, wide ? 10 : 0)
            .padding(.trailing, wide ? 12 : 0)
            .frame(width: wide ? nil : 32, height: 32)
            .background(.surface, in: shape)
            .overlay(shape.strokeBorder(.line2, lineWidth: 1))
            .opacity(hasOpen ? 1 : 0.4)
            .tapArea()
        }
        .buttonStyle(PressableStyle())
        .disabled(!hasOpen)
        .accessibilityLabel("Focus")
        .accessibilityHint("One task at a time")
        .accessibilityShowsLargeContentViewer { Label("Focus", systemImage: Icon.focus) }
        .accessibilityIdentifier("focus")
    }
}

/// The account (iPhone, top right): a plain circle with the photo or the initials. It opens Settings, where the account
/// is.
struct AccountButton: View {
    let user: AppUser
    @Environment(Router.self) private var router

    var body: some View {
        Button {
            router.openSettings()
        } label: {
            Avatar(user: user, size: 32)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(user.name): account and settings")
        .accessibilityShowsLargeContentViewer { Label(user.name, systemImage: "person.crop.circle") }
        .accessibilityIdentifier("account")
    }
}

/// Shows or hides the sidebar (iPad); `[` does the same.
struct SidebarButton: View {
    /// In the sidebar's head (it hides it); otherwise in the bar (it brings it back).
    let hide: Bool
    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { prefs.sidebarHidden.toggle() }
        } label: {
            Image(systemName: Icon.sidebar)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(hide ? .ink3 : .ink2)
                .frame(width: hide ? 28 : 32, height: hide ? 28 : 32)
                .tapArea(hide ? 8 : 6)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(hide ? "Hide sidebar" : "Show sidebar")
        .accessibilityShowsLargeContentViewer { Label(hide ? "Hide sidebar" : "Show sidebar", systemImage: Icon.sidebar) }
        .accessibilityIdentifier(hide ? "sidebar.hide" : "sidebar.show")
    }
}

extension Router {
    /// The switch and D / W / M (`showView` on the web): a planner view, picking no task; Month shows the picked day's month.
    func show(_ view: Tab) {
        selectedTask = nil
        if view != .day { focus = false }
        if view == .month { month = selected.startOfMonth }
        tab = view
    }

    /// Tasks (sidebar, side panel): from another page, the planner view last on screen; from Tasks itself, today.
    func goHome(today: DayKey) {
        focus = false
        if page == .tasks {
            goToToday(today)
            show(.day)
        } else {
            open(.tasks)
        }
    }

    /// Focus, from the bar or `F`: on the day picked, when there's something left to do.
    func startFocus(hasOpen: Bool) {
        if tab != .day { show(.day) }
        if hasOpen { focus = true }
    }
}

extension EnvironmentValues {
    /// iPhone: the height of the bar's second row, which lies over the top of the page and scrolls away with it. A page
    /// leaves that much room at the top of what it scrolls (`pageTopMargin`). Zero on iPad.
    @Entry var pageTopInset: CGFloat = 0
}

extension View {
    /// On a page's scroll view or list: room at the top for the bar's second row (iPhone), plus `extra` of the page's own.
    func pageTopMargin(_ extra: CGFloat = 0) -> some View {
        modifier(PageTopMargin(extra: extra))
    }
}

private struct PageTopMargin: ViewModifier {
    let extra: CGFloat
    @Environment(\.pageTopInset) private var inset

    func body(content: Content) -> some View {
        content.contentMargins(.top, extra + inset, for: .scrollContent)
    }
}
