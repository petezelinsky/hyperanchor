import SwiftUI

/// What the panel says: a goal ahead of you or reached, or (iPad) a week behind you.
struct RoadmapOpened: Equatable {
    struct Day: Hashable, Identifiable {
        var n: Int
        var tasks: [TaskItem]
        var id: Int { n }
    }

    enum What: Hashable {
        case goal(RoadmapWorld.Ahead, place: Int, of: Int)
        case reached(RoadmapWorld.Reached)
        case week(RoadmapCast.Week, days: [Day])
    }

    /// One page of the panel: a goal has another once it is reached.
    struct Page: Hashable {
        var id: RoadmapMap.Open
        var reached: Bool
    }

    var id: RoadmapMap.Open
    var what: What
    /// Today.
    var now: Int
    /// What was tapped on the map: the list opens at it.
    var at: String?
    /// There is one after it, further along the road, and one before it.
    var after: Bool
    var before: Bool

    var page: Page {
        if case .reached = what { Page(id: id, reached: true) } else { Page(id: id, reached: false) }
    }

    var goal: Goal? {
        switch what {
        case .goal(let g, _, _): g.goal
        case .reached(let r): r.goal
        case .week: nil
        }
    }

    var title: String {
        if case .week(let week, _) = what { return RoadmapWords.weekWords(week.first, now: now) }
        return goal?.title ?? ""
    }

    /// How far up the road it stands, among those like it: the goals reached are behind you, the latest of them the nearest.
    var stands: Int {
        switch what {
        case .goal(_, let place, _): 100_000 + place
        case .reached(let r): r.n
        case .week(let week, _): week.first
        }
    }

    /// The small line over the title: which of the goals it is; a week's days, unless they are its name already.
    var over: String {
        switch what {
        case .goal(_, let place, let all): return tr("Goal {i} of {n}", ["i": num(place), "n": num(all)])
        case .reached: return tr("Goal reached")
        case .week(let week, _):
            let days = RoadmapWords.weekDays(week.first, now: now)
            return days == title ? tr("Week") : days
        }
    }
}

/// Everything about the goal that was tapped, a goal reached, or a week behind you (Panel.tsx): in a sheet under the map on
/// iPhone, at its right side on iPad. A goal is planned right here, without leaving the map: the next step first, then what
/// was left behind, what is in the way, the steps after it; a new one is always one line away, at the foot.
struct RoadmapPanel: View {
    let map: RoadmapMap
    let act: RoadmapActions
    /// There is room for what the goal is about too: beside the map, or in a sheet pulled up.
    let tall: Bool
    /// What it stands on.
    let surface: Color
    /// How far the line for a new step stands over its foot.
    let foot: CGFloat
    let onEdit: (Goal) -> Void

    /// How high its bar is in a sheet.
    static let bar: CGFloat = 80

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What it said last: it goes on saying it while it goes away.
    @State private var last: RoadmapOpened?
    /// Up the road (1) or back down it (-1) to the one it shows now: that one comes from there.
    @State private var way = 0.0
    /// The title has gone under the bar, which says it then.
    @State private var under = false

