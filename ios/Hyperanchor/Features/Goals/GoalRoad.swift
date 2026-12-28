import SwiftUI

/// A goal's own road, inside its card. It goes up from where the person stands to the goal, as on the Roadmap:
/// what is planned is ahead on it, what got done lies behind. Steps are ticked off right here, and the line where you stand
/// is where the next one is written. `onOpen`: all the goals on one road, the Roadmap.
struct GoalRoad: View {
    let goal: Goal
    /// When it is due as the card is set now: the road ends there before that is saved. (All the rest of the road waits for it to be
    /// saved: nothing moves under the finger that sets the date.)
    var due: GoalMath.Due
    /// The AI plans this goal: the steps it suggests stand on the road too, dashed, to be taken.
    let ai: Bool
    let today: DayKey
    /// Tasks that are about to go, once the goal is saved as it is set now: they are off the road already.
    var without: Set<String> = []
    let focus: FocusState<GoalSheetField?>.Binding
    let onOpen: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(TaskStore.self) private var tasks
    @Environment(GoalStore.self) private var goals
    @Environment(Preferences.self) private var prefs
    @Environment(Toaster.self) private var toaster
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @TextScale(relativeTo: .body) private var text: CGFloat
    /// Built anew when something of it changes, not for every letter written in the card.
    @State private var line: RoadmapWorld.Line?
    /// Ticked a moment ago: the ring fills before its step goes behind you.
    @State private var ticked: Set<String> = []
    @State private var taking: Set<String> = []
    @State private var allAhead = false
    @State private var allBehind = false
    @State private var title = ""

