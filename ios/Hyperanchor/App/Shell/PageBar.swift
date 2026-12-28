import SwiftUI

// iPhone: one row on top of every page, 56 points and no more. At its left the page's name, in one
// size on all of them, and nothing under it. Where the page can be looked at another way the name opens its views (Day,
// Week, Month), and under them Search; on Goals there are two names, theirs and their Roadmap's (`GoalsNames`). At the right what there is to do here: the days
// to go through on Tasks; a new goal on Goals.

/// What the row says of Tasks. The name says in words when it is ("Today", "Next week"), and the capsule beside it the
/// dates: neither says what the other one has.
@MainActor
struct PageHead {
    var title: String
    var dates: String?
    var nav: BarModel.Nav?

    init(router: Router, today: DayKey, earliest: @autoclosure () -> DayKey? = nil) {
        nav = BarModel(router: router, today: today, earliest: earliest()).nav
        switch router.tab {
        case .day:
            let day = router.selected, relative = Dates.relative(day, today: today)
            title = relative ?? Dates.dayName(day)
            // (The name has the weekday already.)
            dates = relative != nil ? Dates.medium(day) : Dates.short(day) + Dates.otherYear(day, today: today)
        case .week:
            let start = router.selected.startOfWeek
            title = switch start.days(since: today.startOfWeek) / 7 {
            case 0: tr("This week")
            case 1: tr("Next week|name")
            case -1: tr("Last week|name")
            case let n: n > 0 ? trn(n, "In {n} week", "In {n} weeks") : trn(-n, "{n} week ago", "{n} weeks ago")
            }
            dates = Dates.shortRange(start, start.adding(days: 6), thisYear: start.adding(days: 6).year)
        case .month:
            let month = router.month
            title = switch (month.year - today.year) * 12 + month.month - today.month {
            case 0: tr("This month")
            case 1: tr("Next month|name")
            case -1: tr("Last month|name")
            case let n: n > 0 ? trn(n, "In {n} month", "In {n} months") : trn(-n, "{n} month ago", "{n} months ago")
            }
            let short = Dates.monthsShort[month.month - 1]
            dates = month.year == today.year ? Dates.months[month.month - 1] : "\(short.prefix(1).uppercased())\(short.dropFirst()) \(month.year)"
        case .goals, .roadmap, .agent, .analytics:
            title = router.tab == .roadmap ? router.tab.label : router.page.phoneLabel
        }
    }

    /// The same for Analytics, which has a page of its own behind its card on Profile.
    init(analytics router: Router, today: DayKey, earliest: @autoclosure () -> DayKey?) {
        nav = BarModel(router: router, today: today, earliest: earliest()).nav
        let offset = router.periodOffset(today), words = AnalyticsWords.period(router.period, offset: offset, today: today)
        title = if offset >= -1 { words.name } else {
            switch router.period {
            case .week: trn(-offset, "{n} week ago", "{n} weeks ago")
            case .month: trn(-offset, "{n} month ago", "{n} months ago")
            case .year: trn(-offset, "{n} year ago", "{n} years ago")
            }
        }
        dates = words.short
    }
}

/// The row itself.
struct PageBar: View {
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let head = PageHead(router: router, today: clock.today)
        HStack(spacing: 8) {
            name(head)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions(head)
        }
        // (The name's first letter stands a little in from the cards' edge, as round as that is.)
        .padding(.leading, 4)
        .frame(height: 44)
    }

    @ViewBuilder
    private func name(_ head: PageHead) -> some View {
        switch router.tab {
        case .day, .week, .month:
            PageName(title: head.title, says: said, menu: true) {
                Picker(tr("View"), selection: Binding(get: { router.tab }, set: { if $0 != router.tab { router.show($0, today: clock.today) } })) {
                    ForEach(Router.Tab.planner, id: \.self) { Text($0.label).tag($0) }
                }
                Section { Button(tr("Search"), systemImage: "magnifyingglass") { router.showSearch = true } }
            }
        case .goals, .roadmap:
            GoalsNames().saying(said)
        case .agent, .analytics:
            PageName(title: head.title, says: said, menu: false) { EmptyView() }
        }
    }

    /// Saving, or what keeps it from being done.
    private var said: String? { SyncStatus.words(store, goals) }

    @ViewBuilder
    private func actions(_ head: PageHead) -> some View {
        switch router.tab {
        case .day, .week, .month:
            if let back = head.nav?.back {
                ReturnButton(label: back) {
                    animated(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { router.goToToday(clock.today) }
                }
                .transition(.asymmetric(insertion: reduceMotion ? .opacity.animation(Motion.reduced)
                                            : .opacity.combined(with: .scale(scale: 0.96)).animation(Motion.out(Tokens.Motion.fast)),
                                        removal: .opacity.animation(Motion.exit)))
            }
            DateStepper(head: head, onPick: router.tab == .month ? nil : { router.showDayPicker = true }) { way in
                router.selectedTask = nil
                router.step(way, today: clock.today, earliest: nil)
            }
        case .goals, .roadmap:
            NewGoalButton(wide: false)
        case .agent:
            RulesButton()
        case .analytics:
            EmptyView()
        }
    }
}

