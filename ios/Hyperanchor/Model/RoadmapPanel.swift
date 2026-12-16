import Foundation

/// Claude's steps for where a goal's plan runs out ("Plan next steps" in the panel, `Plan` in usePlans.ts): asking, the
/// steps on offer, or why there are none.
enum RoadmapPlan: Sendable, Hashable {
    case think
    case offer([PlanIdea])
    case error(String)

    var ideas: [PlanIdea]? { if case .offer(let ideas) = self { ideas } else { nil } }

    /// Why there are none, in a sentence (the web's `PROBLEMS`).
    static func problem(_ failure: AIFailure) -> String {
        switch failure {
        case .limit: "That’s all of today’s AI tokens. More tomorrow."
        case .busy: "Claude is busy right now. Try again in a moment."
        case .offline: "You’re offline. Try again when you’re back."
        default: "Claude couldn’t plan these weeks. Try again."
        }
    }
}

/// What the panel says about what is open (src/components/roadmap/panelWords.ts): a goal ahead (when it is likely to be
/// reached, then what needs you: where its plan runs out, what is ahead by date with anything in the way, and what is
/// done), a goal reached, or a week behind you.
struct RoadmapPanel: Sendable, Hashable {
    /// A row of the list: a heading, a task (a step), something in the way, or the rest of a long list.
    enum Row: Sendable, Hashable, Identifiable {
        case head(key: String, t: String, n: String)
        case task(Item)
        case obstacle(key: String, h: RoadmapWorld.Hurdle, when: String, fix: String)
        case more(key: String, t: String)

        var id: String {
            switch self {
            case .head(let key, _, _), .obstacle(let key, _, _, _), .more(let key, _): key
            case .task(let t): t.key
            }
        }
    }

    struct Item: Sendable, Hashable {
        var key: String
        var t: String
        var meta: String
        var done: Bool
        var size: TaskSize?
        /// The task itself (nil for a step Claude suggests).
        var task: TaskItem?
    }

    /// A week of a goal: the steps done and planned in it, whether it is this week, open, or has something in the way.
    struct Bar: Sendable, Hashable {
        var a: Int
        var d: Int
        var p: Int
        var now: Bool
        var gap: Bool
        var ob: Bool
    }

    /// Where a goal's plan runs out, and Claude's steps for it while they are on offer.
    struct Gap: Sendable, Hashable {
        var t: String
        var sub: String
        var ideas: [Item]
    }

    struct Strip: Sendable, Hashable {
        var bars: [Bar]
        var from: String
        var mid: String
        var to: String
    }

    var over: String
    var title: String
    var sum: String
    /// When a goal with a date is likely to be reached.
    var fore: Fore?
    var why: String
    var strip: Strip?
    var gap: Gap?
    var rows: [Row]
    var empty: String
    /// The arrows' names: from goal to goal, or from week to week.
    var prev: String
    var next: String

    struct Fore: Sendable, Hashable {
        var t: String
        var late: Bool
    }

    private static let doneShown = 6
    private static let reachedShown = 12

    private static func untitled(_ t: String) -> String { t.isEmpty ? "Untitled" : t }
    private static func count(_ n: Int, _ one: String, _ other: String) -> String { RoadmapWords.count(n, one, other) }

    private static func taskRow(_ s: RoadmapWorld.Step, _ meta: String) -> Item {
        Item(key: "s:\(s.key)", t: untitled(s.title), meta: meta, done: s.done, size: s.size, task: s.task)
    }

    /// Done, the newest first: a few, and how many more.
    private static func doneRows(_ list: [RoadmapWorld.Step], _ shown: Int, _ NOW: Int) -> [Row] {
        guard !list.isEmpty else { return [] }
        var rows: [Row] = [.head(key: "h:done", t: "Done", n: GoalWords.number(list.count))]
        for s in list.suffix(shown).reversed() { rows.append(.task(taskRow(s, RoadmapWords.shortDay(s.n, now: NOW)))) }
        if list.count > shown { rows.append(.more(key: "more", t: count(list.count - shown, "and {n} more", "and {n} more"))) }
        return rows
    }

