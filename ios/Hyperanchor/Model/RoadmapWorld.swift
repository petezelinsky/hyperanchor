import Foundation

/// The Roadmap's model (`buildWorld` in src/components/roadmap/world.ts): every goal with its way, from the day it was set
/// to the day it is likely to be reached. Behind today is what got done for it; ahead, the steps planned, the stretches
/// with nothing planned, the steps left on a day gone by, and what is in the way. A goal reached stays behind, on the day
/// it was reached. Built from what the stores hold, then only read.
///
/// Days are day numbers (`DayKey.ordinal`, days since 1970).
struct RoadmapWorld: Sendable {
    /// A step on the way to a goal: a task tied to it, or one Claude suggests (`task` nil, with its `minutes`) where
    /// nothing is planned.
    struct Step: Sendable, Hashable {
        var key: String
        var title: String
        var n: Int
        var done: Bool
        var task: TaskItem?
        var minutes: Int?
        /// Of a thing done on many days, which of them it is.
        var day: Run.Place?
    }

    /// Days in a row with nothing planned for a goal, the first and the last. `to` nil: a goal with no date, so no end.
    struct Stretch: Sendable, Hashable {
        var from: Int
        var to: Int?
    }

    /// A goal ahead, with everything known about the way to it.
    struct Ahead: Sendable, Hashable, Identifiable {
        var id: String
        var goal: Goal
        /// The day it is due; nil for "no rush".
        var due: Int?
        /// When it is likely to be reached: on its date, or later when its plan runs past it or the date has passed.
        var eta: Int?
        /// How many days late that is (0: on time).
        var late: Int
        /// How many of its steps are done in all, also before the year that is loaded.
        var count: Int
        /// Its steps done, oldest first; those ahead (today's open ones too), soonest first; and the ones left on a day
        /// gone by, the latest first.
        var done: [Step]
        var ahead: [Step]
        var missed: [Step]
        /// The stretches of the way ahead with nothing planned, the nearest first: that one is the one to plan.
        var empty: [Stretch]
        /// What is in the way, soonest first: what Claude sees coming, and what the plan itself says (RoadmapSnags).
        var hurdles: [RoadmapHurdle]
        /// Claude's steps for the nearest of them, while they are on offer.
        var ideas: [Step]
        /// It is ticked off day by day: its steps are its days, one like another. There is nothing to plan for it, nothing is in its way,
        /// and all there is to see of it stands on its own card.
        var daily = false
    }

    /// A goal reached, on the day it was (`n`): its steps done, oldest first, and how many in all; and how many days after
    /// its date that was (less than 0: before it; nil: it had none).
    struct Reached: Sendable, Hashable, Identifiable {
        var id: String
        var goal: Goal
        var n: Int
        var done: [Step]
        var count: Int
        var late: Int?
    }

    enum Line: Sendable, Hashable {
        case ahead(Ahead)
        case reached(Reached)

        var id: String {
            switch self {
            case .ahead(let g): g.id
            case .reached(let r): r.id
            }
        }

        var goal: Goal {
            switch self {
            case .ahead(let g): g.goal
            case .reached(let r): r.goal
            }
        }

        var done: [Step] {
            switch self {
            case .ahead(let g): g.done
            case .reached(let r): r.done
            }
        }

        var ahead: Ahead? { if case .ahead(let g) = self { g } else { nil } }
        var reached: Reached? { if case .reached(let r) = self { r } else { nil } }
    }

    /// A step with its goal: the queue the next step comes from.
    struct Next: Sendable, Hashable {
        var step: Step
        var goal: Ahead
    }

    /// What stands right behind you: the step done last, the steps left on their days, a goal reached.
    enum Behind: Sendable, Hashable { case last, left, won }

