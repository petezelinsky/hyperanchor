import SwiftUI

/// Analytics (RdAnalytics in the redesign): how the week, month or year on screen went, on a white page. First the AI
/// summary; then the result in one block — the tasks done, one comparison and four plain numbers; then a bar a day (a
/// month for a year); under it the effort of what got done, by size, and the rhythm of the last 16 weeks. On the iPad
/// it all fits one screen, the chart taking whatever height the rest leaves; on the iPhone the same blocks stack and
/// the page scrolls. The page's name, its dates, the period switch and the arrows are in the bar above.
struct AnalyticsScreen: View {
    let user: AppUser

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(AppModel.self) private var model
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.pageTopInset) private var topInset
    @State private var lens = LensDriver()
    /// The page's height, inside the bars.
    @State private var viewport: CGFloat = 0
    /// The AI on offer and today's tokens left: one figure for the whole app.
    private let offer = AIOffer.shared

    private var gap: CGFloat { narrow ? 12 : 14 }
    private var top: CGFloat { narrow ? 12 : 20 }
    private static let bottom: CGFloat = 24

    var body: some View {
        let today = clock.today
        let period = router.period
        let offset = router.periodOffset
        // Counted from the person's first day with a task (of everything loaded: it reaches a year back).
        let joined = store.firstDay ?? today
        let page = Stats.Page(period: period, offset: offset, ledger: Stats.Ledger(today: today, joined: joined, tasks: store.tasks(on:)))
        let account = model.session.accountID ?? user.email
        let rhythm = Self.rhythmRange(page)

        ScrollView {
            // iPad: one screen, as tall as the page; iPhone: as tall as the blocks.
            PageColumn(spacing: gap, height: narrow ? nil : max(0, viewport - topInset - top - Self.bottom)) {
                if offer.summary ?? true {
                    SummaryRow(period: page.period, start: page.start, current: page.current, done: page.tally.done,
                               invitation: page.invitation, account: account, lens: lens) {
                        Stats.summaryInput(period, offset: offset, today: today, firstDay: store.firstDay, byDate: store.progressTasks(on:))
                    }
                }
                ResultCard(page: page)
                DoneChart(chart: page.chart, plotHeight: narrow ? 180 : nil)
                    // Another period's bars grow in again.
                    .id("\(page.period.rawValue) \(page.start)")
                    .layoutValue(key: FillsColumn.self, value: true)
                LowerRow(spacing: gap) {
                    EffortCard(levels: page.levels, note: page.effortNote)
                    RhythmCard(rhythm: page.rhythm, cell: narrow ? nil : 14)
                }
            }
            .frame(maxWidth: narrow ? nil : 920)
            .padding(.horizontal, narrow ? 16 : 24)
            .padding(.top, top)
            .padding(.bottom, Self.bottom)
            .frame(maxWidth: .infinity)
            .lensContent(lens)
        }
        .pageTopMargin()
        .scrollBounceBehavior(.basedOnSize)
        .background(.surface)
        .lensSurface(lens)
        .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: { viewport = $0 }
        .refreshable {
            await store.load(Stats.range(period, offset: offset, today: today))
            await offer.refresh(model.session.backend)
            await SummaryBook.shared.load(model.session.backend, account: account, period: period, start: page.start)
        }
        // The period and the one before it (for the comparison).
        .task(id: "\(period.rawValue) \(offset) \(today)") {
            await store.load(Stats.range(period, offset: offset, today: today))
        }
        // Rhythm's sixteen weeks.
        .task(id: rhythm) { await store.load(rhythm) }
        .task(id: today) {
            // The person's first day can be further back: everything from a year ago.
            await store.load(today.adding(days: -365)...today)
        }
        .task(id: "\(account) \(today)") {
            let backend = model.session.backend
            await offer.refresh(backend)
            // Today's week, month and year: their summaries are there when the switch goes to them.
            await SummaryBook.shared.preload(backend, account: account, periods: [Stats.Period.week, .month, .year].map { ($0, Stats.start(of: $0, today)) })
        }
    }

    /// The days Rhythm shows: sixteen weeks up to the end of the period, or today.
    private static func rhythmRange(_ page: Stats.Page) -> ClosedRange<DayKey> {
        let last = min(page.end, page.today)
        return last.startOfWeek.adding(days: -7 * 15)...last
    }
}

/// Effort and Rhythm: side by side, 1.3 to 1 (Rhythm never narrower than its squares), where Effort keeps room for its
/// six columns; one under the other where it doesn't.
private struct LowerRow: Layout {
    var spacing: CGFloat
    /// The least width Effort takes beside Rhythm.
    var effortLeast: CGFloat = 380

    private func widths(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat]? {
        guard subviews.count == 2 else { return nil }
        let need = subviews[1].sizeThatFits(.unspecified).width
        let rhythm = max(need, ((width - spacing) / 2.3).rounded(.down))
        let effort = width - spacing - rhythm
        return effort >= effortLeast ? [effort, rhythm] : nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 920
        if let w = widths(width, subviews) {
            let h = zip(subviews, w).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
            return CGSize(width: width, height: h)
        }
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: h.reduce(0, +) + spacing * CGFloat(max(0, h.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        if let w = widths(bounds.width, subviews) {
            var x = bounds.minX
            for (view, width) in zip(subviews, w) {
                view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
                x += width + spacing
            }
            return
        }
        var y = bounds.minY
        for view in subviews {
            let h = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h + spacing
        }
    }
}

extension TaskStore {
    /// The earliest day with a task, of everything loaded (it reaches a year back): Analytics starts counting there.
    var firstDay: DayKey? {
        index.lazy.filter { !$0.value.isEmpty }.map(\.key).min()
    }

    /// A day's tasks in the person's own order, as the web hands them to the summary.
    func progressTasks(on day: DayKey) -> [TaskItem] {
        let list = tasks(on: day)
        return list.contains { $0.position != nil } ? TaskSorting.sorted(list, by: .manual) : list
    }
}
