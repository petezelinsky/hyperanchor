import SwiftUI

/// Analytics (AnalyticsView.tsx), the page the app still calls Progress: one screen, made to be read at a glance. First
/// the period's result, how it compares, and four plain numbers (pace, active days, effort, left open) in one block;
/// then the chart (a bar a day, a month for a year: done in ink, left open in gray, planned paler, the average dashed,
/// today named) and, under it, the effort of the period by size beside the rhythm of the last sixteen weeks, a star a
/// day. A bar says what it held and opens that day (that month, from a year). Black and white throughout.
///
/// The page's name, its dates, the period switch, the arrows and the button that opens the AI summary are in the bar
/// above. The summary is a sidebar on the right on the iPad (beside the page where there is room, over its right side
/// where there isn't) and a sheet on the iPhone, as the web's desktop and phone have it.
struct AnalyticsScreen: View {
    let user: AppUser

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lens = LensDriver()
    /// The work area: its width sets the layout; its height, the cards' height where they share the screen.
    @State private var area: CGSize = .zero
    @State private var headHeight: CGFloat = 0
    /// The periods whose tasks have come from the server (until then the page shows its shape).
    @State private var loaded: Set<String> = []
    private let offer = AIOffer.shared
    private let summaries = SummaryStore.shared

    /// The sidebar's width; beside the page once the work area is this wide (`DOCK_BESIDE`).
    private static let dockWidth: CGFloat = 380
    private static let dockBeside: CGFloat = 1100

