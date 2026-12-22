import SwiftUI

/// Analytics (AnalyticsView.tsx), made to be read at a glance: the period's result, how it compares, and four plain
/// numbers; the chart; and under it the effort of the period beside the rhythm of the last sixteen weeks. Pointing at
/// anything in the three charts says what it holds, opening it goes there. The page's name, its dates, the period switch
/// and the arrows are in the bar above; so is the button of the AI summary, a sidebar on iPad (SummaryDock), a sheet on
/// iPhone.
struct AnalyticsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(Preferences.self) private var prefs
    private let offer = AIOffer.shared
    private let dock = SummaryDock.shared

    /// The summaries are read again as the panel opens: what couldn't be read before may be now.
    private struct Summaries: Hashable {
        let of: AnalyticsPeriod
        let open: Bool
        let offered: Bool
    }

    var body: some View {
        let of = model.analytics
        let backend = model.session.backend
        let summaries = Summaries(of: of, open: dock.open(prefs), offered: offer.summary != false)
        AnalyticsPage(of: of, asked: of.page(store))
            .refreshable {
                await store.load(of.range)
                await offer.refresh(backend)
                if summaries.offered { await SummaryBook.shared.read(backend, account: of.account, of.summaries, again: true) }
            }
            // The period's days; and behind them the whole year, so that the other periods are there when they are asked for.
            .task(id: of.range) {
                await store.load(of.range)
                await store.learn(Stats.analyticsRange(.year, offset: 0, today: of.today))
            }
            .task(id: summaries) {
                if summaries.offered { await SummaryBook.shared.read(backend, account: of.account, of.summaries) }
            }
            .task(id: of.today) { await offer.refresh(backend) }
            .sheet(isPresented: Binding(get: { dock.place == .sheet && dock.asked }, set: { dock.asked = $0 })) {
                SummarySheet()
            }
            .onDisappear { dock.asked = false }
    }
}

/// One page that changes, never a new one: another period's bars grow and shrink into their new heights. Until that
/// period's tasks have come, the last one stays (dimmed); at the very first, the page stands there with nothing on it.
private struct AnalyticsPage: View {
    let of: AnalyticsPeriod
    /// Nil until its tasks have come.
    let asked: Stats.Page?

    private struct Shown: Equatable {
        let page: Stats.Page
        let name: String
    }

    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.pageTopInset) private var inset
    @TextScale(relativeTo: .body) private var scale: CGFloat
    /// The work area: the page folds by its size.
    @State private var area = CGSize(width: 1024, height: 800)
    @State private var last: Shown?

    var body: some View {
        let here = asked.map { Shown(page: $0, name: of.name) }
        let shown = here ?? last ?? Shown(page: of.blank, name: of.name)
        let (blank, held) = (here == nil && last == nil, here == nil && last != nil)
        let wide = sizeClass == .regular
        let height = area.height - inset
        let measures = Measures(width: area.width, air: min(max(0, (height - 600) / 250), 1))
        ScrollView {
            PageColumn(gap: measures.gap, stacked: measures.stacked,
                       height: wide && !measures.stacked ? height - measures.top - measures.bottom : nil, scale: min(scale, 1.6)) {
                ResultCard(page: shown.page, name: shown.name, blank: blank)
                // (A week's bars turn into another week's, not into a year's.)
                DoneChart(page: shown.page, today: of.today, onOpen: open, onEmpty: plan, blank: blank)
                    .id(shown.page.period)
                EffortCard(total: shown.page.total)
                RhythmCard(page: shown.page, today: of.today, onOpen: router.open, blank: blank)
            }
            .frame(maxWidth: measures.phone ? nil : min(max(920, height * 1.08), 1180))
            .environment(\.measures, measures)
            .opacity(held ? 0.45 : 1)
            .animation(Motion.out(Tokens.Motion.fast).delay(held ? 0.16 : 0), value: held)
            .allowsHitTesting(here != nil)
            .accessibilityHidden(here == nil)
            .padding(.top, measures.top)
            .padding(.horizontal, measures.margin)
            .padding(.bottom, measures.bottom)
            .frame(maxWidth: .infinity)
            .lensContent(SummaryDock.shared.lens, enabled: wide)
        }
        .pageTopMargin()
        .scrollBounceBehavior(.basedOnSize)
        .background(.surface)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { area = $0 }
        .onChange(of: here, initial: true) { _, here in
            if let here { last = here }
        }
        // VoiceOver hears of another period as its numbers come.
        .onChange(of: here == nil ? nil : of) { _, now in
            guard now != nil else { return }
            let done = shown.page.total.done
            AccessibilityNotification.Announcement("\(shown.name): \(Stats.num(done)) \(AnalyticsWords.done(done))").post()
        }
    }

    /// A bar opened: its day; or, from a year, its month.
    private func open(_ unit: Stats.Unit) {
        if of.period == .year { router.openMonth(unit.start, today: of.today) } else { router.open(unit.start) }
    }

    /// The way on from an empty period: to where it gets planned; from one gone by, back to now.
    private func plan() {
        router.goToToday(of.today)
        if of.offset == 0 { router.tab = of.period == .week ? .week : .month }
    }
}
