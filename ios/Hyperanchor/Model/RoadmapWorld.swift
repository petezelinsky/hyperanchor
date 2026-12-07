import Foundation
import os

/// The Roadmap's days as one road (`M10.build` in the redesign's Roadmap board). Ahead of you: a strand for each goal
/// with a date, nearest first; each leaves in turn for its goal, the last is straight ahead. Behind you: the road you
/// walked, as wide as the effort of what got done there (every task has a size, XS to XXL). Built off the main thread
/// from what the stores hold, then only read.
///
/// Days are day numbers (`DayKey.ordinal`, days since 1970, the board's `dn`); a moment inside a day is a fraction of
/// one (`nowT`, where you stand inside today).
struct RoadmapWorld: Sendable {
    /// A task on the road (the board's item: `k` is its kind).
    struct Item: Sendable, Hashable {
        enum Kind: Sendable, Hashable {
            /// Done (on any day).
            case done
            /// Today, not done yet.
            case open
            /// Before today, never done.
            case left
            /// After today, still to do.
            case plan
        }

        var id: String
        var title: String
        var goal: String?
        var kind: Kind
        /// Its day.
        var n: Int
        /// How much it weighs on the road: 1 for XS–S, 2 for M–L, 3 for XL–XXL (an unsized task counts as an M).
        var weight: Int
        /// What it adds to the road's width when done: its size, 0…5 (an unsized task counts as an M).
        var effort: Int
        /// The size somebody gave it; nil when nobody did (it shows no tag and adds nothing to "effort N").
        var size: TaskSize?
    }

    /// A day and what is on it (the board's `days[n]`).
    struct Day: Sendable {
        var n: Int
        var list: [Item] = []
        var done = 0, open = 0, left = 0, plan = 0
        /// The effort of what got done: the road's width (`E`).
        var effort = 0
        /// The sizes of what got done that has a size: the "effort N" a stretch says.
        var sized = 0
    }

    /// A goal ahead, with a date: its strand, and where its ring stands (`tip`).
    struct Strand: Sendable, Hashable {
        var goal: String
        var name: String
        var due: Int
        var tip: Double
        /// "Apr 30 · 144 days"
        var sub: String
    }

    /// A goal reached: a disc on the road behind you.
    struct Reached: Sendable, Hashable {
        var goal: String
        var name: String
        var day: Int
        var tip: Double
        /// "Reached Nov 28"
        var sub: String
    }

    /// A month of the ruler.
    struct Month: Sendable, Hashable {
        /// Its first day, and the next month's.
        var t: Int, b: Int
        var name: String
        var m: Int, y: Int
        var jan: Bool
        /// Today is in it.
        var cur: Bool
    }

    /// A goal as the panel tells it.
    struct GoalInfo: Sendable, Hashable {
        var id: String
        var title: String
        var notes: String
        var due: Int?
        var reached: Int?
        /// Steps done before the first day the goal's steps are counted from (`Goal.doneBefore`), when the server says.
        var doneBefore: Int?
    }

    /// A stretch in numbers (`stats`).
    struct Stats: Sendable, Hashable {
        var done = 0, open = 0, left = 0, plan = 0
        /// The sizes of what got done ("effort N").
        var effort = 0
    }

    /// The effort of the days behind you, spread along the road (`spread`): a value for each day from the start to today,
    /// and the effort that fills the road (a hard stretch of this person's own year).
    struct Spread: Sendable {
        var e: [Double]
        var ref: Double
    }

    /// The first day of the road; today; the day after the last goal; past it, four weeks more.
    let T0: Int, NOW: Int, last: Int, END: Int
    /// Where you stand inside today: what is done lies behind you, what is left ahead.
    let nowT: Double
    /// The road doesn't begin here: there is more behind it than the map was given (more than a year), so it fades out
    /// instead of saying where it started.
    let truncated: Bool
    /// T0..<END, by `n - T0`.
    let days: [Day]
    /// The goals ahead with a date, nearest first.
    let strands: [Strand]
    /// The goals reached, latest first.
    let reached: [Reached]
    let months: [Month]
    let goals: [String: GoalInfo]
    /// The day the goals' steps are counted from (`GoalMath.from`): steps done before it are in `doneBefore`.
    let stepsFrom: Int
    let spreads: SpreadCache