    /// The goal week by week, from the week it was set to the week it ends.
    private static func bars(_ W: RoadmapWorld, _ line: RoadmapWorld.Line, to: Double) -> [Bar] {
        var out: [Bar] = []
        let g = line.ahead
        func count(_ list: [Int], _ a: Int) -> Int { list.reduce(0) { $0 + ($1 >= a && $1 < a + 7 ? 1 : 0) } }
        var a = RoadmapWorld.weekOf(line.made)
        while Double(a) <= to {
            let p = g.map { count($0.ahead.map(\.n), a) } ?? 0
            let gapFrom = g?.gapFrom
            out.append(Bar(
                a: a, d: count(line.done.map(\.n), a), p: p, now: W.NOW >= a && W.NOW < a + 7,
                gap: gapFrom != nil && a + 6 > gapFrom! && a + 6 >= W.NOW && p == 0,
                ob: g.map { count($0.hurdles.map(\.n), a) > 0 } ?? false))
            a += 7
        }
        return out
    }

    /// The stretch with nothing planned: since when, and what Claude has to say about it.
    private static func gapOf(_ g: RoadmapWorld.Ahead, _ NOW: Int, _ plan: RoadmapPlan?) -> Gap? {
        guard let gapFrom = g.gapFrom else { return nil }
        let t = g.ahead.isEmpty ? "Nothing planned yet" : "Nothing planned after \(RoadmapWords.shortDay(gapFrom, now: NOW))"
        if case .offer? = plan, !g.ideas.isEmpty {
            return Gap(
                t: t,
                sub: g.due == nil
                    ? count(g.ideas.count, "Claude suggests {n} step for the next weeks", "Claude suggests {n} steps for the next weeks")
                    : count(g.ideas.count, "Claude suggests {n} step for the last weeks", "Claude suggests {n} steps for the last weeks"),
                ideas: g.ideas.map { taskRow($0, RoadmapWords.relDay($0.n, now: NOW)) })
        }
        if case .error(let problem)? = plan { return Gap(t: t, sub: problem, ideas: []) }
        let weeks = max(1, Int(RoadmapGeometry.jsRound((g.tip - 1 - Double(gapFrom)) / 7)))
        return Gap(t: t, sub: g.due == nil ? "No date, so no rush. A few steps keep it moving."
                       : count(weeks, "{n} week left without a step", "{n} weeks left without a step"),
                   ideas: [])
    }

    /// What is due, in words: "By January 20 · 36 days left", "Around June · 197 days left", "No date · no rush".
    private static func dueSum(_ g: RoadmapWorld.Ahead, _ today: DayKey, _ NOW: Int) -> String {
        guard let due = g.due else { return "No date · no rush" }
        let left = due - NOW
        let when = left > 0 ? count(left, "{n} day left", "{n} days left") : left == 0 ? "Due today" : "Overdue"
        return GoalWords.dueLong(GoalMath.Due(of: g.goal), today: today) + " · " + when
    }

    /// The order the arrows go in: the goals ahead, then the goals reached, the latest first.
    static func goalOrder(_ W: RoadmapWorld) -> [String] { W.goals.map(\.id) + W.reached.reversed().map(\.id) }