// MARK: - The name

extension View {
    /// The type of every page's name.
    func pageName() -> some View {
        font(.system(size: 24, weight: .semibold))
            .tracking(-0.5)
            .lineLimit(1)
    }

    /// What there is to say about saving, small under the name; there is no line for it otherwise.
    fileprivate func saying(_ words: String?) -> some View {
        // (The name makes room for it.)
        offset(y: words == nil ? 0 : -7)
            .overlay(alignment: .bottomLeading) {
                if let words {
                    Text(words).font(.system(size: 12)).foregroundStyle(.ink3).fixedSize().offset(y: 1).transition(.opacity)
                }
            }
            .animation(Motion.settle, value: words == nil)
    }
}

/// A page's name in the row; with `menu`, a sign beside it that it opens its views.
struct PageName<Views: View>: View {
    let title: String
    var says: String?
    var menu = false
    @ViewBuilder let views: () -> Views

    var body: some View {
        if menu {
            // (The menu lies over the name and isn't made of it: iOS keeps a menu's own label as wide as it was until the menu has gone, and
            // a longer name would stand there cut off.)
            words
                .overlay {
                    Menu {
                        views()
                    } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuOrder(.fixed)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("page.name")
                }
        } else {
            words
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("page.name")
        }
    }

    private var words: some View {
        HStack(spacing: 6) {
            Text(title)
                .pageName()
                .foregroundStyle(.ink)
                // (Other languages' names are longer, and the way back and the dates keep their room.)
                .minimumScaleFactor(0.5)
                .accessibilityHidden(menu)
            if menu {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.ink3)
                    .offset(y: 1.5)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 44)
        .saying(says)
        // Another day is named at once: two names never show through each other on the way.
        .transaction(value: title) { $0.animation = nil }
    }
}

// MARK: - The days

/// The days, weeks, months or periods to go through: the arrows with the dates between them, in one glass capsule. It is as
/// wide whatever the dates are, so that an arrow stays under the finger. A tap on the dates opens the month to pick a day.
struct DateStepper: View {
    let head: PageHead
    var onPick: (() -> Void)?
    let onStep: (Int) -> Void
    @Environment(\.windowWidth) private var width

    var body: some View {
        if let nav = head.nav, let dates = head.dates {
            let small = width < 390
            HStack(spacing: 0) {
                arrow(Icon.previous, nav.prev, off: nav.prevDisabled, small: small) { onStep(-1) }
                Button {
                    onPick?()
                } label: {
                    Text(dates)
                        .font(.system(size: 15, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: small ? 86 : 92, height: 44)
                        .contentShape(Rectangle())
                        .transaction(value: dates) { $0.animation = nil }
                }
                .buttonStyle(GlassPressStyle())
                .allowsHitTesting(onPick != nil)
                .accessibilityHint(onPick == nil ? "" : tr("Pick a day"))
                .accessibilityIdentifier("bar.dates")
                arrow(Icon.next, nav.next, off: nav.nextDisabled, small: small) { onStep(1) }
            }
            .glassSurface(Capsule())
            .fixedSize()
        }
    }

    private func arrow(_ symbol: String, _ label: String, off: Bool, small: Bool, _ act: @escaping () -> Void) -> some View {
        Button {
            Haptics.select()
            act()
        } label: {
            Image(systemName: symbol)
                .font(.icon(15))
                .foregroundStyle(off ? .off : .ink)
                .frame(width: small ? 34 : 38, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressStyle())
        .disabled(off)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }
}

/// What the agent was told to keep to, a tap away.
struct RulesButton: View {
    @Environment(Planner.self) private var agent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = agent.showsRules, count = agent.rules.count
        // (Before the first plan there is nothing to keep it to.)
        if open || (agent.about != nil && (agent.met || count > 0 || agent.about!.tasks >= AgentPage.little)) {
            Button {
                Haptics.select()
                animated(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
                    if !open { agent.settle() }
                    agent.showsRules.toggle()
                }
            } label: {
                Text(open ? tr("Done|button") : tr("Rules"))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.ink)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(GlassPressStyle())
            .glassSurface(Capsule())
            .fixedSize()
            .disabled(agent.working)
            .accessibilityHint(open ? "" : tr("What every plan keeps to"))
            .accessibilityIdentifier("agent.rules")
        }
    }
}

extension EnvironmentValues {
    /// The window's width, for what has to be a little narrower on the smallest iPhones.
    @Entry var windowWidth: CGFloat = 402
}

extension SyncStatus {
    /// What it says, in words, where it has no place of its own.
    @MainActor
    static func words(_ store: TaskStore, _ goals: GoalStore) -> String? {
        let n = store.pendingCount + goals.pendingCount
        switch store.trouble ?? goals.trouble {
        case .offline?: return n > 0 ? "\(tr("Offline")), \(tr("{n} waiting", ["n": num(n)]))" : tr("Offline")
        case .error?: return n > 0 ? tr("{n} waiting", ["n": num(n)]) : nil
        default: return nil
        }
    }
}