    // MARK: Building

    /// What the Roadmap is drawn from.
    struct Source: Sendable {
        var today: DayKey
        /// The tasks loaded, any days (those outside the road are left out).
        var tasks: [TaskItem]
        var goals: [Goal]
        /// A day's tasks in the order the person keeps them (Settings → Task order).
        var sort: TaskSort = .manual
        /// How far back the road goes at most.
        var horizon = 365
        /// The person has tasks from before the horizon: the road is longer than the map shows.
        var older = false
    }

    init(_ source: Source) {
        let NOW = source.today.ordinal
        let horizon = NOW - source.horizon
        var byDay: [Int: [TaskItem]] = [:]
        var first = Int.max
        for t in source.tasks where t.date.ordinal >= horizon {
            byDay[t.date.ordinal, default: []].append(t)
            first = min(first, t.date.ordinal)
        }
        for g in source.goals {
            let made = g.createdDay.ordinal
            if made >= horizon && made <= NOW { first = min(first, made) }
            if let r = g.reachedDay?.ordinal, r >= horizon, r <= NOW { first = min(first, r) }
        }
        let T0 = first == Int.max ? NOW : min(first, NOW)
        let truncated = source.older || (first != Int.max && first - horizon < 7)
        let goals = source.goals.map { g in
            (goal: g, info: GoalInfo(id: g.id, title: g.title, notes: g.notes, due: g.due?.ordinal, reached: g.reachedDay?.ordinal, doneBefore: g.doneBefore))
        }
        var tasksByDay: [Int: [TaskItem]] = [:]
        for (n, list) in byDay {
            let manualAsAdded = source.sort.key == .manual && !list.contains { $0.position != nil }
            // The store keeps each day in creation order already, which is the manual order until something is moved.
            tasksByDay[n] = manualAsAdded ? list.sorted(by: TaskSorting.addedBefore) : TaskSorting.sorted(list, by: source.sort)
        }
        self.init(today: NOW, start: T0, truncated: truncated, tasks: tasksByDay, goals: goals.map { $0.info },
                  goalOrder: goals.map { ($0.goal.createdAt, $0.goal.id) }, stepsFrom: GoalMath.from(today: source.today).ordinal)
    }

