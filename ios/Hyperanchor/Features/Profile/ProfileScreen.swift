import SwiftUI

/// The person's own page, made of what the app's other pages are made of. Four of Analytics' cards, one under
/// another: who they are; the week they are having, its result and its bars, which opens into Analytics; what the AI has left
/// today, on Usage's bar; and the settings people change, with the way to all of them. Each opens by growing. What comes to the
/// profile later (contacts first) gets a card of its own.
struct ProfileScreen: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(\.pageTabsRoom) private var row
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var height: CGFloat = 0
    @State private var analytics = false
    @State private var tokens = false
    @Namespace private var zoom
    private let offer = AIOffer.shared

    var body: some View {
        let week = period(0), page = week.page(store)
        // On a small iPhone the cards are lower, and the last one is a flick away.
        let small = height > 0 && height - row < 700
        let (person, left, settings): (CGFloat, CGFloat, CGFloat) = (small ? 68 : 76, small ? 76 : 142, 4 * ProfileCard.row)
        // The week takes what the others leave of the page, within reason.
        let room = height - row - person - left - settings - 3 * 12 - 20
        // Larger text has each card as high as its words.
        let grown = typeSize > .xLarge
        ScrollView {
            VStack(spacing: 12) {
                Button { router.openSettings(.account, from: zoom) } label: { PersonCard(user: user).frame(minHeight: person).analyticsCard() }
                    .modifier(GoalZoomSource(id: Router.SettingsPage.account.zoom, namespace: zoom, radius: Card.radius))
                    .accessibilityIdentifier("profile.person")
                Button { openAnalytics() } label: {
                    WeekCard(page: page ?? week.blank, last: period(-1).page(store), known: page != nil, today: clock.today, open: openAnalytics)
                        .frame(height: grown ? nil : min(360, max(small ? 250 : 260, room)))
                        .analyticsCard()
                }
                .modifier(GoalZoomSource(id: "analytics", namespace: zoom, radius: Card.radius))
                .accessibilityIdentifier("profile.analytics")
                Button { tokens = true } label: { TokensCard(today: offer.usage?.today, small: small).frame(height: grown ? nil : left).analyticsCard() }
                    .modifier(GoalZoomSource(id: "tokens", namespace: zoom, radius: Card.radius))
                    .accessibilityIdentifier("profile.tokens")
                SettingsCard(zoom: zoom)
                    .analyticsCard()
                    .modifier(GoalZoomSource(id: Router.SettingsPage.settings.zoom, namespace: zoom, radius: Card.radius))
            }
            .buttonStyle(CardPress())
            .padding(.horizontal, TaskCard.margin)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .background { ListStart(list: .page(.analytics)) }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .task(id: week.range) {
            await store.load(week.range)
            await store.learn(Stats.analyticsRange(.year, offset: 0, today: week.today))
        }
        .task { await offer.refreshIfStale(model.session.backend) }
        .sheet(isPresented: $analytics) {
            AnalyticsSheet()
                .modifier(GoalZoomIn(id: "analytics", namespace: zoom, on: true))
        }
        .sheet(isPresented: $tokens) {
            TokensSheet()
                .modifier(GoalZoomIn(id: "tokens", namespace: zoom, on: true))
        }
    }

    private func period(_ offset: Int) -> AnalyticsPeriod {
        AnalyticsPeriod(account: model.analytics.account, period: .week, offset: offset, today: clock.today, weekStart: prefs.weekStart)
    }

    private func openAnalytics() {
        (router.period, router.periodDay) = (.week, nil)
        analytics = true
    }
}

/// A card that opens gives a little under the finger, as the goals' do.
private struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Card.shape)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.26, bounce: 0.3), value: configuration.isPressed)
    }
}

/// The sign that something opens, as at the end of Settings' rows.
private struct GoesOn: View {
    var body: some View {
        Image(systemName: Icon.next)
            .font(.icon(13))
            .foregroundStyle(.ink3)
            .accessibilityHidden(true)
    }
}

/// A line of a card: its words, and what stands at its end. At the largest text sizes its word of state goes under them, as in
/// Settings.
private struct ProfileRow<End: View>: View {
    let title: String
    /// It is the card's own name.
    var head = false
    /// "Connected".
    var state: String?
    @ViewBuilder let end: End
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let large = typeSize.isAccessibilitySize
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .type(Tokens.Typography.callout, weight: head ? .semibold : .regular)
                    .foregroundStyle(.ink)
                    .lineLimit(large ? 3 : 1)
                if large, let state { stated(state) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if !large, let state { stated(state) }
                end
            }
            .fixedSize()
        }
        .padding(.horizontal, ProfileCard.side)
        .padding(.vertical, large ? 7 : 0)
        .frame(minHeight: ProfileCard.row)
        .contentShape(Rectangle())
    }

    private func stated(_ state: String) -> some View {
        Text(state)
            .type(Tokens.Typography.callout)
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .contentTransition(.opacity)
    }
}

private enum ProfileCard {
    /// From a card's edge to its words, and how high a line of it is (as high as a task's).
    static let side = Card.side
    static let row: CGFloat = TaskCard.line
}

