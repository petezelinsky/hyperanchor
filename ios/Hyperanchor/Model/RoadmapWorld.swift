import Foundation

/// The Roadmap's model (`buildWorld` in src/components/roadmap/world.ts): every goal as a line of its own, from the day
/// it was set to the day it is likely to be reached. Behind today a line is what got done for its goal; ahead of it, the
/// steps planned, the stretch where the plan runs out, and what Claude sees coming in the way. A goal reached keeps its
/// line behind today, ending where it was reached. Built from what the stores hold, then only read.
///
/// Days are day numbers (`DayKey.ordinal`, days since 1970), so a moment can be a fraction of one: 20.5 is the middle of
/// day 20.
struct RoadmapWorld: Sendable {
    /// A step on the way to a goal: a task tied to it, or one Claude suggests (`task` nil) for the stretch with no plan.
    struct Step: Sendable, Hashable {
        var key: String
        var title: String
        var n: Int
        var size: TaskSize?
        var done: Bool
        var task: TaskItem?
    }

    /// What Claude sees coming on the way to a goal, at the day it is likely to start; `fix` is the task for its step,
    /// once there is one.
    struct Hurdle: Sendable, Hashable {
        var id: String
        var n: Int
        var o: Obstacle
        var fix: TaskItem?
    }

    /// A goal ahead. Its line runs from `made` (the day it was set, or its first step when that came before) to `end`,
    /// the day it is likely to be reached: its date, or later when its plan runs past it (`late` days). A goal without a
    /// date ends a couple of weeks past its last step, after the goals that have one.
    struct Ahead: Sendable, Hashable {
        var id: String
        var goal: Goal
        var made: Int
        /// The day it is due; nil for "no rush".
        var due: Int?
        /// The day after it is due (a day or two ahead of today when that has passed).
        var tip: Double
        var late: Int
        var end: Double
        /// When it is likely to be reached, for a goal with a date.
        var eta: Int?
        /// Its steps done, oldest first, and those ahead (today's open ones first), soonest first.
        var done: [Step]
        var ahead: [Step]
        /// The stretch with nothing planned starts after this day (the last step, or today), when it is longer than a week.
        var gapFrom: Int?
        var hurdles: [Hurdle]
        /// Claude's steps for that stretch, while they are on offer.
        var ideas: [Step]
    }

    /// A goal reached: its line ends behind today, at the day it was reached (`n`).
    struct Reached: Sendable, Hashable {
        var id: String
        var goal: Goal
        var made: Int
        var n: Int
        var done: [Step]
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