    /// `tasks`: each day's tasks in the order the person keeps them. `goalOrder`: what decides between goals due the same
    /// day (when they were written down), in the order of `goals`.
    init(today NOW: Int, start T0: Int, truncated: Bool = false, tasks: [Int: [TaskItem]], goals: [GoalInfo],
         goalOrder: [(String, String)]? = nil, stepsFrom: Int? = nil) {
        let order = goalOrder ?? goals.map { ("", $0.id) }
        let ranked = zip(goals, order).map { $0 }
        let ahead = ranked.filter { $0.0.reached == nil && ($0.0.due ?? Int.min) >= NOW }
            .sorted { a, b in a.0.due! != b.0.due! ? a.0.due! < b.0.due! : a.1 < b.1 }
            .map(\.0)
        let last = ahead.last.map { $0.due! + 1 } ?? NOW + 60
        let END = last + 28
        self.T0 = T0
        self.NOW = NOW
        self.last = last
        self.END = END
        self.truncated = truncated
        self.stepsFrom = stepsFrom ?? NOW
        self.goals = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // ── days. Done first; today, what leads to a goal comes before the rest; before today what was never done is
        //    left open, after today it is planned.
        var days: [Day] = []
        days.reserveCapacity(max(0, END - T0))
        for n in T0..<max(T0, END) {
            var d = Day(n: n)
            let list = tasks[n] ?? []
            func item(_ t: TaskItem, _ kind: Item.Kind) -> Item {
                let size = t.size ?? .m
                return Item(id: t.id, title: t.title, goal: t.goalId, kind: kind, n: n, weight: size.weight, effort: size.effort, size: t.size)
            }
            var items = list.filter(\.done).map { item($0, .done) }
            let open = list.filter { !$0.done }
            if n == NOW {
                items += open.filter { $0.goalId != nil }.map { item($0, .open) } + open.filter { $0.goalId == nil }.map { item($0, .open) }
            } else {
                items += open.map { item($0, n < NOW ? .left : .plan) }
            }
            for t in items {
                switch t.kind {
                case .done:
                    d.done += 1
                    d.effort += t.effort
                    d.sized += t.size?.effort ?? 0
                case .open: d.open += 1
                case .left: d.left += 1
                case .plan: d.plan += 1
                }
            }
            d.list = items
            days.append(d)
        }
        self.days = days

        let td = NOW >= T0 && NOW < END ? days[NOW - T0] : Day(n: NOW)
        let nowT = Double(NOW) + Self.clamp((11 * Double(td.done) + 19) / (11 * Double(td.done + td.open) + 38), 0.1, 0.9)
        self.nowT = nowT

        // ── the goals ahead, nearest first, and the ones you reached
        strands = ahead.map { g in
            Strand(goal: g.id, name: g.title, due: g.due!, tip: max(Double(g.due! + 1), nowT + 2),
                   sub: Dates.short(DayKey(ordinal: g.due!)) + " · " + Dates.plural(g.due! - NOW, "day"))
        }
        reached = goals.compactMap { g -> Reached? in
            guard let r = g.reached, r >= T0, r <= NOW else { return nil }
            return Reached(goal: g.id, name: g.title, day: r, tip: min(Double(r + 1), nowT), sub: "Reached " + Dates.short(DayKey(ordinal: r)))
        }
        .enumerated().sorted { $0.element.day != $1.element.day ? $0.element.day > $1.element.day : $0.offset < $1.offset }.map(\.element)

        // ── the ruler's months, from well before the start to well after the end
        var months: [Month] = []
        var cursor = DayKey(ordinal: T0 - 70).startOfMonth
        while cursor.ordinal < END + 240 {
            let next = cursor.addingMonths(1)
            months.append(Month(t: cursor.ordinal, b: next.ordinal, name: Dates.months[cursor.month - 1], m: cursor.month, y: cursor.year,
                                jan: cursor.month == 1, cur: cursor.ordinal <= NOW && next.ordinal > NOW))
            cursor = next
        }
        self.months = months
        spreads = SpreadCache()
        spreads.prepare(self)
    }

    // MARK: Reading

    func day(_ n: Int) -> Day? { n >= T0 && n < END ? days[n - T0] : nil }

    /// The goals ahead of you, nearest first (`ahead`).
    var ahead: [Strand] { strands }

    /// A stretch in numbers, from `a` up to (not including) `b`.
    func stats(_ a: Int, _ b: Int) -> Stats {
        var q = Stats()
        var n = max(a, T0)
        while n < min(b, END) {
            let x = days[n - T0]
            q.done += x.done
            q.open += x.open
            q.left += x.left
            q.plan += x.plan
            q.effort += x.sized
            n += 1
        }
        return q
    }

    /// The nearest thing to do that leads to a goal (`nextStep`).
    func nextStep() -> Item? {
        guard NOW >= T0 else { return nil }
        for n in NOW..<max(NOW, END) {
            if let t = days[n - T0].list.first(where: { $0.goal != nil && ($0.kind == .open || $0.kind == .plan) }) { return t }
        }
        return nil
    }

    /// What is planned for a goal, nearest first (`todo`).
    func todo(_ goal: String, cap: Int = .max) -> [Item] {
        var out: [Item] = []
        guard NOW >= T0 else { return out }
        var n = NOW
        while n < END && out.count < cap {
            for t in days[n - T0].list where t.goal == goal && (t.kind == .open || t.kind == .plan) && out.count < cap { out.append(t) }
            n += 1
        }
        return out
    }