/// Who this is, as in Settings: the photo, the name and the email.
private struct PersonCard: View {
    let user: AppUser
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            Avatar(user: user, size: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(user.name)
                    .type(Tokens.Typography.headline, weight: .semibold)
                    .foregroundStyle(.ink)
                Text(user.email)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
            }
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            GoesOn()
        }
        .padding(.horizontal, ProfileCard.side)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Analytics at a glance: the week's result and its days. A finger that slides along the days has the number say each one's.
private struct WeekCard: View {
    let page: Stats.Page
    /// The week before; nil: there was none, or its tasks haven't come.
    let last: Stats.Page?
    /// Its tasks are here: until then there is no number.
    let known: Bool
    let today: DayKey
    let open: () -> Void
    @State private var day: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let versus = versus
        VStack(alignment: .leading, spacing: 0) {
            ProfileRow(title: tr("Analytics"), head: true) { GoesOn() }
            VStack(alignment: .leading, spacing: 0) {
                CardNumber(number: known ? number : nil, words: words)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let up = versus?.up {
                        TrendArrow()
                            .stroke(.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 12, height: 12)
                            .rotationEffect(.degrees(up ? 0 : 180))
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    }
                    Text(known ? versus?.text ?? " " : " ")
                        .type(Tokens.Typography.body)
                        .foregroundStyle(.ink2)
                        .contentTransition(.opacity)
                }
                .padding(.top, 4)
                SevenDays(days: days, picked: day, tap: { _ in open() }, slide: { point(at: $0) }, lift: { point(at: nil) })
                    .frame(height: typeSize > .xLarge ? 170 : nil)
                    .padding(.top, 10)
            }
            .padding(.horizontal, ProfileCard.side)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var days: [SevenDays.Day] {
        let top = Double(max(1, page.scale.top))
        return page.units.map { unit in
            let number = AnalyticsWords.number(unit, .week)
            return SevenDays.Day(bar: .init(done: Double(unit.tally.done) / top, open: Double(unit.tally.open + unit.tally.planned) / top,
                                            number: number?.done ?? "", rest: number?.all ?? ""),
                                 name: AnalyticsWords.axis(unit, .week, today: today).short, now: unit.when == .now)
        }
    }

    private var picked: Stats.Unit? { day.flatMap { page.units.indices.contains($0) ? page.units[$0] : nil } }

    private var number: Int { picked.map { $0.when == .ahead ? $0.tally.planned : $0.tally.done } ?? page.total.done }

    private var words: String {
        guard let unit = picked else { return trn(number, "task done this week", "tasks done this week") }
        let day = unit.start, away = day.days(since: today)
        if unit.when == .ahead {
            return away == 1
                ? trn(number, "task planned tomorrow", "tasks planned tomorrow")
                : trn(number, "task planned on {day}", "tasks planned on {day}", ["day": Dates.dayTo(day)])
        }
        if away == 0 { return trn(number, "task done today", "tasks done today") }
        if away == -1 { return trn(number, "task done yesterday", "tasks done yesterday") }
        // (Tuesday has a preposition of its own: «в среду», but «во вторник»; "w środę", but "we wtorek".)
        if day.dayOfWeek == 2 { return trn(number, "task done on Tuesday", "tasks done on Tuesday") }
        return trn(number, "task done on {day}", "tasks done on {day}", ["day": Dates.dayTo(day)])
    }

    /// Against the week before; a day, against the same one of that week. Today, still running, says what it has left.
    private var versus: (text: String, up: Bool?)? {
        guard let unit = picked, let day else { return AnalyticsWords.versus(page) }
        if unit.when == .now { return (unit.tally.open > 0 ? trn(unit.tally.open, "{n} still open", "{n} still open") : tr("Nothing left open"), nil) }
        guard unit.when == .past, let last, last.units.indices.contains(day), last.units[day].when != .before else { return nil }
        let more = unit.tally.done - last.units[day].tally.done, name = Dates.dayName(unit.start)
        if more == 0 { return (tr("The same as last {day}", ["day": name]), nil) }
        let n = num(abs(more))
        return (more > 0 ? tr("{n} more than last {day}", ["n": n, "day": name]) : tr("{n} fewer than last {day}", ["n": n, "day": name]), more > 0)
    }

    private func point(at new: Int?) {
        guard new != day, known else { return }
        if new != nil { Haptics.select() }
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) { day = new }
    }
}

/// What the AI has left today: the number, and how much of the day's that is.
private struct TokensCard: View {
    /// nil while nothing is known of it.
    let today: Usage.Today?
    /// The number stands at the end of the card's line.
    let small: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ProfileRow(title: tr("Tokens"), head: true, state: small ? today.map { tr("{n} left today", ["n": num($0.left)]) } ?? " " : nil) { GoesOn() }
            if !small {
                CardNumber(number: today?.left, words: tr("left today"))
                    .padding(.horizontal, ProfileCard.side)
            }
            Spacer(minLength: 10)
            ShareBar(share: today?.shareLeft ?? 0)
                .padding(.horizontal, ProfileCard.side)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The settings people change, each with its own control, as in Settings; the card's own line leads to all of them.
private struct SettingsCard: View {
    let zoom: Namespace.ID
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(Preferences.self) private var prefs
    @State private var connections = Connections()
    /// The AI question, asked when the AI features are turned on.
    @State private var asking = false
    private let consent = AIConsent.shared

