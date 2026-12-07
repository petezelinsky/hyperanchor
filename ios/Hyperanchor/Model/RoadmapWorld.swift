import Foundation
import os

/// The Roadmap's model (`buildWorld` in src/components/roadmap/world.ts): your days as one road. Ahead it runs up from
/// where you stand, a strand for every goal, and each strand leaves for its goal in turn. Behind you is what the days
/// took: the road is as wide as the effort of what got done there (a task's size, XS to XXL; a task nobody sized counts
/// as S). Built off the main thread from what the stores hold, then only read.
///
/// Days are day numbers (`DayKey.ordinal`, days since 1970), so a moment can be a fraction of one: 20.5 is the middle of
/// day 20 (`nowT`, where you stand inside today).
struct RoadmapWorld: Sendable {
    /// What became of a task: done; still open today; left open on a day behind you; planned for a day ahead.
    struct Item: Sendable, Hashable {
        enum Kind: Sendable, Hashable { case done, open, left, plan }

        var id: String
        var title: String
        /// The goal it leads to, when that goal is known.
        var goal: String?
        var kind: Kind
        /// The size somebody gave it; nil when nobody did.
        var size: TaskSize?
        /// Its effort: its size, 0 (XS) to 5 (XXL); a task nobody sized counts as S (1).
        var e: Int
        /// Its day.
        var n: Int
    }

    /// A day and what it held.
    struct Day: Sendable {
        var n: Int
        var list: [Item] = []
        var done = 0, open = 0, left = 0, plan = 0
        /// The effort of what got done (`E`): the road's width there.
        var E = 0
    }

    /// A goal ahead: its strand ends at `tip`, the end of its due day (or a little ahead of you, when that has passed).
    struct Strand: Sendable, Hashable {
        var goal: String
        var name: String
        var tip: Double
        /// Its due day; nil for "no rush".
        var due: Int?
        /// "Apr 30 · 144 days", "Dec 1 · Overdue", "No rush"
        var sub: String
        var late: Bool
    }

    /// A goal reached: a disc on the road behind you, at the day it was reached.
    struct Reached: Sendable, Hashable {
        var goal: String
        var name: String
        var tip: Double
        /// "Reached Nov 28"
        var sub: String
    }

    /// The next thing to do that leads to a goal: a task, or else a step the AI suggested.
    enum Next: Sendable, Hashable {
        case task(Item)
        case step(GoalStep, n: Int)

        /// The goal it leads to.
        var goal: String? {
            switch self {
            case .task(let t): t.goal
            case .step(let s, _): s.goalId
            }
        }

        /// The task or the step, by its id.
        var id: String {
            switch self {
            case .task(let t): t.id
            case .step(let s, _): s.id
            }
        }
    }

    /// A stretch in numbers.
    struct Stats: Sendable, Hashable {
        var done = 0, open = 0, left = 0, plan = 0
        /// The effort of what got done.
        var eff = 0
    }

    /// A goal's steps: done, and still to do (open today or planned).
    struct Count: Sendable, Hashable {
        var done = 0, todo = 0
    }

    /// The effort of the days behind you, spread along the road: a value for each day from the start to today, and the
    /// effort that fills the road (a hard stretch of this person's own year).
    struct Spread: Sendable {
        var e: [Double]
        var ref: Double
    }

    /// What the road is built from.
    struct Source: Sendable {
        var today: DayKey
        /// Every task loaded (the page loads a year back and a year ahead).
        var tasks: [TaskItem]
        /// Every goal, oldest first (the reached ones too).
        var goals: [Goal]
        /// The steps the AI suggested for goals this week (on offer, not yet tasks).
        var steps: [GoalStep] = []
    }

    /// The first day of the road; today; the day after the last goal (`last`); past it, four weeks more (`END`).
    let T0: Int, NOW: Int, last: Int, END: Int
    /// Where you stand inside today: what is done lies behind you, what is left ahead.
    let nowT: Double
    /// T0..<END, by `n - T0`.
    let days: [Day]
    /// The goals ahead, nearest first: the dated ones by their date, then the ones with no date.
    let strands: [Strand]
    /// The goals reached, latest first.
    let reached: [Reached]
    let goals: [String: Goal]
    let next: Next?
    /// The nearest goal with a date still ahead.
    let dest: Strand?
    private let counts: [String: Count]
    let spreads: SpreadCache

    // MARK: Building