    var body: some View {
        let now = map.opened ?? last
        // (Under a route the sheet keeps low: this bar and the line for a new step are all of it.)
        let route = act.phone && map.routed, low = route && map.lift == .low
        VStack(spacing: 0) {
            if let now {
                RoadmapPanelBar(now: now, map: map, phone: act.phone, under: under && !low, onEdit: onEdit)
                    // (With the sheet kept low the line for a new step is right under it: what fades there is the page.)
                    .zIndex(1)
                ZStack {
                    RoadmapPanelPage(now: now, map: map, act: act, tall: tall, route: route, under: $under)
                        .id(now.id)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: reduceMotion ? 0 : -14 * way)).animation(Motion.out(0.3)),
                            removal: .opacity.animation(.easeIn(duration: 0.1))))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .outOfReach(low)
                // (One line for all of them, always in its place: only the goal it writes for changes.)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if case .goal(let g, _, _) = now.what {
                        RoadmapWriter(goal: g.id, now: now.now, map: map, act: act, surface: surface, foot: foot)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .outOfReach(low)
                            .overlay {
                                // (With the sheet kept low the line leaves it to be written in: see `RoadmapMap.riding`.)
                                if low {
                                    Button { map.write() } label: { Color.clear.contentShape(Rectangle()) }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(tr("Add a step"))
                                        .accessibilityIdentifier("roadmap.write.open")
                                }
                            }
                            .modifier(RoadmapDayPicker(isPresented: Bindable(map).picking,
                                                       day: map.picking ? map.drafts[g.id].map { DayKey(ordinal: max($0.day, now.now)) } : nil,
                                                       today: act.today, phone: act.phone) { map.picked = $0.ordinal })
                            .transition(.line)
                    }
                }
            }
        }
        .animation(Motion.choose(Motion.out(0.3), reduceMotion: reduceMotion), value: now?.page)
        .onChange(of: map.opened, initial: true) { was, now in
            guard let now else { return }
            if was?.id != now.id {
                under = false
                way = was.map { now.stands > $0.stands ? 1 : -1 } ?? 0
            }
            last = now
        }
        .environment(\.panelSurface, surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("roadmap.panel")
    }
}

// MARK: - The bar

/// Always there: which goal it is, on to the next one up the road or back to the one before, the goal's own sheet, and the way
/// out. Once the title has scrolled away under it, it says the title.
private struct RoadmapPanelBar: View {
    let now: RoadmapOpened
    let map: RoadmapMap
    let phone: Bool
    let under: Bool
    let onEdit: (Goal) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var week: Bool { if case .week = now.what { true } else { false } }
    /// A phone's route: the bar says where it goes and how far that is; the sheet keeps low, and this is all of it then.
    private var way: RoadmapWorld.Ahead? {
        if phone, map.routed, case .goal(let g, _, _) = now.what { g } else { nil }
    }