    var body: some View {
        let today = clock.today
        let view = router.period
        let offset = router.periodOffset
        let firstDay = store.firstDay
        let page = Analytics.page(view, offset: offset, today: today, firstDay: firstDay, byDate: store.progressTasks(on:))
        let label = AnalyticsWords.label(page, today: today)
        let name = AnalyticsWords.name(page, offset: offset, today: today)
        let rangeKey = "\(view.rawValue) \(offset) \(today)"
        let ready = loaded.contains(rangeKey) || AnalyticsLoads.done.contains(rangeKey)
        let regular = sizeClass == .regular
        let ai = offer.summary ?? true
        let account = model.session.accountID ?? user.email
        let period = SummaryPeriod(rawValue: view.rawValue) ?? .week
        let key = summaries.key(account: account, period: period, start: page.start)
        let open = ai && summaries.open
        let beside = regular && open && area.width >= Self.dockBeside

        HStack(spacing: 0) {
            content(page, name: name, label: label, ready: ready, today: today, width: area.width - (beside ? Self.dockWidth : 0))
                .frame(maxWidth: .infinity)
            if beside {
                dock(page, name: name, label: label, ready: ready, key: key, today: today, firstDay: firstDay)
                    .frame(width: Self.dockWidth)
                    .overlay(alignment: .leading) { Rectangle().fill(.line).frame(width: 1) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            if regular && open && !beside {
                dock(page, name: name, label: label, ready: ready, key: key, today: today, firstDay: firstDay)
                    .frame(width: min(Self.dockWidth, area.width))
                    .elevation(Tokens.Shadow.float, cornerRadius: 0)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: open)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { area = $0 }
        .lensSurface(lens)
        .sheet(isPresented: Binding(get: { !regular && open }, set: { if !$0 { summaries.setOpen(false, regular: false) } })) {
            SummarySheet(input: summaryInput(view, offset: offset, today: today, firstDay: firstDay, label: label),
                         done: ready ? page.total.done : nil, name: name, key: key)
        }
        .onChange(of: mark(key), initial: true) { _, m in summaries.mark = m }
        .onAppear { summaries.restore(regular: regular) }
        .onDisappear { summaries.mark = .none }
        .task(id: rangeKey) {
            await store.load(Analytics.range(view, offset: offset, today: today))
            loaded.insert(rangeKey)
            AnalyticsLoads.done.insert(rangeKey)
        }
        .task(id: today) {
            // The first task can be further back: everything loaded reaches a year back.
            await store.load(today.adding(days: -365)...today)
        }
        .task(id: key) {
            guard ai else { return }
            await summaries.load(key, period: period, start: page.start, backend: model.session.backend)
        }
        .task(id: "\(rangeKey) \(account)") {
            // The summaries of the week, month and year around today and of the period before the one shown, asked for
            // at once: switching or stepping back finds them there.
            guard ai else { return }
            let before = Stats.bounds(view, offset: offset - 1, today: today).start
            let around: [(period: SummaryPeriod, start: DayKey)] = [
                (period: .week, start: today.startOfWeek), (period: .month, start: today.startOfMonth),
                (period: .year, start: DayKey(year: today.year, month: 1, day: 1)), (period: period, start: before),
            ]
            await summaries.preload(account: account, around, backend: model.session.backend)
        }
        .task { await offer.refreshIfStale(model.session.backend) }
    }

    /// What the bar's button shows for the period on screen.
    private func mark(_ key: String) -> SummaryStore.Mark {
        summaries.writing.contains(key) ? .writing : summaries.known[key]?.current != nil ? .written : .none
    }

    // MARK: The page

    private func content(_ page: Analytics.Page, name: String, label: String, ready: Bool, today: DayKey, width: CGFloat) -> some View {
        var layout = AnalyticsLayout(width: width, large: typeSize.isAccessibilitySize)
        let empty = page.total.done == 0 && page.total.open == 0 && page.total.planned == 0
        // On a large screen the page is one screen: the chart and the two cards share what the block of numbers
        // leaves (never smaller than a floor); elsewhere they are the chart's own height.
        let window = width + (sizeClass == .regular && !prefs.sidebarHidden ? 248 : 0)
        if layout.twoAcross {
            let share = (area.height - layout.top - layout.bottom - headHeight - 2 * layout.gap) / 2
            layout.cardHeight = window >= 1024 ? max(220, share) : 330
        }
        return ScrollView {
            VStack(spacing: layout.gap) {
                AnalyticsHead(page: page, name: name, layout: layout)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
                DoneChart(page: page, today: today, label: label, empty: empty, layout: layout, fill: layout.cardHeight != nil,
                          open: { openBar($0, today: today) }, plan: { plan(page.view, today: today) }, back: { router.periodOffset = 0 })
                    .frame(height: layout.cardHeight)
                if layout.twoAcross {
                    HStack(alignment: .top, spacing: layout.gap) {
                        EffortCard(total: page.total, current: page.current, layout: layout, fill: true)
                        RhythmCard(weeks: page.rhythm, today: today, layout: layout, fill: true)
                    }
                    .frame(height: layout.cardHeight)
                } else {
                    EffortCard(total: page.total, current: page.current, layout: layout, fill: false)
                    RhythmCard(weeks: page.rhythm, today: today, layout: layout, fill: false)
                }
            }
            // Until the period's tasks have come, the page shows its shape.
            .redacted(reason: ready ? [] : .placeholder)
            .allowsHitTesting(ready)
            .frame(maxWidth: 920)
            .padding(.horizontal, layout.margin)
            .padding(.top, layout.top)
            .padding(.bottom, layout.bottom)
            .frame(maxWidth: .infinity)
            // Another period arrives as one page, softly.
            .id("\(page.view.rawValue) \(page.start)")
            .transition(.opacity.animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)))
            .lensContent(lens)
        }
        .background(.surface)
        .refreshable { await reload(page, today: today) }
        .accessibilityIdentifier("analytics")
    }

    // MARK: The AI summary

    private func dock(_ page: Analytics.Page, name: String, label: String, ready: Bool, key: String, today: DayKey, firstDay: DayKey?) -> some View {
        SummaryPanel(input: summaryInput(page.view, offset: router.periodOffset, today: today, firstDay: firstDay, label: label),
                     done: ready ? page.total.done : nil, name: name, key: key, phone: false, lens: lens,
                     close: { summaries.setOpen(false, regular: true) })
    }

    private func summaryInput(_ view: Stats.Period, offset: Int, today: DayKey, firstDay: DayKey?, label: String) -> SummaryInput {
        AnalyticsWords.summaryInput(view, offset: offset, today: today, firstDay: firstDay, label: label, byDate: store.progressTasks(on:))
    }

    // MARK: Where the page leads

    /// A bar: a day opens in Day; a month (from a year) opens here.
    private func openBar(_ u: Analytics.Unit, today: DayKey) {
        if router.period == .year {
            router.period = .month
            router.periodOffset = min(0, (u.start.year - today.year) * 12 + (u.start.month - today.month))
        } else {
            router.open(u.start)
        }
    }

    /// Goes to where this period gets planned (Week, or Month for a month or a year).
    private func plan(_ view: Stats.Period, today: DayKey) {
        router.goToToday(today)
        router.tab = view == .week ? .week : .month
    }

    private func reload(_ page: Analytics.Page, today: DayKey) async {
        await store.load(Analytics.range(page.view, offset: router.periodOffset, today: today))
        await offer.refresh(model.session.backend)
    }
}

/// The iPhone's sheet: the summary, with the ring of liquid glass playing over the sheet itself.
private struct SummarySheet: View {
    let input: SummaryInput
    let done: Int?
    let name: String
    let key: String
    @State private var lens = LensDriver()

    var body: some View {
        SummaryPanel(input: input, done: done, name: name, key: key, phone: true, lens: lens,
                     close: { SummaryStore.shared.setOpen(false, regular: false) })
            .lensSurface(lens)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(.canvas)
            .presentationCornerRadius(24)
    }
}

/// The periods whose tasks have come once already in this run: coming back to one shows it at once.
@MainActor
enum AnalyticsLoads {
    static var done: Set<String> = []
}

extension TaskStore {
    /// The earliest day with a task, of everything loaded (it reaches a year back): Analytics starts counting there.
    var firstDay: DayKey? {
        index.lazy.filter { !$0.value.isEmpty }.map(\.key).min()
    }

    /// A day's tasks in the person's own order, as the web hands them to Analytics.
    func progressTasks(on day: DayKey) -> [TaskItem] {
        let list = tasks(on: day)
        return list.contains { $0.position != nil } ? TaskSorting.sorted(list, by: .manual) : list
    }
}