    init(_ source: Source) {
        let today = source.today
        let NOW = today.ordinal
        var byId: [String: Goal] = [:]
        for g in source.goals where byId[g.id] == nil { byId[g.id] = g }
        let open = source.goals.filter { !$0.reached }

        // ── the tasks, day by day
        var at: [Int: [TaskItem]] = [:]
        var first = NOW
        for t in source.tasks {
            let n = t.date.ordinal
            at[n, default: []].append(t)
            first = min(first, n)
        }

        // ── the goals you reached: on the road behind you, at their day, the latest first
        let reachedGoals = source.goals.enumerated()
            .filter { $0.element.reached }
            .sorted { a, b in a.element.reachedAt! != b.element.reachedAt! ? a.element.reachedAt! > b.element.reachedAt! : a.offset < b.offset }
            .map(\.element)
        for g in reachedGoals { if let d = g.reachedDay?.ordinal { first = min(first, d) } }
        // The road starts with the first thing on it, at most two years back.
        let T0 = min(max(first, NOW - 730), NOW)

        // ── where you stand inside today: what is done lies behind you, what is left ahead, and both need room
        let todayTasks = at[NOW] ?? []
        let tDone = todayTasks.count { $0.done }
        let tOpen = todayTasks.count - tDone
        let nowT = Double(NOW) + Self.clamp((11 * Double(tDone) + 19) / (11 * Double(tDone + tOpen) + 38), 0.1, 0.9)

        // ── the goals ahead, nearest first. A goal whose day has passed stands just ahead of you; one with no date ("no
        //    rush") after the dated ones, two weeks apart, straight ahead at the end.
        let dated = open.enumerated().filter { $0.element.due != nil }.sorted { a, b in
            let x = a.element, y = b.element
            if x.due! != y.due! { return x.due! < y.due! }
            return x.createdAt != y.createdAt ? x.createdAt < y.createdAt : a.offset < b.offset
        }.map(\.element)
        let free = open.enumerated().filter { $0.element.due == nil }.sorted { a, b in
            a.element.createdAt != b.element.createdAt ? a.element.createdAt < b.element.createdAt : a.offset < b.offset
        }.map(\.element)
        var strands: [Strand] = []
        var prev = nowT + 1.5
        for g in dated {
            let due = g.due!.ordinal
            let tip = max(Double(due + 1), nowT + 2, prev + 0.5)
            let left = due - NOW
            let when = left > 0 ? Dates.plural(left, "day") : left == 0 ? "Today" : "Overdue"
            strands.append(Strand(goal: g.id, name: g.title, tip: tip, due: due, sub: RoadmapWords.dueShort(g, today: today) + " · " + when,
                                  late: left < 0))
            prev = tip
        }
        var far = max(prev, nowT + 21)
        for g in free {
            far += 14
            strands.append(Strand(goal: g.id, name: g.title, tip: far, due: nil, sub: "No rush", late: false))
        }
        let reached = reachedGoals.compactMap { g -> Reached? in
            guard let d = g.reachedDay?.ordinal, let at = g.reachedAt else { return nil }
            return Reached(goal: g.id, name: g.title, tip: min(Double(d + 1), nowT), sub: "Reached " + RoadmapWords.reachedOn(at, today: today))
        }
        let last = strands.last.map { Int($0.tip.rounded(.up)) } ?? NOW + 60
        let END = last + 28

        // ── the days from the start to the end, each with what it held, in the person's own order
        var days: [Day] = []
        days.reserveCapacity(END - T0)
        for n in T0..<END {
            var d = Day(n: n)
            for t in Self.inOrder(at[n] ?? []) {
                let kind: Item.Kind = t.done ? .done : n > NOW ? .plan : n == NOW ? .open : .left
                let goal = t.goalId.flatMap { byId[$0] == nil ? nil : $0 }
                let e = t.size?.rawValue ?? 1
                d.list.append(Item(id: t.id, title: t.title, goal: goal, kind: kind, size: t.size, e: e, n: n))
                switch kind {
                case .done:
                    d.done += 1
                    d.E += e
                case .open: d.open += 1
                case .left: d.left += 1
                case .plan: d.plan += 1
                }
            }
            days.append(d)
        }

        var counts: [String: Count] = [:]
        for d in days {
            for t in d.list {
                guard let g = t.goal else { continue }
                if t.kind == .done { counts[g, default: Count()].done += 1 } else if t.kind != .left { counts[g, default: Count()].todo += 1 }
            }
        }

        // ── the next step: the nearest task ahead that leads to a goal still open; else the nearest step the AI suggested
        let openIds = Set(open.map(\.id))
        var next: Next?
        search: for n in NOW..<END {
            for t in days[n - T0].list where t.goal.map(openIds.contains) == true && (t.kind == .open || t.kind == .plan) {
                next = .task(t)
                break search
            }
        }
        if next == nil {
            let step = source.steps.enumerated()
                .filter { $0.element.state == .new && openIds.contains($0.element.goalId) && $0.element.day.ordinal >= NOW }
                .min { a, b in a.element.day != b.element.day ? a.element.day < b.element.day : a.offset < b.offset }?.element
            if let step { next = .step(step, n: step.day.ordinal) }
        }

        self.T0 = T0
        self.NOW = NOW
        self.last = last
        self.END = END
        self.nowT = nowT
        self.days = days
        self.strands = strands
        self.reached = reached
        self.goals = byId
        self.next = next
        self.dest = strands.first { $0.due.map { $0 > NOW } ?? false }
        self.counts = counts
        spreads = SpreadCache()
        spreads.prepare(self)
    }