    var body: some View {
        // (Kept low under a route: what a navigator says at its foot, and the way out.)
        let low = way != nil && map.lift == .low
        HStack(spacing: 8) {
            if let way {
                ZStack(alignment: .leading) {
                    if low {
                        RoadmapArrival(g: way, now: now.now, title: now.title) { map.lifted(.half) }
                            .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.fast)))
                    } else {
                        route(way)
                            .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.fast)))
                    }
                }
            } else {
                which
                HStack(spacing: 0) {
                    step(-1, "chevron.down", week ? tr("Previous week") : tr("Previous goal"), on: now.before)
                    step(1, "chevron.up", week ? tr("Next week") : tr("Next goal"), on: now.after)
                }
                .glassSurface(Capsule())
            }
            if let goal = now.goal, !low {
                GlassIconButton(symbol: "pencil", label: tr("Edit goal"), size: 44) { onEdit(goal) }
                    .accessibilityIdentifier("roadmap.panel.edit")
                    .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.fast)))
            }
            SheetCloseButton(label: way == nil ? tr("Close") : tr("End route")) { map.close() }
                .accessibilityIdentifier("roadmap.panel.close")
        }
        // (Low, it has only the field under it: it keeps to the words in that.)
        .padding(.leading, low ? PanelLine.side + FieldRound.words : PanelLine.words)
        .padding(.trailing, PanelLine.side)
        // (Under the sheet's handle, with air over it as at its sides.)
        .padding(.top, phone ? 16 : 0)
        .frame(height: phone ? RoadmapPanel.bar : 60)
        .hairline(.bottom, color: under ? .line : .clear)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: under)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// Where the route goes, and how far it is: when, in how many days, with how many steps to go. A tap brings the sheet
    /// half way up, or sends it back down.
    private func route(_ g: RoadmapWorld.Ahead) -> some View {
        let facts = Self.facts(g, now: now.now)
        return Button {
            Haptics.select()
            map.lifted(map.lift == .low ? .half : .low)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(now.title)
                    .type(Tokens.Typography.headline, weight: .semibold)
                    .foregroundStyle(.ink)
                ViewThatFits(in: .horizontal) {
                    ForEach(facts, id: \.self) { Text($0).fixedSize() }
                    Text(facts.last ?? "")
                }
                .type(Tokens.Typography.footnote)
                .monospacedDigit()
                .foregroundStyle(.ink3)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityLabel(now.title)
        .accessibilityValue(facts.first ?? "")
        .accessibilityHint(map.lift == .low ? tr("Shows the steps") : tr("Hides the steps"))
        .accessibilityIdentifier("roadmap.panel.title")
    }

    /// The same said shorter and shorter, for the room there is: "Apr 30, 127 days, 2 steps to go".
    static func facts(_ g: RoadmapWorld.Ahead, now: Int) -> [String] {
        let far = RoadmapWords.farOf(g, now: now).text, left = g.ahead.count + g.missed.count
        // (With no date either, `far` says already that nothing is planned.)
        let steps = left > 0 ? trn(left, "{n} step to go", "{n} steps to go") : g.due == nil ? "" : tr("Nothing planned")
        // (Its day says itself where it is today, or gone by.)
        let date = g.due.map { $0 > now } == false ? "" : RoadmapWords.dateOf(g, now: now)
        var out: [String] = []
        for line in [Phrase.of(date, far, steps), Phrase.of(far, steps), far.isEmpty ? steps : far] where !line.isEmpty && !out.contains(line) { out.append(line) }
        return out
    }

    /// Which goal it is; once the title has scrolled away under the bar, the title.
    private var which: some View {
        ZStack(alignment: .leading) {
            Text(now.over)
                .type(Tokens.Typography.footnote)
                .monospacedDigit()
                .minimumScaleFactor(0.8)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(now.stands)))
                // (Only the number rolls: other words come in their place.)
                .id(now.page.reached)
                .transition(.opacity)
                .foregroundStyle(.ink3)
                .opacity(under ? 0 : 1)
                .offset(y: under && !reduceMotion ? -8 : 0)
            Text(now.title)
                .type(Tokens.Typography.callout, weight: .semibold)
                .foregroundStyle(.ink)
                .opacity(under ? 1 : 0)
                .offset(y: under || reduceMotion ? 0 : 8)
                .accessibilityHidden(true)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Up and down, as the road goes: the goals further along are higher up on it.
    private func step(_ way: Int, _ symbol: String, _ label: String, on: Bool) -> some View {
        Button {
            Haptics.select()
            map.step(way)
        } label: {
            Image(systemName: symbol)
                .font(.icon(15))
                .foregroundStyle(on ? .ink : .off)
                .frame(width: 42, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressStyle())
        .disabled(!on)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
        .accessibilityIdentifier(way > 0 ? "roadmap.panel.next" : "roadmap.panel.previous")
    }
}

/// At a route's foot, as a navigator says it: when you are there, in how many days, and how many steps that is. The numbers
/// roll as a step gets done. A tap brings the sheet half way up.
private struct RoadmapArrival: View {
    let g: RoadmapWorld.Ahead
    let now: Int
    let title: String
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Fact: Identifiable {
        var id: Int
        var value: String
        var words: String
        var number: Int
    }

    private var facts: [Fact] {
        let left = g.ahead.count + g.missed.count
        var out: [Fact] = []
        if let due = g.due {
            let date = g.goal.dueKind == .month ? String(Dates.months[DayKey(ordinal: due).month - 1].prefix(3)) + (abs(due - now) > 330 ? " \(DayKey(ordinal: due).year)" : "")
                : RoadmapWords.dateOf(g, now: now)
            out.append(Fact(id: 0, value: date, words: tr("arrival"), number: due))
            if due > now { out.append(Fact(id: 1, value: GoalWords.number(due - now), words: trn(due - now, "day", "days"), number: due - now)) }
            if due < now { out.append(Fact(id: 1, value: GoalWords.number(now - due), words: trn(now - due, "day late", "days late"), number: due - now)) }
        }
        out.append(Fact(id: 2, value: GoalWords.number(left), words: trn(left, "step", "steps"), number: left))
        return out
    }

    var body: some View {
        Button {
            Haptics.select()
            open()
        } label: {
            HStack(spacing: 0) {
                ForEach(facts) { fact in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(fact.value)
                            .font(.system(size: 26))
                            .tracking(-0.52)
                            .monospacedDigit()
                            .foregroundStyle(.ink)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(fact.number)))
                        Text(fact.words)
                            .type(Tokens.Typography.footnote)
                            .foregroundStyle(.ink3)
                            .contentTransition(.opacity)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .animation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion), value: facts.map(\.number))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityLabel(title)
        .accessibilityValue(RoadmapPanelBar.facts(g, now: now).first ?? "")
        .accessibilityHint(tr("Shows the steps"))
        .accessibilityIdentifier("roadmap.panel.title")
    }
}