    /// What the world is built from.
    struct Source: Sendable {
        var today: DayKey
        /// Every task loaded, in one order from build to build (the first of two with the same words is the one meant).
        var tasks: [TaskItem]
        var goals: [Goal]
        /// What Claude sees coming on the way to the goals (none when that is off).
        var obstacles: [Obstacle] = []
        /// Claude's steps on offer, by goal.
        var ideas: [String: [PlanIdea]] = [:]
        /// Whether what the plan itself says is in the way is looked for, and which of those the person waved away.
        var own = false
        var hidden: Set<String> = []
    }

    /// Today.
    let now: Int
    /// The goals ahead, by their dates, the soonest first (one whose date has passed before them all); those with no date
    /// after them, by when they were set.
    let goals: [Ahead]
    /// The goals reached, the latest first.
    let reached: [Reached]
    /// Every step ahead, soonest first: the next one is first.
    let queue: [Next]
    /// Every step left on a day gone by, the latest first.
    let missed: [Next]
    /// The step done last towards any goal ahead.
    let last: Next?
    /// The first day anything is known of.
    let first: Int
    private let by: [String: Line]
    private let done: [Int: [TaskItem]]

    /// What got done on a day (any task).
    func doneOn(_ n: Int) -> [TaskItem] { done[n] ?? [] }

    /// A goal's way, ahead or behind.
    func line(_ id: String?) -> Line? { id.flatMap { by[$0] } }

    /// Every goal: those ahead in their order, then those reached.
    var lines: [Line] { goals.map(Line.ahead) + reached.map(Line.reached) }

    // MARK: Days

    /// The first day of the week a day is in (Monday or Sunday, as chosen in Settings).
    static func weekOf(_ n: Int) -> Int { n - DayKey(ordinal: n).weekday }

    /// A title, the way two writings of it are told to be the same (`sameTitle` in src/lib/sizes.ts).
    static func sameTitle(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }

    /// The day a task counts on. One done ahead of its day was done on the day it was ticked, and stays there when its own
    /// day comes: what is done lies behind you, as it happened.
    private static func dayOf(_ t: TaskItem, now: Int) -> Int {
        let n = t.date.ordinal
        return t.done ? min(n, now, GoalDates.day(ofISO: t.updatedAt.isEmpty ? t.createdAt : t.updatedAt)?.ordinal ?? n) : n
    }

    // MARK: Stretches with nothing planned

    /// Days in a row without a step that make a stretch with nothing planned: two weeks between two steps, over a week from
    /// the last one to the goal's date.
    private static let between = 14
    private static let toTheEnd = 8

    /// The stretches of a way with nothing planned, from tomorrow to its date (`due`; nil: no date, the way goes on), given
    /// the days its steps are on, in order: none past that date, though a step may stand later. (Once the date itself has
    /// passed, up to the last step.) A goal with no step at all is empty from tomorrow on (today, when that is all there
    /// is), and one whose date has passed gets a week.
    static func stretches(_ days: [Int], now: Int, due: Int?) -> [Stretch] {
        guard !days.isEmpty else {
            guard let due else { return [Stretch(from: now + 1, to: nil)] }
            if due == now { return [Stretch(from: now, to: now)] }
            return [Stretch(from: now + 1, to: due < now ? now + 7 : due)]
        }
        var out: [Stretch] = []
        var last = now
        for n in days {
            // (The one its date falls in ends there: below.)
            if let due, due >= now, n > due { break }
            if n - last - 1 >= between { out.append(Stretch(from: last + 1, to: n - 1)) }
            last = max(last, n)
        }
        if let due {
            if due - last >= toTheEnd { out.append(Stretch(from: last + 1, to: due)) }
        } else {
            out.append(Stretch(from: last + 1, to: nil))
        }
        return out
    }

    /// The days Claude is asked to plan: the nearest stretch with nothing planned, three weeks of it at most.
    static func daysToPlan(_ g: Ahead) -> (from: Int, to: Int)? {
        g.empty.first.map { ($0.from, min($0.to ?? .max, $0.from + 20)) }
    }

    // MARK: Orders

    /// By day; on one day, in the day's own order.
    private static func byDay(_ p: Step, _ q: Step) -> Double {
        if p.n != q.n { return Double(p.n - q.n) }
        guard let a = p.task, let b = q.task else { return 0 }
        return TaskSorting.place(of: a) - TaskSorting.place(of: b)
    }

