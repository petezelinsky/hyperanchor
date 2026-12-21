import SwiftUI

/// Analytics (AnalyticsView.tsx), on a white page: first the period's result, how it compares, and
/// four plain numbers in one block; then the chart, a bar a day (a month, for a year); under it the effort of the
/// period by size, and the rhythm of the last sixteen weeks, a star a day. Pointing at a bar, a column or a star says
/// what it held in its card's heading (`Pointed`); a bar's name there, or a second tap on the bar, opens that day (that
/// month, from a year). Another period arrives as one page, softly, the one before gone at once; while a period with
/// nothing on this device is on its way from the server, the page shows its shape.
///
/// As on the web, the blocks fold by the width of the work area, and a window the size of a computer's (1024 × 700
/// points and more: the iPad on its side) shows it all on one screen, the chart taking what the rest leaves; elsewhere
/// the page scrolls and the chart keeps a height of its own. The page's name, its dates, the period switch and the
/// arrows are in the bar above; so is the button that opens the AI summary (a sidebar on the right on iPad, a sheet on
/// iPhone: SummaryPanel), about the period on screen, which the page publishes to it.
struct AnalyticsScreen: View {
    let user: AppUser

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(AppModel.self) private var model
    @Environment(\.pageTopInset) private var topInset
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The work area: its width (the page folds by it) and its height inside the bars.
    @State private var area: CGSize = .zero
    /// The window's size: a computer's (1024 × 700 and more) shows the page on one screen.
    @State private var window: CGSize = .zero
    /// The ranges loaded since the page came: until then, a period with nothing on this device shows its shape.
    @State private var fetched: Set<String> = []
    /// The AI on offer and today's tokens left: one figure for the whole app.
    private let offer = AIOffer.shared
    private let dock = SummaryDock.shared

    var body: some View {
        let today = clock.today
        let period = router.period
        let offset = router.periodOffset
        let page = Stats.analytics(period, offset: offset, today: today, firstDay: store.firstDay, byDate: store.tasks(on:))
        let range = Stats.analyticsRange(period, offset: offset, today: today)
        let account = model.session.accountID ?? user.email
        let room = area.width
        let phone = room <= Fold.phone
        let oneScreen = window.width >= 1024 && window.height >= 700
        let tight = oneScreen && window.height <= 820
        let gap: CGFloat = phone || tight ? 12 : 14
        let top: CGFloat = phone ? 12 : tight ? 14 : 20
        let bottom: CGFloat = phone ? 28 : tight ? 16 : 24
        let height = oneScreen ? max(0, area.height - topInset - top - bottom) : nil
        let ready = fetched.contains("\(range)") || hasTasks(in: range)
        let summary = offer.summary ?? true

        ScrollView {
            Group {
                if ready {
                    // Another period is another page (the web's `key`): the one before goes at once, and this one
                    // arrives whole, its bars growing and its stars coming out again. Nothing of the two is mixed.
                    column(page, offset: offset, today: today, gap: gap, height: height,
                           plotHeight: oneScreen ? nil : phone ? 190 : 220, tight: tight)
                        .id("\(period.rawValue):\(offset)")
                        .transition(.identity)
                        .modifier(PageIn(key: "\(period.rawValue):\(offset)"))
                } else {
                    PageShape(gap: gap, height: height, plotHeight: oneScreen ? nil : phone ? 190 : 220)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: phone ? nil : 920)
            .padding(.horizontal, phone ? 12 : 24)
            .padding(.top, top)
            .padding(.bottom, bottom)
            .frame(maxWidth: .infinity)
            .environment(\.analyticsWidth, room)
            // iPad: the summary's ring rolls over the work area this page fills, and scrolling the page ends it.
            .modifier(LensContentIf(driver: dock.lens, enabled: sizeClass == .regular))
        }
        .pageTopMargin()
        .scrollBounceBehavior(.basedOnSize)
        .background(.surface)
        // The scroll view's own frame is the work area: the bars and the home indicator it reaches under (its safe
        // area's insets) are already outside it.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { area = $0 }
        .background(WindowSizeReader { window = $0 })
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: ready)
        // The period on screen, for the AI summary (the button in the bar, the sidebar, the sheet).
        .onChange(of: "\(account) \(period.rawValue) \(offset) \(today) \(ready ? page.total.done : -1) \(summary)", initial: true) {
            publish(page, offset: offset, today: today, account: account, done: ready ? page.total.done : nil, summary: summary)
        }
        .onDisappear {
            dock.context = nil
            dock.sheet = false
        }
        // iPhone: the summary in a sheet from the bottom.
        .sheet(isPresented: Binding(get: { dock.sheet }, set: { dock.sheet = $0 })) {
            SummarySheet()
        }
        .refreshable {
            await store.load(range)
            await offer.refresh(model.session.backend)
            await SummaryBook.shared.load(model.session.backend, account: account, period: period, start: page.start)
        }
        // The period, the one before it (to compare) and the sixteen weeks of its rhythm.
        .task(id: "\(range)") {
            await store.load(range)
            fetched.insert("\(range)")
        }
        // Analytics starts counting on the person's first day, which it finds in the year before today.
        .task(id: today) {
            await store.load(today.adding(days: -365)...today)
        }
        .task(id: "\(account) \(today)") {
            await offer.refresh(model.session.backend)
        }
        // The summaries of the week, month and year around today, and of the period before the one shown, asked for at
        // once: switching or stepping back finds them there.
        .task(id: "\(account) \(today) \(period.rawValue) \(offset) \(summary)") {
            guard summary else { return }
            let before = Stats.bounds(period, offset: offset - 1, today: today).start
            await SummaryBook.shared.preload(model.session.backend, account: account,
                                             periods: Stats.Period.allCases.map { ($0, Stats.start(of: $0, today)) } + [(period, before)])
        }
    }