// MARK: - Under the bar

private struct RoadmapPanelPage: View {
    let now: RoadmapOpened
    let map: RoadmapMap
    let act: RoadmapActions
    let tall: Bool
    /// A phone's route: the bar says the goal's name, always.
    let route: Bool
    @Binding var under: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The line that is open: the one tapped on the map, then whichever is tapped here.
    @State private var open: String?
    @AccessibilityFocusState private var titled: Bool

    init(now: RoadmapOpened, map: RoadmapMap, act: RoadmapActions, tall: Bool, route: Bool, under: Binding<Bool>) {
        self.now = now
        self.map = map
        self.act = act
        self.tall = tall
        self.route = route
        _under = under
        _open = State(initialValue: now.at)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                        .padding(.leading, PanelLine.words)
                        .padding(.trailing, PanelLine.side)
                        .id(Self.start)
                    list { bring($0, proxy) }
                        .padding(.horizontal, PanelLine.side)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 28)
            }
            .coordinateSpace(.named("panel"))
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: now.at, initial: true) { was, at in
                if was != at { open = at }
                show(at, proxy)
            }
            .onChange(of: open) { _, open in
                if let open, open != now.at { bring(open, proxy) }
            }
            // (Kept low again, the sheet shows nothing of the list: the next time it comes up, that is at its start.)
            .task(id: route && map.lift == .low) {
                guard route, map.lift == .low else { return }
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { proxy.scrollTo(Self.start, anchor: .top) }
            }
        }
        // iPad: VoiceOver goes along into the panel (a sheet takes it along by itself).
        .task {
            guard !act.phone, !map.writing else { return }
            try? await Task.sleep(for: .milliseconds(300))
            titled = true
        }
    }

    /// Where the page begins.
    private static let start = "start"

    /// The list opens at what was tapped, unless that is in sight anyway: the next step is right at its top.
    private func show(_ key: String?, _ proxy: ScrollViewProxy) {
        guard let key else { return }
        if case .goal(let g, _, _) = now.what, g.ahead.first?.key == key { return }
        Task {
            // (Once its line is there, and open.)
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo(key, anchor: UnitPoint(x: 0.5, y: 0.25)) }
        }
    }

    /// What was just opened here is in sight, all of it: the list goes no further than it has to for that.
    private func bring(_ key: String, _ proxy: ScrollViewProxy) {
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo(key) }
        }
    }

    // MARK: What it is

    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            if route {
                // (The bar has a line under it once anything has gone under it.)
                Color.clear
                    .frame(height: 0)
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .named("panel")).maxY < -4 } action: { under = $0 }
            } else {
                Text(now.title)
                    .type(Tokens.Typography.title2, weight: .semibold)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titled)
                    .accessibilityIdentifier("roadmap.panel.title")
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .named("panel")).maxY < 6 } action: { under = $0 }
            }
            switch now.what {
            case .goal(let g, _, _):
                VStack(alignment: .leading, spacing: 0) {
                    RoadmapGoalHead(g: g, now: now.now, act: act)
                    if tall { note(g.goal.notes) }
                    RoadmapGoalEnd(g: g, now: now.now, act: act)
                }
                .transition(.line)
            case .reached(let r):
                VStack(alignment: .leading, spacing: 0) {
                    sum([tr("Reached {date}", ["date": RoadmapWords.shortDay(r.n, now: now.now)]), RoadmapCast.reachedFacts(r)])
                    note(r.goal.notes)
                }
                .transition(.line)
            case .week(let week, _):
                sum(week.tasks.isEmpty ? [tr("Nothing done")] : [
                    trn(week.tasks.count, "{n} task done", "{n} tasks done"),
                    week.steps > 0 ? trn(week.steps, "{n} step toward goals", "{n} steps toward goals") : "",
                ])
            }
        }
        .padding(.top, 2)
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: tall)
    }

    private func sum(_ parts: [String]) -> some View {
        Text(Phrase.of(parts))
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
            .padding(.top, 6)
    }

    @ViewBuilder
    private func note(_ text: String) -> some View {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            Text(text)
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .lineLimit(3)
                .padding(.top, 12)
                .transition(.opacity)
        }
    }

    // MARK: What is on it

    @ViewBuilder
    private func list(_ bring: @escaping (String) -> Void) -> some View {
        switch now.what {
        case .goal(let g, _, _):
            RoadmapGoalList(g: g, now: now.now, at: now.at, open: $open, map: map, act: act, bring: bring).transition(.line)
        case .reached(let r):
            RoadmapReachedList(done: r.done, now: now.now, open: $open, map: map, act: act).transition(.line)
        case .week(let week, let days):
            RoadmapWeekList(week: week, days: days, now: now.now, open: $open, map: map, act: act)
        }
    }
}