    var body: some View {
        let k = min(1.3, max(0.9, text))
        let stops = self.stops(line ?? built)
        VStack(alignment: .leading, spacing: 0) {
            head
            VStack(spacing: 0) {
                ForEach(stops) { stop in
                    row(stop, k: k)
                        .transition(.opacity)
                }
            }
            .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: stops.map(\.id))
            .padding(.top, 10)
        }
        .environment(\.panelSurface, .sheetBand)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onChange(of: Source(tasks: tasks.index, goals: goals.goals, today: today, without: without), initial: true) { line = built }
        .task { await tasks.load(today.adding(days: -365)...today.adding(days: 365)) }
    }

    private struct Source: Equatable {
        let tasks: [DayKey: [TaskItem]]
        let goals: [Goal]
        let today: DayKey
        let without: Set<String>
    }

    private var built: RoadmapWorld.Line? {
        let all = tasks.index.sorted { $0.key < $1.key }.flatMap(\.value)
        return RoadmapWorld(.init(today: today, tasks: without.isEmpty ? all : all.filter { !without.contains($0.id) }, goals: goals.goals,
                           obstacles: prefs.obstacles ? app.obstacles?.obstacles ?? [] : [], own: prefs.obstacles,
                           hidden: Set(app.obstacles?.waved ?? []))).line(goal.id)
    }

    private var head: some View {
        HStack(spacing: 0) {
            PartName(name: tr("Steps"))
            Spacer(minLength: 12)
            WholeRoadLink(action: onOpen)
        }
        .frame(height: 44)
    }

    // MARK: What stands on it

    private func stops(_ line: RoadmapWorld.Line?) -> [GoalRoadStop] {
        switch line {
        case .ahead(let g)?:
            GoalRoadStop.ahead(g, ending: due, offers: ai ? goals.steps(for: goal.id) : [], now: today.ordinal, allAhead: allAhead, allBehind: allBehind)
        case .reached(let r)?: GoalRoadStop.reached(r, now: today.ordinal, all: allBehind)
        case nil: []
        }
    }

    @ViewBuilder
    private func row(_ stop: GoalRoadStop, k: CGFloat) -> some View {
        switch stop.what {
        case .end(let name, let small, let won):
            GoalRoadRow(stop: stop, k: k, name: name, small: small, weight: .semibold, size: 17) {
                if won { GoalReachedSign(size: 26 * k) } else { RoadmapEnd(r: 12 * k, edge: 2.6 * k) }
            } trailing: { EmptyView() }
        case .more(let n):
            Button { allAhead = true } label: {
                GoalRoadRow(stop: stop, k: k, name: trn(n, "{n} more step", "{n} more steps"), tone: .ink3) { Color.clear } trailing: { EmptyView() }
            }
            .buttonStyle(PressableStyle())
        case .step(let step, let next):
            let task = step.task
            GoalRoadRow(stop: stop, k: k, name: RoadmapWords.called(step, on: goal), small: next ? [task?.size?.time].compactMap(\.self).map { $0.prefix(1).uppercased() + $0.dropFirst() } : [],
                        weight: next ? .semibold : .medium, size: next ? 17 : 15) {
                ring(step, kind: .tick, r: next ? 17 : 9.5, edge: next ? 4.5 : 2.4, k: k)
            } trailing: { day(stop.date, k: k) }
            .modifier(GoalStepMenu(items: task.map(menu)))
        case .offer(let step):
            GoalRoadRow(stop: stop, k: k, name: step.title, small: ["\(stop.date), \(GoalWords.minutes(step.minutes))"], tone: .ink2) {
                RoadmapDashes(r: 9.5 * k, edge: 2 * k)
            } trailing: { take(step, k: k) }
        case .stone(let title, let why):
            GoalRoadRow(stop: stop, k: k, name: title, small: [why]) { RoadmapStone(r: 7 * k) } trailing: { day(stop.date, k: k) }
        case .here:
            GoalRoadRow(stop: stop, k: k) {
                Circle().fill(.ink)
                    .overlay { RoadmapArrow().fill(.sheetBand).frame(width: 20 * k, height: 20 * k) }
                    .frame(width: 34 * k, height: 34 * k)
            } words: {
                TitleField(tr("Add a step for today"), text: $title, prompt: Text(write(line)).foregroundStyle(.ink3), onReturn: add)
                    .font(.system(size: 17 * k))
                    .foregroundStyle(.ink)
                    .lineLimit(1...4)
                    .submitLabel(.return)
                    .focused(focus, equals: .step)
                    .id(GoalSheetField.step)
                    .accessibilityIdentifier("goal.step")
                    // (The field has no baseline of its own to go by.)
                    .alignmentGuide(.roadLine) { [half = 17 * k * 0.6] in $0[.top] + half }
            } trailing: { day(stop.date, k: k) }
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = .step }
        case .late(let step):
            GoalRoadRow(stop: stop, k: k, name: RoadmapWords.called(step, on: goal), small: [stop.date], weight: .medium) {
                ring(step, kind: .late, r: 9.5, edge: 2.4, k: k)
            } trailing: {
                DayMoveButton(label: tr("Today|move")) {
                    guard let task = step.task, let notice = tasks.moveSteps([task.id], to: today, today: today) else { return }
                    Haptics.move()
                    acts.show(notice)
                }
                .accessibilityLabel(tr("Move “{title}” to today", ["title": step.title]))
                .padding(.trailing, -QuietButtonStyle.inset)
                .padding(.vertical, -13)
                .modifier(OnRoadLine(size: 13))
            }
            .modifier(GoalStepMenu(items: step.task.map(menu)))
        case .done(let step):
            GoalRoadRow(stop: stop, k: k, name: RoadmapWords.called(step, on: goal), tone: .ink3) {
                ring(step, kind: .done, r: 9, edge: 2.4, k: k)
            } trailing: { day(stop.date, k: k) }
        case .earlier(let n):
            Button { allBehind = true } label: {
                GoalRoadRow(stop: stop, k: k, name: trn(n, "{n} step before that", "{n} steps before that"), tone: .ink3) { Color.clear } trailing: { EmptyView() }
            }
            .buttonStyle(PressableStyle())
            .disabled(allBehind)
        }
    }

    private func write(_ line: RoadmapWorld.Line?) -> String {
        guard let g = line?.ahead, g.ahead.isEmpty else { return tr("Add a step") }
        return RoadmapWords.addWords(g)
    }

    private func day(_ words: String, k: CGFloat) -> some View {
        Text(words)
            .font(.system(size: 13 * k))
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .fixedSize()
            .modifier(OnRoadLine(size: 13 * k))
    }

    private func ring(_ step: RoadmapWorld.Step, kind: RoadmapRing.Kind, r: CGFloat, edge: CGFloat, k: CGFloat) -> some View {
        Button { tick(step) } label: {
            RoadmapRingLabel(kind: kind, ticked: ticked.contains(step.key), r: r * k, edge: edge * k)
                .padding(EdgeInsets(top: 22 - min(22, r), leading: 24 - r, bottom: 22 - min(22, r), trailing: 24 - r))
                .contentShape(Rectangle())
        }
        .buttonStyle(RoadmapRingStyle())
        .accessibilityLabel(step.done ? tr("Mark “{title}” as open", ["title": step.title]) : tr("Mark “{title}” as done", ["title": step.title]))
    }

    private func take(_ step: GoalStep, k: CGFloat) -> some View {
        let taken = taking.contains(step.id)
        return Button { take(step) } label: {
            TakeSign(taken: taken)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(taken)
        // (its end where the days beside it end)
        .padding(.trailing, -15.5)
        .padding(.vertical, -11)
        .modifier(OnRoadLine(size: 18))
        .accessibilityLabel(tr("Add “{title}” to Tasks", ["title": step.title]))
    }

    // MARK: Doing

    private var acts: TaskActions { TaskActions(store: tasks, toaster: toaster, today: today) }

    /// Its ring fills first; then it goes behind you.
    private func tick(_ step: RoadmapWorld.Step) {
        guard let task = step.task, !ticked.contains(step.key) else { return }
        Haptics.ticked(!task.done)
        ticked.insert(step.key)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 520))
            let undo = tasks.toggle(task.id)
            ticked.remove(step.key)
            acts.show(.init(message: words(ticking: task), undo: undo))
        }
    }

    /// "“Run 5 km” is done", or open again.
    private func words(ticking task: TaskItem) -> String {
        let title = TaskStore.quoted(task.title)
        return task.done ? tr("“{title}” is open again", ["title": title]) : tr("“{title}” is done", ["title": title])
    }

    private func take(_ step: GoalStep) {
        guard !taking.contains(step.id) else { return }
        taking.insert(step.id)
        Haptics.add()
        let tasks = tasks, goals = goals, toaster = toaster, today = today, habits = app.habits
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            let notice = tasks.takeStep(step, today: today) {
                goals.giveBack(step)
                habits?.rest(step.goalId, today: today, false)
            }
            goals.take(step)
            habits?.rest(step.goalId, today: today, true)
            TaskActions(store: tasks, toaster: toaster, today: today).show(notice)
            taking.remove(step.id)
        }
    }

    /// A step of one's own: a task at the top of today, tied to the goal. The keyboard stays for the next one.
    private func add() {
        let words = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return }
        Haptics.add()
        tasks.rememberAdded([tasks.createAtTop(title: words, date: today, goalId: goal.id).id])
        title = ""
    }

    private func menu(_ task: TaskItem) -> TaskMenuItems {
        TaskMenuItems(task: task, today: today, router: app.router, goals: goals,
                      toggle: { acts.show(.init(message: words(ticking: task), undo: tasks.toggle(task.id))) },
                      setSize: { acts.setSize(task, $0) },
                      move: { day in
                          guard let notice = tasks.moveSteps([task.id], to: day, today: today) else { return }
                          Haptics.move()
                          acts.show(notice)
                      },
                      delete: { acts.delete(task) })
    }
}