    /// What was done for a goal, latest first (`steps`).
    func steps(_ goal: String, cap: Int = .max) -> [Item] {
        var out: [Item] = []
        var n = min(NOW, END - 1)
        while n >= T0 && out.count < cap {
            for t in days[n - T0].list.reversed() where t.goal == goal && t.kind == .done && out.count < cap { out.append(t) }
            n -= 1
        }
        return out
    }

    /// How many steps a goal has had done in all: those before the first day its steps are counted from (as the
    /// server counts them for Goals), and the ones since.
    func stepsDone(_ goal: String) -> Int {
        let since = steps(goal).count { $0.n >= stepsFrom }
        let before = goals[goal]?.doneBefore ?? steps(goal).count { $0.n < stepsFrom }
        return before + since
    }

    // MARK: Today, close up

    /// The day you are in takes the room its tasks need: close up it is taller than the other days (`warp`), in days.
    func warp(_ z: Double) -> Double {
        let td = day(NOW)
        let n = Double(td.map { $0.done + $0.open } ?? 0)
        return Self.clamp((17 * (n + 38.0 / 11) + 14) / z - 1, 0, 1.2) * Self.smooth(68, 88, z)
    }

    /// A moment → its place on the stretched scale (`S`).
    func stretch(_ t: Double, _ e: Double) -> Double {
        let now = Double(NOW)
        if e == 0 || t <= now { return t }
        return t >= now + 1 ? t + e : now + (t - now) * (1 + e)
    }

    /// The other way (`back`).
    func unstretch(_ s: Double, _ e: Double) -> Double {
        let now = Double(NOW)
        if e == 0 || s <= now { return s }
        return s >= now + 1 + e ? s - e : now + (s - now) / (1 + e)
    }

    // MARK: The road's width

    /// The effort of the days behind you, spread along the road: a day's effort reaches about `sig` days to each side.
    func spread(_ sig: Double) -> Spread { spreads.spread(Self.spreadKey(sig), self) }

    static func spreadKey(_ sig: Double) -> Int { jsRound(log(sig) * 12) }

    fileprivate func computeSpread(_ key: Int) -> Spread {
        let s = exp(Double(key) / 12), r = Int(ceil(3 * s))
        let kernel = (-r...r).map { k in exp(-Double(k * k) / (2 * s * s)) }
        let top = max(T0, NOW)
        var e = [Double](repeating: 0, count: top - T0 + 1)
        var vals: [Double] = []
        vals.reserveCapacity(e.count)
        for n in T0...top {
            var v = 0.0, ws = 0.0
            for k in -r...r {
                let i = n + k
                if i < T0 || i > top { continue }
                let w = kernel[k + r]
                v += w * Double(i < END ? days[i - T0].effort : 0)
                ws += w
            }
            e[n - T0] = ws > 0 ? v / ws : 0
            if n < top { vals.append(e[n - T0]) }
        }
        vals.sort()
        let p95 = vals.isEmpty ? 1 : vals[min(vals.count - 1, Int(floor(Double(vals.count) * 0.95)))]
        return Spread(e: e, ref: max(1, p95))
    }

    // MARK: Helpers (as the board's)

    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : v > b ? b : v }

    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let k = clamp((x - a) / (b - a), 0, 1)
        return k * k * (3 - 2 * k)
    }

    /// JavaScript's `Math.round`: halves go up.
    static func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }
}

/// The spreads of a world, one for each distance: the ones zooming can reach are made with the world (off the main
/// thread); any other is made the first time it is asked for.
final class SpreadCache: Sendable {
    private let made = OSAllocatedUnfairLock<[Int: RoadmapWorld.Spread]>(initialState: [:])

    /// The distances from close up (a day: 0.6) to the furthest a phone can zoom out (40 days).
    fileprivate func prepare(_ world: RoadmapWorld) {
        let all = Dictionary(uniqueKeysWithValues: (-7...45).map { ($0, world.computeSpread($0)) })
        made.withLock { $0 = all }
    }

    fileprivate func spread(_ key: Int, _ world: RoadmapWorld) -> RoadmapWorld.Spread {
        if let s = made.withLock({ $0[key] }) { return s }
        let s = world.computeSpread(key)
        made.withLock { $0[key] = s }
        return s
    }
}