// MARK: - A goal's head

/// When it is due and how far that is; how much of it is done, and when it is likely to be reached.
private struct RoadmapGoalHead: View {
    let g: RoadmapWorld.Ahead
    let now: Int
    let act: RoadmapActions

    private var due: String { g.due == nil ? tr("No date") : GoalWords.dueLong(GoalMath.Due(of: g.goal), today: act.today) }
    /// The same on its button. Where a language needs more words for it than have room beside how much is done, in a few
    /// letters: "~ 2027".
    private var dueShort: String { due.count > 22 ? GoalWords.dueShort(GoalMath.Due(of: g.goal), today: act.today) : due }
    private var total: Int { g.count + g.ahead.count + g.missed.count }

    /// How much of it is done, and across from that, when it is due; a tap there changes the day.
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if total > 0 {
                ShareBar(share: Double(g.count) / Double(total))
                    .padding(.leading, PanelLine.side - PanelLine.words)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            }
            HStack(spacing: 12) {
                let done = Text(GoalWords.number(g.count)).fontWeight(.semibold).foregroundStyle(.ink)
                let words = total > 0 ? Text(trn(total, "{done} of {n} step done", "{done} of {n} steps done"), placing: ["done": done]) : Text(tr("No steps yet"))
                let likely = RoadmapWords.forecast(g, now: now)
                ViewThatFits(in: .horizontal) {
                    if let likely { Text("\(words), \(Phrase.inner(likely))").fixedSize() }
                    VStack(alignment: .leading, spacing: 1) {
                        words
                        if let likely { Text(likely) }
                    }
                }
                .type(Tokens.Typography.footnote)
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                RoadmapDayButton(day: g.goal.due, today: act.today, phone: act.phone) { act.change(g.goal, due: $0) } label: {
                    Label { Text(dueShort) } icon: { LineGlyph(.calendar, size: 15, line: Icon.line(15)) }
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .fixedSize()
                .accessibilityLabel(tr("Change the date: {date}", ["date": due]))
                .accessibilityIdentifier("roadmap.panel.due")
            }
        }
    }

}

/// Once there is nothing left to do, or its date has come: it is reached, or it needs another date.
private struct RoadmapGoalEnd: View {
    let g: RoadmapWorld.Ahead
    let now: Int
    let act: RoadmapActions