/// A long press on a step has the menu its task has everywhere.
private struct GoalStepMenu: ViewModifier {
    let items: TaskMenuItems?

    func body(content: Content) -> some View {
        if let items { content.contextMenu { items } } else { content }
    }
}

// MARK: - What stands on it

/// A thing on a goal's road in its card, from the goal at its end down to the first step done.
struct GoalRoadStop: Identifiable, Equatable {
    enum What: Equatable {
        case end(String, [String], won: Bool)
        case more(Int)
        case step(RoadmapWorld.Step, next: Bool)
        case offer(GoalStep)
        case stone(String, String)
        case here
        case late(RoadmapWorld.Step)
        case done(RoadmapWorld.Step)
        case earlier(Int)
    }

    /// The road between two of them: with a plan, with none yet, behind you, or gone.
    enum Road: Equatable { case none, planned, empty, behind }

    let id: String
    let what: What
    /// The day it is on, from today on (nil: there is none).
    var n: Int?
    var date = ""
    var over = Road.none
    var under = Road.none
    /// How wide the road is at the top of its row, and at its foot.
    var wide: (top: CGFloat, foot: CGFloat) = (0, 0)
    /// The road ends in its row, softly.
    var fades = false

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.what == b.what && a.date == b.date && a.over == b.over && a.under == b.under && a.wide == b.wide && a.fades == b.fades
    }

    /// How far down its row its sign stands, and the least height of the row.
    var at: CGFloat {
        switch what {
        case .end: 16
        case .step(_, let next): next ? 32 : 23
        case .stone: 42
        case .here: 27
        default: 23
        }
    }
    var height: CGFloat {
        switch what {
        case .end: 64
        case .step(_, let next): next ? 68 : 46
        case .offer: 58
        case .stone: 86
        case .here: 54
        case .late: 56
        default: 46
        }
    }
    /// The plan is seen to reach this far past it.
    var past: CGFloat? {
        switch what {
        case .step(_, let next): next ? 27 : 17
        case .here: 25
        default: nil
        }
    }

    private static let shown = (ahead: 4, behind: 3)

    static func ahead(_ g: RoadmapWorld.Ahead, ending due: GoalMath.Due? = nil, offers: [GoalStep], now: Int, allAhead: Bool, allBehind: Bool) -> [GoalRoadStop] {
        typealias Words = RoadmapWords
        var set = g
        if let due { (set.due, set.goal.due, set.goal.dueKind) = (due.due?.ordinal, due.due, due.kind) }
        var way: [(n: Int, rank: Int, stop: GoalRoadStop)] = []
        for (i, s) in g.ahead.enumerated() {
            way.append((s.n, 1, .init(id: s.key, what: .step(s, next: i == 0), n: s.n, date: Words.lineDay(s.n, now: now))))
        }
        for s in offers {
            let n = max(s.day.ordinal, now)
            way.append((n, 2, .init(id: "offer:\(s.id)", what: .offer(s), n: n, date: Words.lineDay(n, now: now))))
        }
        for h in g.hurdles where h.fix == nil && h.n > now {
            let words = Words.snagWords(h, now: now)
            way.append((h.n, 0, .init(id: h.id, what: .stone(words.title, words.why), n: h.n, date: Words.lineDay(h.n, now: now))))
        }
        way = way.enumerated().sorted { a, b in
            (a.element.n, a.element.rank, a.offset) < (b.element.n, b.element.rank, b.offset)
        }.map(\.element)
        var near = way.map(\.stop)
        if !allAhead, near.count > shown.ahead + 1 {
            let rest = near.count - shown.ahead
            near = Array(near.prefix(shown.ahead)) + [.init(id: "more", what: .more(rest), n: near[shown.ahead].n)]
        }
        let facts = [Words.forecast(g, now: now), Words.planWords(g, now: now)].compactMap(\.self)
        let end = GoalRoadStop(id: "end", what: .end(Words.dateOf(set, now: now), facts, won: false), n: g.due.map { max($0, now + 1) } ?? .max)
        var ahead = [end] + near.reversed() + [.init(id: "here", what: .here, n: now, date: tr("Today"))]

        /// Whether nothing is planned somewhere between two of them.
        func bare(_ low: Int?, _ high: Int?) -> Bool {
            g.empty.contains { $0.from < (high ?? .max) && ($0.to ?? .max) > (low ?? now) }
        }
        for i in ahead.indices.dropLast() {
            let road: Road = bare(ahead[i + 1].n, ahead[i].n) ? .empty : .planned
            ahead[i].under = road
            ahead[i + 1].over = road
        }

        // Behind you, the latest first; whatever was left on its day is among them, however long ago that was.
        var gone = g.done.reversed().map { GoalRoadStop(id: $0.key, what: .done($0), n: $0.n, date: Words.lineDay($0.n, now: now)) }
        let done = gone.count
        if !allBehind { gone = Array(gone.prefix(shown.behind)) }
        gone += g.missed.map { .init(id: $0.key, what: .late($0), n: $0.n, date: Words.lineDay($0.n, now: now)) }
        gone.sort { ($0.n ?? 0, $0.isLate ? 0 : 1) > ($1.n ?? 0, $1.isLate ? 0 : 1) }
        let earlier = max(g.count, done) - min(done, allBehind ? done : shown.behind)
        if earlier > 0 { gone.append(.init(id: "earlier", what: .earlier(earlier))) }
        return laid(ahead + gone, here: ahead.count - 1, behind: .behind)
    }

    static func reached(_ r: RoadmapWorld.Reached, now: Int, all: Bool) -> [GoalRoadStop] {
        typealias Words = RoadmapWords
        var facts = [Words.arrival(r)].compactMap(\.self)
        if r.count > 0 { facts.append(trn(r.count, "{n} step done", "{n} steps done")) }
        let end = GoalRoadStop(id: "end", what: .end(tr("Reached {date}", ["date": Words.midDay(r.n, now: now)]), [Phrase.of(facts)], won: true))
        var gone = r.done.reversed().map { GoalRoadStop(id: $0.key, what: .done($0), date: Words.lineDay($0.n, now: now)) }
        let done = gone.count, limit = 6
        if !all { gone = Array(gone.prefix(limit)) }
        let earlier = max(r.count, done) - gone.count
        if earlier > 0 { gone.append(.init(id: "earlier", what: .earlier(earlier))) }
        return laid([end] + gone, here: 0, behind: .planned)
    }

    private var isLate: Bool { if case .late = what { true } else { false } }

    /// The road from one to the next: wide where you are, narrower far off, on both sides.
    private static func laid(_ list: [GoalRoadStop], here: Int, behind: Road) -> [GoalRoadStop] {
        var out = list
        let last = out.count - 1
        func width(_ edge: Double) -> CGFloat {
            let off = edge <= Double(here) + 0.5 ? (Double(here) + 0.5 - edge) / Double(max(5, here + 1)) : (edge - Double(here) - 0.5) / Double(max(6, last - here + 1))
            return 12 - 4 * min(1, off)
        }
        for i in out.indices {
            out[i].wide = (width(Double(i)), width(Double(i + 1)))
            if i > here { out[i].over = behind }
            if i >= here, i < last { out[i].under = behind }
        }
        // (There may be nothing behind yet: a little of the road looks out under you all the same.)
        out[last].under = behind
        out[last].fades = true
        return out
    }
}