    /// Steps done, in the order they were: on one day, the one ticked last comes last.
    private static func byDone(_ p: Step, _ q: Step) -> Double {
        if p.n != q.n { return Double(p.n - q.n) }
        let a = p.task?.updatedAt ?? "", b = q.task?.updatedAt ?? ""
        return a < b ? -1 : a > b ? 1 : byDay(p, q)
    }

    // MARK: Building

    init(_ source: Source) {
        let now = source.today.ordinal
        let counted = GoalMath.from(today: source.today)
        var done: [Int: [TaskItem]] = [:]
        var open: [Int: [TaskItem]] = [:]
        var own: [String: [Step]] = [:]
        for t in source.tasks {
            let n = Self.dayOf(t, now: now)
            if t.done { done[n, default: []].append(t) } else { open[n, default: []].append(t) }
            if let g = t.goalId { own[g, default: []].append(Step(key: t.id, title: t.title, n: n, done: t.done, task: t)) }
        }

        for (g, list) in own where list.contains(where: { Run.Mark($0.key) != nil }) {
            let places = Run.places(in: list.compactMap(\.task))
            for i in list.indices { own[g]![i].day = places[list[i].key] }
        }

        /// A goal's steps done, oldest first, and how many in all, also before the year that is loaded.
        func doneFor(_ g: Goal) -> (done: [Step], count: Int) {
            let list = (own[g.id] ?? []).filter(\.done)
            return (list.stableSorted(by: Self.byDone), max(list.count, (g.doneBefore ?? 0) + list.count { $0.task!.date >= counted }))
        }

        let still = source.goals.filter { !$0.reached }
        let full = source.own
            ? RoadmapHurdle.fullDays(open, usual: RoadmapHurdle.usualDay(done, now: now),
                                     goals: Dictionary(still.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), now: now)
            : [:]

        func make(_ g: Goal) -> Ahead {
            let list = own[g.id] ?? []
            let open = list.filter { !$0.done }.stableSorted(by: Self.byDay)
            let ahead = open.filter { $0.n >= now }
            let missed = Array(open.filter { $0.n < now }.reversed())
            let due = g.due?.ordinal
            // Likely reached with its last step: on its date, unless the plan runs past it (or the date has passed already).
            let eta = due.map { max($0, ahead.last?.n ?? $0, $0 < now ? now : $0) }
            // A step stays on offer until its day has gone by, or has one of the goal's own by now, or the goal's date
            // comes before it.
            let taken = Set(ahead.map(\.n))
            let daily = open.contains { $0.day != nil }
            func free(_ n: Int) -> Bool { n >= now && (due.map { $0 < now || n <= $0 } ?? true) && !taken.contains(n) }
            let offer = (source.ideas[g.id] ?? []).filter { free($0.day.ordinal) }
            let past = doneFor(g)
            // What Claude sees coming goes with the step it is about, to whatever day that is moved; once that step is
            // done, or the one that takes care of it, it is behind you.
            let seen = source.obstacles
                .filter { $0.goalId == g.id }
                .map { o -> RoadmapHurdle in
                    let want = Self.sameTitle(o.step)
                    let about = o.taskId.flatMap { id in list.first { $0.key == id } }
                    let fix = want.isEmpty ? nil : list.first { Self.sameTitle($0.title) == want }
                    let n = about.flatMap { $0.done ? nil : $0.task?.date.ordinal } ?? o.day.ordinal
                    return RoadmapHurdle(id: o.id, n: n, what: .claude(o), step: about, fix: fix,
                                         // The step round it comes a week before it.
                                         remedy: o.step.isEmpty ? nil : .add(title: o.step, n: max(now, n - 7)))
                }
                .filter { h in h.n > now && (eta.map { h.n <= $0 } ?? true) && h.step?.done != true && h.fix?.done != true }
            var plain: [RoadmapHurdle] = []
            if source.own, !daily {
                plain = RoadmapHurdle.ownSnags(goal: g.id, due: due, since: g.createdDay.ordinal, done: past.done, ahead: ahead, missed: missed, now: now)
                if let day = full[g.id] { plain.append(day) }
                plain.removeAll { source.hidden.contains($0.id) }
            }
            return Ahead(id: g.id, goal: g, due: due, eta: eta, late: (eta ?? 0) - (due ?? 0), count: past.count, done: past.done,
                         ahead: ahead, missed: missed, empty: daily ? [] : Self.stretches(ahead.map(\.n), now: now, due: due),
                         hurdles: daily ? [] : RoadmapHurdle.worthSaying(plain + seen),
                         ideas: daily ? [] : offer.map {
                             Step(key: "idea:\($0.day):\($0.title)", title: $0.title, n: $0.day.ordinal, done: false, task: nil, minutes: $0.minutes)
                         },
                         daily: daily)
        }

        // (No date: after every goal that has one.)
        let ahead = still.map(make).sorted { p, q in
            let a = p.due ?? .max, b = q.due ?? .max
            return a != b ? a < b : p.goal.createdAt != q.goal.createdAt ? p.goal.createdAt < q.goal.createdAt : p.id < q.id
        }
        let reached = source.goals.filter(\.reached).map { g -> Reached in
            let n = min(g.reachedDay?.ordinal ?? now, now)
            let past = doneFor(g)
            return Reached(id: g.id, goal: g, n: n, done: past.done, count: past.count, late: g.due.map { n - $0.ordinal })
        }.sorted { p, q in
            let a = p.goal.reachedAt ?? "", b = q.goal.reachedAt ?? ""
            return p.n != q.n ? p.n > q.n : a != b ? a > b : p.id < q.id
        }

        func pairs(_ steps: (Ahead) -> [Step]) -> [Next] { ahead.flatMap { g in steps(g).map { Next(step: $0, goal: g) } } }

        self.now = now
        goals = ahead
        self.reached = reached
        by = Dictionary(ahead.map { ($0.id, Line.ahead($0)) } + reached.map { ($0.id, Line.reached($0)) }, uniquingKeysWith: { a, _ in a })
        queue = pairs(\.ahead).stableSorted { Self.byDay($0.step, $1.step) }
        missed = pairs(\.missed).stableSorted { Self.byDay($1.step, $0.step) }
        last = pairs { Array($0.done.suffix(1)) }.stableSorted { Self.byDone($1.step, $0.step) }.first
        first = ([now] + done.keys + reached.map(\.n)).min()!
        self.done = done
    }