    var body: some View {
        VStack(spacing: 0) {
            Button { router.openSettings(from: zoom) } label: { ProfileRow(title: tr("Settings"), head: true) { GoesOn() } }
                .accessibilityIdentifier("profile.settings")
            line
            // (On asks first, saying what goes where; off applies at once.)
            switched(tr("AI features"), id: "profile.ai", Binding(get: { consent.granted }, set: { on in
                if on { asking = true } else { consent.decline() }
            }))
            line
            Button { router.openSettings(.claude) } label: {
                ProfileRow(title: tr("Hyperanchor in AI chats"), state: connections.connected ? tr("Connected") : tr("Connect")) { GoesOn() }
            }
            .accessibilityIdentifier("profile.claude")
        }
        .buttonStyle(SettingsGoStyle(last: true))
        .clipShape(Card.shape)
        .aiQuestion(isPresented: $asking)
        .task { await connections.load(app.session) }
    }

    private var line: some View { RowLine() }

    private func switched(_ title: String, id: String, _ on: Binding<Bool>) -> some View {
        ProfileRow(title: title) {
            Toggle(isOn: on) { Text(title) }
                .appSwitch(label: false)
                // (iOS draws the switch 2 points past its own frame)
                .padding(.trailing, 2)
                .accessibilityIdentifier(id)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - All of Analytics

/// Behind the week's card: a week, a month or a year of it, chosen by its name and gone through with the arrows, as on Tasks.
private struct AnalyticsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let dock = SummaryDock.shared
    private let offer = AIOffer.shared
    @State private var width: CGFloat = 402

    var body: some View {
        let of = model.analytics
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PeriodRow()
                    AnalyticsBlocks(of: of, asked: of.page(store), width: width)
                        .padding(.top, 12)
                }
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(.surface)
            .navigationTitle(tr("Analytics"))
            .navigationBarTitleDisplayMode(.inline)
            // (what scrolls goes under the page's own color, not a gray band)
            .toolbarBackground(Color.surface, for: .navigationBar)
            .toolbar {
                if offer.summary != false {
                    if #available(iOS 26, *) {
                        // (It has glass of its own.)
                        ToolbarItem(placement: .topBarLeading) { SummaryToggle() }.sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarLeading) { SummaryToggle() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { CloseToolbarButton { dismiss() } }
            }
        }
        .tint(.ink)
        .sheetSurface(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: of.range) {
            await store.load(of.range)
            await store.learn(Stats.analyticsRange(.year, offset: 0, today: of.today))
        }
        .task(id: of.summaries.map(\.start)) {
            if offer.summary != false { await SummaryBook.shared.read(model.session.backend, account: of.account, of.summaries) }
        }
        .sheet(isPresented: Binding(get: { dock.place == .sheet && dock.asked }, set: { dock.asked = $0 })) { SummarySheet() }
        .onDisappear { dock.asked = false }
    }
}

/// Which kind of period, chosen from its name, and the way from one to the next: the row on top of Tasks.
private struct PeriodRow: View {
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock

    var body: some View {
        @Bindable var router = router
        let head = PageHead(analytics: router, today: clock.today, earliest: store.earliest(clock.today))
        HStack(spacing: 8) {
            PageName(title: head.title, menu: true) {
                Picker(tr("Period"), selection: $router.period) {
                    ForEach(Stats.Period.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            .accessibilityIdentifier("profile.period")
            .frame(maxWidth: .infinity, alignment: .leading)
            DateStepper(head: head) { way in router.step(way, today: clock.today, earliest: store.earliest(clock.today)) }
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// Analytics' own four blocks (`AnalyticsScreen`).
private struct AnalyticsBlocks: View {
    let of: AnalyticsPeriod
    let asked: Stats.Page?
    let width: CGFloat
    @Environment(Router.self) private var router
    @TextScale(relativeTo: .body) private var scale: CGFloat
    @State private var last: Stats.Page?

    var body: some View {
        let shown = asked ?? last ?? of.blank
        let blank = asked == nil && last == nil
        let measures = Measures(width: width, air: 0)
        PageColumn(gap: measures.gap, stacked: true, height: nil, scale: min(scale, 1.6)) {
            // (Its name stands over it already.)
            ResultCard(page: shown, name: of.name, blank: blank, named: false)
            DoneChart(page: shown, today: of.today, onOpen: { router.openMonth($0.start, today: of.today) },
                      onBack: { router.goToToday(of.today) }, blank: blank)
                .id(shown.period)
            EffortCard(total: shown.total)
            RhythmCard(page: shown, today: of.today, blank: blank)
        }
        .transaction(value: shown) { $0.animation = nil }
        .environment(\.measures, measures)
        .padding(.horizontal, measures.margin)
        .onChange(of: asked, initial: true) { _, page in if let page { last = page } }
    }
}