// MARK: - A line of it

private struct GoalRoadRow<Sign: View, Words: View, Trailing: View>: View {
    let stop: GoalRoadStop
    let k: CGFloat
    @ViewBuilder let sign: Sign
    @ViewBuilder let words: Words
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .roadLine, spacing: 0) {
            // (As wide as the big ring in every line: they all stand on one road.)
            Color.clear
                .frame(width: 34 * k, height: 1)
                .overlay { sign.fixedSize() }
                .alignmentGuide(.roadLine) { $0[VerticalAlignment.center] }
            words
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14 * k)
            trailing
                .padding(.leading, 12)
        }
        .padding(.bottom, 12 * k)
        // The line of its sign, so far down the row.
        .alignmentGuide(.top) { [down = stop.at * k] in $0[.roadLine] - down }
        .frame(maxWidth: .infinity, minHeight: stop.height * k, alignment: .top)
        .modifier(WholeHeight())
        .background(alignment: .topLeading) { GoalRoadPiece(stop: stop, k: k) }
        .contentShape(Rectangle())
    }
}

extension GoalRoadRow where Words == GoalRoadWords {
    init(stop: GoalRoadStop, k: CGFloat, name: String, small: [String] = [], weight: Font.Weight = .regular, size: CGFloat = 15, tone: Color = .ink,
         @ViewBuilder sign: () -> Sign, @ViewBuilder trailing: () -> Trailing) {
        self.init(stop: stop, k: k, sign: sign, words: { GoalRoadWords(name: name, small: small, weight: weight, size: size * k, tone: tone, k: k) }, trailing: trailing)
    }
}