    // MARK: The page

    /// Tells the summary which period is on screen (nothing, when the server doesn't offer it).
    private func publish(_ page: Stats.Page, offset: Int, today: DayKey, account: String, done: Int?, summary: Bool) {
        guard summary else {
            dock.context = nil
            dock.sheet = false
            return
        }
        let period = page.period
        let firstDay = store.firstDay
        let store = store
        dock.context = SummaryContext(
            period: period, start: page.start, current: page.current, done: done,
            name: AnalyticsWords.name(page, offset: offset, today: today), label: AnalyticsWords.label(page, today: today),
            account: account
        ) {
            Stats.summaryInput(period, offset: offset, today: today, firstDay: firstDay, byDate: store.progressTasks(on:))
        }
    }

    private func column(_ page: Stats.Page, offset: Int, today: DayKey, gap: CGFloat, height: CGFloat?,
                        plotHeight: CGFloat?, tight: Bool) -> some View {
        let period = page.period
        let label = AnalyticsWords.label(page, today: today)
        return PageColumn(spacing: gap, height: height) {
            ResultCard(page: page, name: AnalyticsWords.name(page, offset: offset, today: today), tight: tight)
            DoneChart(page: page, today: today, label: label, plotHeight: plotHeight, tight: tight) { unit in
                open(unit, period: period, today: today)
            } onEmpty: {
                if page.current {
                    // Where this period gets planned: the week, or the month.
                    router.select(today)
                    router.tab = period == .week ? .week : .month
                } else {
                    router.periodOffset = 0
                }
            }
            .layoutValue(key: FillsColumn.self, value: true)
            LowerRow(spacing: 14, side: area.width > Fold.lower) {
                EffortCard(total: page.total, current: page.current, tight: tight)
                RhythmCard(weeks: page.rhythm, today: today, tight: tight)
            }
        }
    }

    /// A bar opened: its day in Day, or — from a year — its month.
    private func open(_ unit: Stats.Unit, period: Stats.Period, today: DayKey) {
        if period == .year {
            router.period = .month
            router.periodOffset = (unit.start.year - today.year) * 12 + (unit.start.month - today.month)
        } else {
            router.open(unit.start)
        }
    }

    /// Whether this device knows of any task in `range` (then the page shows at once, while the server is asked).
    private func hasTasks(in range: ClosedRange<DayKey>) -> Bool {
        stride(from: range.lowerBound.ordinal, through: range.upperBound.ordinal, by: 1)
            .contains { !store.tasks(on: DayKey(ordinal: $0)).isEmpty }
    }
}

/// Another period arrives as one page: in from 6 points lower, fading in (with Reduce Motion, only the fade).
private struct PageIn: ViewModifier {
    let key: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Arrival {
        var opacity: Double = 1
        var lift: CGFloat = 0
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Arrival(), trigger: key) { view, value in
            view.opacity(value.opacity).offset(y: value.lift)
        } keyframes: { _ in
            let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: reduceMotion ? Tokens.Motion.reduced : Tokens.Motion.base, timingCurve: curve)
            }
            KeyframeTrack(\.lift) {
                MoveKeyframe(reduceMotion ? 0 : 6)
                LinearKeyframe(0, duration: reduceMotion ? Tokens.Motion.reduced : Tokens.Motion.base, timingCurve: curve)
            }
        }
    }
}