    var body: some View {
        let passed = g.due.map { $0 < now } ?? false
        let come = passed || g.due == now
        if come || (g.count > 0 && g.ahead.isEmpty && g.missed.isEmpty) {
            RoadmapWrap(spacing: 8) {
                Group {
                    if come {
                        Button(tr("Mark as reached|button")) { act.reach(g.goal) }.buttonStyle(PrimaryButtonStyle(fill: false))
                    } else {
                        Button(tr("Mark as reached|button")) { act.reach(g.goal) }.buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                }
                .accessibilityIdentifier("roadmap.panel.reached")
                if passed {
                    RoadmapDayButton(day: nil, today: act.today, phone: act.phone) { act.change(g.goal, due: $0) } label: { Text(tr("Change the date")) }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
            // (Where the cards under it stand, as every capsule.)
            .padding(.leading, PanelLine.side - PanelLine.words)
            .padding(.top, 14)
        }
    }
}

// MARK: - Lists

/// How the lines of a list come, go and make room for each other.
private struct PanelMotion<Print: Equatable>: ViewModifier {
    let print: Print
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(Motion.choose(Motion.out(0.32), reduceMotion: reduceMotion), value: print)
    }
}

private extension AnyTransition {
    /// What goes is gone before the lines under it take its place; what comes is there once there is room for it.
    static var line: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.08)), removal: .opacity.animation(.easeOut(duration: 0.1)))
    }
}

/// The next step first, then what was left behind, what is in the way, the steps after it, the days with nothing planned; and
/// what is done, behind one line.
private struct RoadmapGoalList: View {
    let g: RoadmapWorld.Ahead
    let now: Int
    let at: String?
    @Binding var open: String?
    let map: RoadmapMap
    let act: RoadmapActions
    /// Has a line in sight that was just opened.
    let bring: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The steps done are open.
    @State private var done: Bool
    /// Of what is in the way the one that is open: the one tapped on the map, else the nearest (`.some(nil)`: it was closed).
    @State private var snag: String??
    /// So many of the steps done show.
    @State private var most = 6

    init(g: RoadmapWorld.Ahead, now: Int, at: String?, open: Binding<String?>, map: RoadmapMap, act: RoadmapActions, bring: @escaping (String) -> Void) {
        self.g = g
        self.now = now
        self.at = at
        _open = open
        self.map = map
        self.act = act
        self.bring = bring
        _done = State(initialValue: g.done.contains { $0.key == at })
        _snag = State(initialValue: g.hurdles.contains { $0.id == at } ? .some(at) : nil)
    }

    private struct Print: Equatable {
        var ahead, missed, snags, ideas, done: [String]
        var snag: String?
        var gap: Int?
        var plan: PlanStore.Plan?
    }

    var body: some View {
        let next = g.ahead.first, later = g.ahead.dropFirst()
        let past = Array(g.done.reversed())
        let shown = done ? Array(past.prefix(max(most, (past.firstIndex { $0.key == at } ?? -1) + 1))) : []
        // (A closed line each, as everything else here, until one is asked about.)
        let opened = snag ?? nil
        VStack(alignment: .leading, spacing: 0) {
            if let next {
                RoadmapPart(name: tr("Next step"))
                row(next)
            } else {
                gap.transition(.line)
            }
            if !g.missed.isEmpty {
                RoadmapPart(name: tr("Left behind")) {
                    // (Each has its own way there; this one is for all of them.)
                    if g.missed.count > 1 {
                        DayMoveButton(label: tr("All to today")) { act.move(g.missed.compactMap(\.task), to: act.today) }
                            .accessibilityIdentifier("roadmap.panel.moveToToday")
                    }
                }
                .transition(.line)
                ForEach(g.missed, id: \.key) { row($0) }
            }
            if !g.hurdles.isEmpty {
                RoadmapPart(name: tr("In the way")).transition(.line)
                ForEach(g.hurdles) { h in
                    RoadmapSnagRow(hurdle: h, goal: g.goal, now: now, open: opened == h.id, onOpen: {
                        withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { snag = .some(opened == h.id ? nil : h.id) }
                        if opened != h.id { bring(h.id) }
                    }, act: act)
                    .id(h.id)
                    .transition(.line)
                }
            }
            if !later.isEmpty {
                RoadmapPart(name: tr("Then")).transition(.line)
                ForEach(later, id: \.key) { row($0) }
            }
            if next != nil { gap.transition(.line) }
            if !past.isEmpty {
                fold(past)
                if done {
                    PanelShelf {
                        ForEach(shown, id: \.key) { s in row(s, shelf: PanelShelf<EmptyView>.place(s.key, first: shown.first?.key, last: shown.last?.key)) }
                    }
                    if shown.count < past.count { RoadmapMore(n: past.count - shown.count) { most = past.count } }
                }
            }
        }
        .modifier(PanelMotion(print: Print(
            ahead: g.ahead.map(\.key), missed: g.missed.map(\.key), snags: g.hurdles.map { $0.id + ($0.fix == nil ? "" : "+") }, ideas: g.ideas.map(\.key),
            done: shown.map(\.key), snag: opened, gap: g.empty.first?.from, plan: act.app.plans?.plan(g.id, today: act.today))))
        .onChange(of: at) { _, at in
            if g.done.contains(where: { $0.key == at }) { done = true }
            snag = g.hurdles.contains { $0.id == at } ? .some(at) : nil
        }
        .onChange(of: map.added) { _, step in if let step { bring(step) } }
        // (What Claude suggests comes with its answers in sight, also in half a sheet.)
        .onChange(of: g.ideas.first?.key) { _, first in if first != nil { bring(RoadmapGap.ideas) } }
    }