/// A name on the road, and the small lines under it.
struct GoalRoadWords: View {
    let name: String
    let small: [String]
    let weight: Font.Weight
    let size: CGFloat
    let tone: Color
    let k: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 3 * k) {
            Text(name)
                .font(.system(size: size, weight: weight))
                .tracking(size > 16 ? -0.2 : -0.1)
                .foregroundStyle(tone)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(small, id: \.self) { line in
                Text(line)
                    .font(.system(size: 13 * k))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .modifier(OnRoadLine(size: size))
    }
}

/// The middle of a text's first line stands on the line of its sign.
private struct OnRoadLine: ViewModifier {
    let size: CGFloat

    func body(content: Content) -> some View {
        content.alignmentGuide(.roadLine) { $0[.firstTextBaseline] - size * 0.35 }
    }
}

extension VerticalAlignment {
    private struct RoadLine: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[.firstTextBaseline] - 6 }
    }
    fileprivate static let roadLine = VerticalAlignment(RoadLine.self)
}

/// As high as it is, and no fraction of a point more: one row's piece of the road ends right where the next one's begins.
private struct WholeHeight: ViewModifier {
    func body(content: Content) -> some View { Whole { content } }

    private struct Whole: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(proposal) ?? .zero
            return CGSize(width: size.width, height: size.height.rounded(.up))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// The piece of the road under one line. Pieces meet at the same width: together they are one road.
private struct GoalRoadPiece: View {
    let stop: GoalRoadStop
    let k: CGFloat