        var made: Int {
            switch self {
            case .ahead(let g): g.made
            case .reached(let r): r.made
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

    /// A goal's line on the map, from `a` to `b`, in its column (`slot` 0 is the first to leave, at the right).
    struct Lane: Sendable, Hashable {
        var id: String
        var a: Double
        var b: Double
        var reached: Bool
        var slot: Int
    }

    /// A step ahead with its goal: the queue the next step comes from.
    struct Next: Sendable, Hashable {
        var step: Step
        var goal: String
    }

    /// What the world is built from.
    struct Source: Sendable {
        var today: DayKey
        /// Every task loaded (the page loads a year back and a year ahead).
        var tasks: [TaskItem]
        var goals: [Goal]
        /// What Claude sees coming on the way to the goals (none when that is off).
        var obstacles: [Obstacle] = []
        /// Claude's steps on offer for goals whose plan runs out, by goal.
        var ideas: [String: [PlanIdea]] = [:]
    }

    let NOW: Int
    /// Where you stand: the middle of today.
    let nowT: Double
    /// Where the map's past begins, and where its future ends.
    let T0: Int
    let END: Double
    /// The goals ahead, in the order of their lines: those with a date by date, then the rest by when they were set.
    let goals: [Ahead]
    /// The goals reached, the first reached first.
    let reached: [Reached]
    let by: [String: Line]
    let lanes: [Lane]
    let slots: Int
    /// Every step ahead, soonest first: the next one is first.
    let queue: [Next]
    /// The fullest days and weeks, near enough.
    let ref: (day: Int, week: Int)
    private let done: [Int: [TaskItem]]
    private let dayEfforts: [Int: Int]
    private let weekEfforts: [Int: Int]
    private let weeks: [String: [(a: Int, c: Int)]]

    /// What got done on a day (any task), in the day's order.
    func doneOn(_ n: Int) -> [TaskItem] { done[n] ?? [] }
    /// What got done on a day, and in a week (its first day), by size.
    func dayEffort(_ n: Int) -> Int { dayEfforts[n] ?? 0 }
    func weekEffort(_ a: Int) -> Int { weekEfforts[a] ?? 0 }
    /// A goal's steps done, week by week: from afar a line shows a dot a week.
    func weekly(_ id: String) -> [(a: Int, c: Int)] { weeks[id] ?? [] }
    func ahead(_ id: String) -> Ahead? { by[id]?.ahead }

    // MARK: Days

    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : v > b ? b : v }

    /// The first day of the week a day is in (Monday or Sunday, as chosen in Settings).
    static func weekOf(_ n: Double) -> Int {
        let d = Int(n.rounded(.down))
        return d - DayKey(ordinal: d).weekday
    }

    static func weekOf(_ n: Int) -> Int { n - DayKey(ordinal: n).weekday }

    /// The first day of a month (1–12; 13 is January of the next year).
    static func monthStart(_ y: Int, _ m: Int) -> Int { DayKey(year: y, month: 1, day: 1).addingMonths(m - 1).ordinal }

    /// A title, the way two writings of it are told to be the same (`sameTitle` in src/lib/sizes.ts).
    static func sameTitle(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }

    /// The day a moment (an ISO time) fell on, here.
    private static func dayOfTime(_ iso: String, or fallback: Int) -> Int { GoalDates.day(ofISO: iso)?.ordinal ?? fallback }

    /// What a task took, for the road behind you: its size (XS counts 0, XXL 5); one nobody sized counts as S.
    private static func effortOf(_ t: TaskItem) -> Int { t.size?.rawValue ?? 1 }

    private static func byDay(_ p: Step, _ q: Step) -> Double {
        if p.n != q.n { return Double(p.n - q.n) }
        guard let a = p.task, let b = q.task else { return 0 }
        return TaskSorting.place(of: a) - TaskSorting.place(of: b)
    }

    /// A number near the top of a list (the 95th in a hundred): what a full week or day is, without one odd one deciding.
    private static func top(_ list: [Int]) -> Int {
        let s = list.filter { $0 > 0 }.sorted()
        guard !s.isEmpty else { return 1 }
        return s[Int((Double(s.count) * 0.95).rounded(.down))]
    }

    // MARK: Building

    init(_ source: Source) {
        let NOW = source.today.ordinal
        let nowT = Double(NOW) + 0.5
        var done: [Int: [TaskItem]] = [:]
        var own: [String: [TaskItem]] = [:]
        for t in source.tasks {
            let n = t.date.ordinal
            if t.done && n <= NOW { done[n, default: []].append(t) }
            if let g = t.goalId { own[g, default: []].append(t) }
        }
        for (n, list) in done { done[n] = list.stableSorted { TaskSorting.place(of: $0) - TaskSorting.place(of: $1) } }

        // A step done ahead of its day counts as done today: what is done lies behind you.
        func step(_ t: TaskItem) -> Step {
            Step(key: t.id, title: t.title, n: t.done ? min(t.date.ordinal, NOW) : t.date.ordinal, size: t.size, done: t.done, task: t)
        }
        typealias Steps = (list: [TaskItem], done: [Step], ahead: [Step])
        func stepsOf(_ g: Goal) -> Steps {
            let list = own[g.id] ?? []
            return (list,
                    list.filter(\.done).map(step).stableSorted(by: Self.byDay),
                    // Open steps left on a day behind you belong to that day, not to the way ahead.
                    list.filter { !$0.done && $0.date.ordinal >= NOW }.map(step).stableSorted(by: Self.byDay))
        }
        func madeOf(_ g: Goal, _ first: Step?) -> Int { min(Self.dayOfTime(g.createdAt, or: NOW), first?.n ?? Int.max, NOW) }

        let open = source.goals.filter { $0.reachedAt == nil }
        let dated = open.filter { $0.due != nil }.stableSorted { p, q in
            p.due!.ordinal != q.due!.ordinal ? Double(p.due!.ordinal - q.due!.ordinal) : p.createdAt < q.createdAt ? -1 : p.createdAt > q.createdAt ? 1 : 0
        }
        let undated = open.filter { $0.due == nil }.stableSorted { p, q in p.createdAt < q.createdAt ? -1 : p.createdAt > q.createdAt ? 1 : 0 }

        func make(_ g: Goal, _ s: Steps, tip: Double, due: Int?) -> Ahead {
            let last = s.ahead.last?.n
            let from = last ?? NOW
            // The plan stops more than a week before the goal: the rest of the way is open.
            let gapFrom = tip - 1 - Double(from) > 7 ? from : nil
            // Likely reached with its last step: on its date, unless the plan runs past it (or the date has passed already).
            let eta = due.map { due in max(due, last ?? due, due < NOW ? NOW : due) }
            let hurdles = source.obstacles
                .filter { $0.goalId == g.id }
                .map { o -> Hurdle in
                    let want = Self.sameTitle(o.step)
                    let fix = want.isEmpty ? nil : s.list.first { Self.sameTitle($0.title) == want }
                    return Hurdle(id: o.id, n: o.day.ordinal, o: o, fix: fix)
                }
                .filter { $0.n > NOW && Double($0.n) < tip }
                .stableSorted { Double($0.n - $1.n) }
            let offer = gapFrom == nil ? [] : source.ideas[g.id] ?? []
            return Ahead(
                id: g.id, goal: g, made: madeOf(g, s.done.first), due: due, tip: tip,
                late: due == nil || eta == nil ? 0 : eta! - due!,
                end: eta.map { max(tip, Double($0 + 1)) } ?? tip,
                eta: eta, done: s.done, ahead: s.ahead, gapFrom: gapFrom, hurdles: hurdles,
                ideas: offer.enumerated().map { i, p in
                    Step(key: "idea:\(i)", title: p.title, n: p.day.ordinal, size: TaskSize(minutes: p.minutes), done: false, task: nil)
                })
        }

        var ahead: [Ahead] = []
        var prevEnd = nowT
        for g in dated {
            let due = g.due!.ordinal
            let a = make(g, stepsOf(g), tip: Double(max(due + 1, NOW + 2)), due: due)
            ahead.append(a)
            prevEnd = max(prevEnd, a.end)
        }
        for g in undated {
            let s = stepsOf(g)
            let last = s.ahead.last?.n ?? NOW
            let a = make(g, s, tip: max(prevEnd + 14, Double(last + 14)), due: nil)
            ahead.append(a)
            prevEnd = a.tip
        }

        let reached: [Reached] = source.goals
            .filter { $0.reachedAt != nil }
            .map { g in
                let n = min(Self.dayOfTime(g.reachedAt!, or: NOW), NOW)
                let list = stepsOf(g).done.filter { $0.n <= n }
                return Reached(id: g.id, goal: g, made: min(madeOf(g, list.first), n), n: n, done: list)
            }
            .stableSorted { p, q in
                p.n != q.n ? Double(p.n - q.n) : p.goal.reachedAt! < q.goal.reachedAt! ? -1 : p.goal.reachedAt! > q.goal.reachedAt! ? 1 : 0
            }

        var by: [String: Line] = [:]
        for g in ahead { by[g.id] = .ahead(g) }
        for r in reached { by[r.id] = .reached(r) }

        // A line for every goal, from the day it was set to the day it leaves the map. They stand side by side: the one
        // that leaves first at the right (slot 0), so a line turns off to its goal without crossing another. A line that
        // starts after another has left can stand in its place.
        var lanes = (reached.map { Lane(id: $0.id, a: Double($0.made), b: Double($0.n) + 0.5, reached: true, slot: 0) }
            + ahead.map { Lane(id: $0.id, a: Double($0.made), b: $0.end, reached: false, slot: 0) })
            .stableSorted { p, q in p.b != q.b ? p.b - q.b : p.a - q.a }
        var slots = 0
        for i in lanes.indices {
            for j in 0..<i where lanes[j].b >= lanes[i].a { lanes[i].slot = max(lanes[i].slot, lanes[j].slot + 1) }
            slots = max(slots, lanes[i].slot + 1)
        }

        let queue = ahead.flatMap { g in g.ahead.map { Next(step: $0, goal: g.id) } }.stableSorted { Self.byDay($0.step, $1.step) }

        // What the days behind you took, by size: for the marks beside the calendar.
        var dayEfforts: [Int: Int] = [:]
        var weekEfforts: [Int: Int] = [:]
        var first = NOW
        for (n, list) in done {
            let e = list.reduce(0) { $0 + Self.effortOf($1) }
            dayEfforts[n] = e
            weekEfforts[Self.weekOf(n), default: 0] += e
            first = min(first, n)
        }

        var weeks: [String: [(a: Int, c: Int)]] = [:]
        for (id, line) in by {
            var out: [(a: Int, c: Int)] = []
            for s in line.done {
                let a = Self.weekOf(s.n)
                if let last = out.last, last.a == a { out[out.count - 1].c += 1 } else { out.append((a, 1)) }
            }
            weeks[id] = out
        }

        self.NOW = NOW
        self.nowT = nowT
        self.T0 = min(first, NOW - 7, lanes.map { Int($0.a) }.min() ?? Int.max)
        self.END = prevEnd + 42
        self.goals = ahead
        self.reached = reached
        self.by = by
        self.lanes = lanes
        self.slots = slots
        self.queue = queue
        self.ref = (Self.top(Array(dayEfforts.values)), Self.top(Array(weekEfforts.values)))
        self.done = done
        self.dayEfforts = dayEfforts
        self.weekEfforts = weekEfforts
        self.weeks = weeks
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