    private var gap: some View { RoadmapGap(g: g, now: now, act: act) }

    private func row(_ s: RoadmapWorld.Step, shelf: ShelfPlace? = nil) -> some View {
        RoadmapStepRow(step: s, now: now, shelf: shelf, open: $open, map: map, act: act)
            .id(s.key)
            .transition(.line)
    }

    private func fold(_ past: [RoadmapWorld.Step]) -> some View {
        WordCapsule(word: tr("Done"), count: g.count, on: done, sign: { GroupSign(fold: .done) }) {
            withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) { done.toggle() }
            // (The first few of them: enough to see what is there, and the line that folds them away again.)
            if done, let few = past.prefix(4).last { bring(few.key) }
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .accessibilityLabel(tr("Done, {n}", ["n": num(g.count)]))
        .accessibilityValue(done ? tr("Expanded") : tr("Collapsed"))
        .accessibilityIdentifier("roadmap.panel.done")
    }
}

/// What is done, on the gray shelf, as on Tasks.
private struct PanelShelf<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 0) { rows }.padding(.vertical, TaskCard.shelf)
    }
}

extension PanelShelf where Rows == EmptyView {
    /// A line's place on it.
    static func place(_ key: String, first: String?, last: String?) -> ShelfPlace? {
        .init(first: key == first, last: key == last)
    }
}

/// The steps there are more of.
private struct RoadmapMore: View {
    let n: Int
    let action: () -> Void

    var body: some View {
        Button(tr("Show {n} more", ["n": num(n)]), action: action)
            .buttonStyle(SecondaryButtonStyle(compact: true))
            .padding(.top, 4)
    }
}

/// The days with nothing planned, and Claude's steps for them: asked for, on offer, taken or waved away.
private struct RoadmapGap: View {
    /// Where the list goes to for them.
    static let ideas = "ideas"

    let g: RoadmapWorld.Ahead
    let now: Int
    let act: RoadmapActions
    /// "Plan next steps" pressed before the person allowed the AI: the question comes first.
    @State private var asking = false