    var body: some View {
        // (Room at the side: round a stone the road goes further out than the signs stand.)
        let at = stop.at * k, middle = 17 * k, side = 12 * k
        Canvas { ctx, size in
            // (Inside its edges it goes a hair over both ends: while the rows move, nothing shows through between two of them.)
            ctx.translateBy(x: side, y: 1)
            let height = size.height - 2
            var stone = false
            if case .stone = stop.what { stone = true }
            let reach = min(at, height - at)

            func width(_ y: CGFloat) -> CGFloat { stop.wide.top + (stop.wide.foot - stop.wide.top) * max(0, min(1, y / max(1, height))) }
            /// Round a stone in one soft wave.
            func x(_ y: CGFloat) -> CGFloat {
                guard stone else { return middle }
                let u = 1 - abs(y - at) / reach
                return u <= 0 ? middle : middle - 16.5 * k * (1 - cos(.pi * u)) / 2
            }
            func road(_ from: CGFloat, _ to: CGFloat, less: CGFloat = 0) -> Path {
                guard to > from else { return Path() }
                var ys: [CGFloat] = [from]
                if stone { ys += stride(from: from + 2, to: to, by: 2) }
                ys.append(to)
                var p = Path()
                func half(_ y: CGFloat) -> CGFloat { width(y) * k / 2 - less }
                p.addLines(ys.map { CGPoint(x: x($0) - half($0), y: $0) } + ys.reversed().map { CGPoint(x: x($0) + half($0), y: $0) })
                p.closeSubpath()
                return p
            }
            func fill(_ path: Path, _ tone: Color, from: CGFloat, to: CGFloat, fades: Bool) {
                guard fades else { return ctx.fill(path, with: .color(tone)) }
                ctx.fill(path, with: .linearGradient(Gradient(colors: [tone, tone.opacity(0)]), startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to)))
            }
            func piece(_ kind: GoalRoadStop.Road, _ from: CGFloat, _ to: CGFloat, over: (CGFloat, CGFloat)?, fades: Bool = false) {
                let tone: Color
                switch kind {
                case .none: return
                case .planned:
                    tone = .ink
                    fill(road(from, to), tone, from: from, to: to, fades: fades)
                case .behind:
                    tone = .road
                    fill(road(from, to), tone, from: from, to: to, fades: fades)
                case .empty:
                    tone = .road
                    ctx.fill(road(from, to), with: .color(.ink))
                    ctx.fill(road(from, to, less: 1.5), with: .color(tone))
                }
                if let over { ctx.fill(road(over.0, over.1, less: kind == .empty ? 2 : 1), with: .color(tone)) }
            }
            piece(stop.under, at, height, over: stop.fades ? nil : (height - 1, height + 1), fades: stop.fades)
            piece(stop.over, 0, at, over: (-1, 1))
            // What is planned reaches a little past the step it ends with, or begins with.
            func end(_ y: CGFloat) {
                let r = width(y) * k / 2
                ctx.fill(road(min(y, at), max(y, at)), with: .color(.ink))
                ctx.fill(Path(ellipseIn: CGRect(x: x(y) - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.ink))
            }
            if let past = stop.past.map({ $0 * k }) {
                if stop.over == .empty { end(max(width(0) * k / 2, at - past)) }
                if stop.under == .empty { end(min(height - width(height) * k / 2, at + past)) }
            }
        }
        .frame(width: 40 * k + side)
        .padding(.vertical, -1)
        .padding(.leading, -side)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// From an open goal to all of them on one road.
struct WholeRoadLink: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(tr("Whole roadmap"))
                Image(systemName: Icon.next).font(.icon(11)).foregroundStyle(.ink3)
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink2)
            .lineLimit(1)
            .frame(height: 44)
            .padding(.leading, 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("goal.road.open")
    }
}