    // MARK: Right behind you

    /// What stands right behind you, line after line, the latest first: the step done last, the steps left on their days,
    /// and every goal reached later than one of those (the others stand by the weeks they were reached in).
    static func justBehind(last: Next?, missed: [Next], reached: [Reached]) -> [Behind] {
        var lines: [(what: Behind, n: Int, at: String)] = []
        if let last { lines.append((.last, last.step.n, last.step.task?.updatedAt ?? "")) }
        // (A step left on its day has no hour: whatever was reached that day comes after it.)
        if let left = missed.first { lines.append((.left, left.step.n, "~")) }
        var i = 0
        return lines.stableSorted { Double($1.n - $0.n) }.flatMap { line -> [Behind] in
            var out: [Behind] = []
            while i < reached.count, reached[i].n > line.n || (reached[i].n == line.n && (reached[i].goal.reachedAt ?? "") > line.at) {
                out.append(.won)
                i += 1
            }
            return out + [line.what]
        }
    }
}

extension Sequence {
    /// Sorted as JavaScript's `Array.prototype.sort` sorts (stable), by a comparison that returns a number: negative
    /// when the first comes first.
    func stableSorted(by compare: (Element, Element) -> Double) -> [Element] {
        enumerated().sorted { p, q in
            let c = compare(p.element, q.element)
            return c != 0 ? c < 0 : p.offset < q.offset
        }.map(\.element)
    }
}