    /// Everything the panel says about what is open (nil when it is gone).
    static func of(_ W: RoadmapWorld, _ sel: RoadmapGeometry.Sel, today: DayKey, plan: RoadmapPlan?) -> RoadmapPanel? {
        let NOW = W.NOW
        if case .week(let a) = sel {
            let q = RoadmapWords.weekOfWork(W, a)
            var rows: [Row] = []
            for d in q.days {
                rows.append(.head(key: "h:\(d.n)", t: Dates.long(DayKey(ordinal: d.n)), n: GoalWords.number(d.tasks.count)))
                for t in d.tasks {
                    rows.append(.task(Item(key: "s:\(t.id)", t: untitled(t.title), meta: RoadmapWords.goalName(W, t.goalId), done: true,
                                           size: t.size, task: t)))
                }
            }
            return RoadmapPanel(
                over: "Week",
                title: RoadmapWords.weekSpan(a, now: NOW),
                sum: count(q.all.count, "{n} task done", "{n} tasks done")
                    + (q.steps.isEmpty ? "" : " · " + count(q.steps.count, "{n} step toward goals", "{n} steps toward goals")),
                fore: nil, why: "", strip: nil, gap: nil, rows: rows,
                empty: !q.all.isEmpty ? "" : a == RoadmapWorld.weekOf(NOW) ? "Nothing done yet this week." : "Nothing was done that week.",
                prev: "Previous week", next: "Next week")
        }
        guard let id = sel.goal, let line = W.by[id] else { return nil }
        let why = line.goal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        switch line {
        case .reached(let r):
            let steps = count(r.done.count, "{n} step done", "{n} steps done")
            return RoadmapPanel(
                over: "Goal reached", title: r.goal.title,
                sum: "Reached · \(RoadmapWords.shortDay(r.n, now: NOW)) · " + steps,
                fore: nil, why: why,
                strip: Strip(bars: bars(W, line, to: Double(r.n)), from: RoadmapWords.shortDay(r.made, now: NOW), mid: steps,
                             to: RoadmapWords.shortDay(r.n, now: NOW)),
                gap: nil, rows: doneRows(r.done, reachedShown, NOW),
                empty: r.done.isEmpty ? "No steps were tied to it." : "",
                prev: "Previous goal", next: "Next goal")
        case .ahead(let g):
            let fc = RoadmapWords.fore(g, now: NOW, today: today)
            // Ahead, by date: the steps planned, and what stands in the way between them.
            var ahead: [Row] = []
            let list = (g.ahead.map { (n: Double($0.n), s: Optional($0), h: RoadmapWorld.Hurdle?.none) }
                + g.hurdles.map { (n: Double($0.n) - 0.1, s: RoadmapWorld.Step?.none, h: Optional($0)) })
                .stableSorted { $0.n - $1.n }
            if !list.isEmpty {
                ahead.append(.head(key: "h:ahead", t: "Ahead", n: g.ahead.isEmpty ? "" : count(g.ahead.count, "{n} step", "{n} steps")))
            }
            for x in list {
                if let s = x.s {
                    ahead.append(.task(taskRow(s, RoadmapWords.relDay(s.n, now: NOW))))
                } else if let h = x.h {
                    ahead.append(.obstacle(key: "o:\(h.id)", h: h, when: RoadmapWords.shortDay(h.n, now: NOW),
                                           fix: h.fix.map { "\($0.title) · \(RoadmapWords.shortDay($0.date.ordinal, now: NOW))" } ?? ""))
                }
            }
            let gap = gapOf(g, NOW, plan)
            let rows = ahead + doneRows(g.done, doneShown, NOW)
            let order = (W.goals.firstIndex { $0.id == g.id } ?? -1) + 1
            return RoadmapPanel(
                over: "Goal \(GoalWords.number(order)) of \(GoalWords.number(W.goals.count))",
                title: g.goal.title,
                sum: dueSum(g, today, NOW),
                fore: g.due == nil ? nil : Fore(t: fc.late ? "About \(fc.when) · \(fc.fore)" : "On time", late: fc.late),
                why: why,
                strip: Strip(
                    bars: bars(W, line, to: max(g.end - 1, Double(NOW))),
                    from: RoadmapWords.shortDay(g.made, now: NOW),
                    // Where it takes two lines, the dot stays at the end of the first.
                    mid: count(g.done.count, "{n} step done", "{n} steps done") + "\u{00a0}· " + count(g.ahead.count, "{n} planned", "{n} planned"),
                    to: g.due.map { RoadmapWords.shortDay($0, now: NOW) } ?? "No date"),
                gap: gap, rows: rows,
                empty: rows.isEmpty && gap == nil ? "Nothing planned yet" : "",
                prev: "Previous goal", next: "Next goal")
        }
    }
}