    /// A day's tasks in the person's own order (`placeOf`): where each was moved to, or when it was written down.
    private static func inOrder(_ list: [TaskItem]) -> [TaskItem] {
        guard list.count > 1 else { return list }
        return list.map { (place: place(of: $0), task: $0) }
            .sorted { a, b in a.place != b.place ? a.place < b.place : TaskSorting.addedBefore(a.task, b.task) }
            .map(\.task)
    }

    /// `TaskSorting.place(of:)`, read quickly from the server's own form of a moment ("2026-12-07T09:41:00.000Z"): a
    /// year of tasks is read on every new road.
    static func place(of task: TaskItem) -> Double {
        if let p = task.position { return p }
        return fastMilliseconds(task.createdAt) ?? TaskSorting.milliseconds(task.createdAt)
    }

    private static func fastMilliseconds(_ iso: String) -> Double? {
        let u = Array(iso.utf8)
        guard u.count == 20 || u.count == 24, u[4] == 45, u[7] == 45, u[10] == 84, u[13] == 58, u[16] == 58, u.last == 90 else { return nil }
        func num(_ a: Int, _ b: Int) -> Int? {
            var v = 0
            for i in a..<b {
                let c = Int(u[i]) - 48
                guard c >= 0 && c <= 9 else { return nil }
                v = v * 10 + c
            }
            return v
        }
        guard let y = num(0, 4), let mo = num(5, 7), let d = num(8, 10), let h = num(11, 13), let mi = num(14, 16), let s = num(17, 19),
              (1...12).contains(mo), (1...31).contains(d) else { return nil }
        var ms = 0
        if u.count == 24 {
            guard u[19] == 46, let f = num(20, 23) else { return nil }
            ms = f
        }
        let day = DayKey(year: y, month: mo, day: d).ordinal
        return Double(((day * 24 + h) * 60 + mi) * 60 + s) * 1000 + Double(ms)
    }

    // MARK: Reading

    func day(_ n: Int) -> Day { n >= T0 && n < END ? days[n - T0] : Day(n: n) }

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
            q.eff += x.E
            n += 1
        }
        return q
    }

    /// What is planned for a goal, nearest first (open today, then ahead).
    func todo(_ goal: String, cap: Int) -> [Item] {
        var out: [Item] = []
        var n = NOW
        while n < END && out.count < cap {
            for t in days[n - T0].list where t.goal == goal && (t.kind == .open || t.kind == .plan) && out.count < cap { out.append(t) }
            n += 1
        }
        return out
    }

    /// What was done for a goal, latest first.
    func steps(_ goal: String, cap: Int) -> [Item] {
        var out: [Item] = []
        var n = END - 1
        while n >= T0 && out.count < cap {
            for t in days[n - T0].list.reversed() where t.goal == goal && t.kind == .done && out.count < cap { out.append(t) }
            n -= 1
        }
        return out
    }

    func count(_ goal: String) -> Count { counts[goal] ?? Count() }

    // MARK: Today, close up

    /// The day you are in takes the room its tasks need: close up it is taller than the other days, so today is never the
    /// crowded one (`warp`): how much taller, in days.
    func warp(_ z: Double) -> Double {
        let td = day(NOW)
        let n = Double(td.done + td.open)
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
        var e = [Double](repeating: 0, count: NOW - T0 + 1)
        var vals: [Double] = []
        vals.reserveCapacity(e.count)
        for n in T0...NOW {
            var v = 0.0, ws = 0.0
            // at the ends: only the days there are
            for i in max(T0, n - r)...min(NOW, n + r) {
                let w = kernel[i - n + r]
                v += w * Double(days[i - T0].E)
                ws += w
            }
            e[n - T0] = ws > 0 ? v / ws : 0
            if n < NOW { vals.append(e[n - T0]) }
        }
        vals.sort()
        let p95 = vals.isEmpty ? 1 : vals[Int((Double(vals.count) * 0.95).rounded(.down))]
        return Spread(e: e, ref: max(1, p95))
    }

    // MARK: Helpers (as the web's)

    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { v < a ? a : v > b ? b : v }

    /// 0 below a, 1 above b, and an S between.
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

    /// The distances from the closest zoom (0.6 of a day) to the furthest (60 days).
    fileprivate func prepare(_ world: RoadmapWorld) {
        let all = Dictionary(uniqueKeysWithValues: (-7...50).map { ($0, world.computeSpread($0)) })
        made.withLock { $0 = all }
    }

    fileprivate func spread(_ key: Int, _ world: RoadmapWorld) -> RoadmapWorld.Spread {
        if let s = made.withLock({ $0[key] }) { return s }
        let s = world.computeSpread(key)
        made.withLock { $0[key] = s }
        return s
    }
}