/// The page before its tasks have come (`Shape` in AnalyticsView.tsx): its blocks' shape, with a soft band of light
/// passing over it.
private struct PageShape: View {
    let gap: CGFloat
    let height: CGFloat?
    let plotHeight: CGFloat?
    @Environment(\.analyticsWidth) private var room

    private var phone: Bool { room <= Fold.phone }

    var body: some View {
        PageColumn(spacing: gap, height: height) {
            VStack(alignment: .leading, spacing: 0) {
                Skeleton().frame(width: 72, height: 11).padding(.top, 4)
                Skeleton(radius: 10).frame(width: 150, height: 44).padding(.top, 14)
                Skeleton().frame(width: 210, height: 11).padding(.top, 14)
            }
            .padding(.horizontal, room <= Fold.phone ? 18 : 24)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .analyticsCard()
            VStack(alignment: .leading, spacing: 0) {
                // The chart's heading, on the other cards' edge: its title and, on a phone, its legend under it.
                VStack(alignment: .leading, spacing: 9) {
                    Skeleton().frame(width: 110, height: 13)
                    if phone { Skeleton().frame(width: 150, height: 10) }
                }
                .padding(.top, 5)
                .padding(.leading, phone ? 8 : 4)
                // A few bars.
                GeometryReader { geo in
                    let heights: [CGFloat] = [46, 72, 38, 88, 60, 30, 52]
                    let inner = geo.size.width * 0.94
                    let gap = inner * 0.08
                    let bar = (inner - gap * CGFloat(heights.count - 1)) / CGFloat(heights.count)
                    HStack(alignment: .bottom, spacing: gap) {
                        ForEach(Array(heights.enumerated()), id: \.offset) { i, h in
                            Skeleton(radius: 7, delay: Double(i) * 0.06)
                                .frame(width: bar, height: geo.size.height * h / 100)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                }
                .frame(height: plotHeight)
                .frame(minHeight: plotHeight == nil ? 90 : nil, maxHeight: plotHeight == nil ? .infinity : nil)
                .padding(.top, phone ? 25 : 24)
                .padding(.leading, room <= Fold.phone ? 30 : 38)
                .padding(.trailing, room <= Fold.phone ? 40 : 50)
                .padding(.bottom, room <= Fold.phone ? 30 : 34)
            }
            .padding(.leading, room <= Fold.phone ? 10 : 20)
            .padding(.trailing, room <= Fold.phone ? 14 : 24)
            .padding(.top, room <= Fold.phone ? 16 : 18)
            .padding(.bottom, room <= Fold.phone ? 10 : 14)
            .frame(maxWidth: .infinity, maxHeight: plotHeight == nil ? .infinity : nil, alignment: .topLeading)
            .analyticsCard()
            .layoutValue(key: FillsColumn.self, value: true)
            LowerRow(spacing: 14, side: room > Fold.lower) {
                ForEach([0.62, 0.58], id: \.self) { share in
                    VStack(alignment: .leading, spacing: 0) {
                        Skeleton().frame(width: 64, height: 13).padding(.top, 5)
                        GeometryReader { geo in Skeleton().frame(width: geo.size.width * share, height: 11) }
                            .frame(height: 11)
                            .padding(.top, 11)
                    }
                    .padding(.horizontal, room <= Fold.phone ? 18 : 24)
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity, minHeight: 229, alignment: .topLeading)
                    .analyticsCard()
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Effort and Rhythm: side by side, 1.3 to 1, where the page is wider than 720 points and Rhythm keeps the room for its
/// stars; one under the other where it doesn't.
private struct LowerRow: Layout {
    var spacing: CGFloat
    /// The page is wide enough for the two side by side.
    var side: Bool

    private func widths(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat]? {
        guard side, subviews.count == 2 else { return nil }
        let rhythm = ((width - spacing) / 2.3).rounded(.down)
        guard rhythm >= subviews[1].sizeThatFits(.unspecified).width else { return nil }
        return [width - spacing - rhythm, rhythm]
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
        return list.contains { $0.position != nil } ? TaskSorting.inOrder(list) : list
    }
}

/// The page's scroll reports to the lens only where the lens plays over it (iPad).
private struct LensContentIf: ViewModifier {
    let driver: LensDriver
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled { content.lensContent(driver) } else { content }
    }
}