    var body: some View {
        let plan = act.app.plans?.plan(g.id, today: act.today)
        Group {
            if !g.ideas.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    RoadmapPart(name: tr("AI suggests"))
                    ForEach(g.ideas, id: \.key) { RoadmapIdeaRow(step: $0, now: now) }
                    RoadmapWrap(spacing: 8) {
                        Button(trn(g.ideas.count, "Add {n} step", "Add {n} steps")) { act.take(g) }
                            .buttonStyle(PrimaryButtonStyle(fill: false))
                            .accessibilityIdentifier("roadmap.panel.take")
                        Button(tr("Not now")) { act.drop(g) }
                            .buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                }
                .id(Self.ideas)
            } else if !g.empty.isEmpty, let words = RoadmapWords.planWords(g, now: now) {
                gap(words, plan)
                    .padding(.horizontal, PanelLine.words - PanelLine.side)
                    .padding(.top, 20)
            }
        }
        .aiQuestion(isPresented: $asking, feature: "Plan with AI") { act.plan(g) }
    }

    private func gap(_ words: String, _ plan: PlanStore.Plan?) -> some View {
        let thinking = plan == .think
        let (problem, spent): (String?, Bool) = if case .problem(let why, let spent)? = plan { (why, spent != nil) } else { (nil, false) }
        // (With no date there is no rush: only when the next weeks are open is there something to plan.)
        let can = AIOffer.shared.voice == true && !spent && RoadmapWords.stretchToPlan(g, now: now) != nil
        return VStack(alignment: .leading, spacing: 8) {
            Text(thinking ? tr("Looking at your weeks…") : problem.map { tr($0) } ?? words)
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .contentTransition(.opacity)
            if can {
                Group {
                    let label = Label { Text(problem == nil ? tr("Plan next steps") : tr("Try again")) } icon: { SparkMark(breathing: thinking).frame(width: 14, height: 14) }
                    if g.ahead.isEmpty {
                        Button { ask() } label: { label }.buttonStyle(PrimaryButtonStyle(fill: false))
                    } else {
                        Button { ask() } label: { label }.buttonStyle(SecondaryButtonStyle(compact: true))
                    }
                }
                .disabled(thinking)
                .accessibilityIdentifier("roadmap.panel.plan")
                // (Capsules stand where the cards do, their words under the others.)
                .padding(.leading, PanelLine.side - PanelLine.words)
            }
        }
        .onChange(of: thinking) { _, on in
            if on { AccessibilityNotification.Announcement(tr("Looking at your weeks…")).post() }
        }
    }

    private func ask() {
        if AIConsent.shared.granted { act.plan(g) } else { asking = true }
    }
}

/// What got done for a goal reached, the latest first.
private struct RoadmapReachedList: View {
    let done: [RoadmapWorld.Step]
    let now: Int
    @Binding var open: String?
    let map: RoadmapMap
    let act: RoadmapActions
    @State private var all = false

    var body: some View {
        let list = Array(done.reversed()), shown = all ? list : Array(list.prefix(20))
        if list.isEmpty {
            RoadmapNone(words: tr("No steps were tied to it."))
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                RoadmapPart(name: tr("Done"))
                PanelShelf {
                    ForEach(shown, id: \.key) { s in
                        RoadmapStepRow(step: s, now: now, shelf: PanelShelf<EmptyView>.place(s.key, first: shown.first?.key, last: shown.last?.key), open: $open, map: map, act: act)
                            .id(s.key)
                            .transition(.line)
                    }
                }
                if shown.count < list.count { RoadmapMore(n: list.count - shown.count) { all = true } }
            }
            .modifier(PanelMotion(print: shown.map(\.key)))
        }
    }
}

/// A week behind you, day by day.
private struct RoadmapWeekList: View {
    let week: RoadmapCast.Week
    let days: [RoadmapOpened.Day]
    let now: Int
    @Binding var open: String?
    let map: RoadmapMap
    let act: RoadmapActions

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if days.isEmpty {
                RoadmapNone(words: week.first == RoadmapWorld.weekOf(now) ? tr("Nothing done yet this week.") : tr("Nothing was done that week."))
            }
            ForEach(days) { day in
                RoadmapPart(name: day.n == now ? tr("Today") : Dates.long(DayKey(ordinal: day.n)))
                ForEach(day.tasks) { task in
                    RoadmapStepRow(step: .init(key: task.id, title: task.title, n: day.n, done: true, task: task), now: now, open: $open, map: map, act: act)
                        .id(task.id)
                        .transition(.line)
                }
            }
            Button(tr("Open in Tasks")) { act.openWeek(week.first) }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .padding(.leading, PanelLine.words - PanelLine.side)
                .padding(.top, 14)
        }
        .modifier(PanelMotion(print: days.flatMap(\.tasks).map(\.id)))
    }
}

private struct RoadmapNone: View {
    let words: String

    var body: some View {
        Text(words)
            .type(Tokens.Typography.callout)
            .foregroundStyle(.ink3)
            .padding(.horizontal, PanelLine.words - PanelLine.side)
            .padding(.top, 24)
    }
}
