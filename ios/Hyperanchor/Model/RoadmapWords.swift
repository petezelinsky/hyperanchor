import Foundation

/// What the Roadmap says (src/components/roadmap/words.ts), word for word: the days and spans, when a goal is likely to
/// be reached, and the card beside what is pointed at.
enum RoadmapWords {
    private static func yearIf(_ n: Int, _ now: Int) -> String {
        let y = DayKey(ordinal: n).year
        return y != DayKey(ordinal: now).year ? ", \(y)" : ""
    }

    /// "1 step", "3 steps", with the number as the language writes it (`trn`).
    static func count(_ n: Int, _ one: String, _ other: String) -> String {
        (n == 1 ? one : other).replacingOccurrences(of: "{n}", with: GoalWords.number(n))
    }

    /// "Dec 10", with the year when it isn't this one.
    static func shortDay(_ n: Int, now: Int) -> String { Dates.short(DayKey(ordinal: n)) + yearIf(n, now) }
    /// "Thursday, December 10", with the year when it isn't this one.
    static func longDay(_ n: Int, now: Int) -> String { Dates.long(DayKey(ordinal: n)) + yearIf(n, now) }

    /// A day as a step says it: "Today", "Tomorrow", "Yesterday", the weekday within the week ahead, else "Thu, Dec 10".
    static func relDay(_ n: Int, now: Int) -> String {
        if let rel = Dates.relative(DayKey(ordinal: n), today: DayKey(ordinal: now)) { return rel }
        if n > now && n - now < 7 { return Dates.dayName(DayKey(ordinal: n)) }
        return Dates.medium(DayKey(ordinal: n)) + yearIf(n, now)
    }

    /// The days in view, as the bar says them: "Nov 18 – Dec 26", "Aug – Dec 2026", "May 2026 – Sep 2027".
    static func spanLabel(_ a: Double, _ b: Double, now: Int) -> String {
        guard b > a else { return "" }
        let f = Int(a.rounded(.down)), l = Int(b.rounded(.up)) - 1
        let x = DayKey(ordinal: f), y = DayKey(ordinal: l)
        if b - a <= 45 { return Dates.shortRange(x, y, thisYear: DayKey(ordinal: now).year) }
        let short = Dates.monthsShort
        if x.year == y.year {
            return (x.month == y.month ? Dates.months[x.month - 1] : "\(short[x.month - 1]) – \(short[y.month - 1])") + " \(x.year)"
        }
        return "\(short[x.month - 1]) \(x.year) – \(short[y.month - 1]) \(y.year)"
    }

    /// A week by its days: "Nov 30 – Dec 6".
    static func weekSpan(_ a: Int, now: Int) -> String {
        Dates.shortRange(DayKey(ordinal: a), DayKey(ordinal: a + 6), thisYear: DayKey(ordinal: now).year)
    }

    /// A size in words: "XL, half a day".
    private static func sizeWords(_ size: TaskSize) -> String { "\(size.tag), \(size.time)" }

    /// How late a goal is likely to be: "5 days late", "3 weeks late", "a month late", "2 months late".
    private static func lateWords(_ d: Int) -> String {
        if d < 14 { return count(d, "{n} day late", "{n} days late") }
        if d < 28 { return count(Int(RoadmapGeometry.jsRound(Double(d) / 7)), "{n} week late", "{n} weeks late") }
        if d < 45 { return "a month late" }
        return count(Int(RoadmapGeometry.jsRound(Double(d) / 30)), "{n} month late", "{n} months late")
    }

    /// When a goal is likely to be reached, and whether that is on time.
    struct Fore: Sendable, Hashable, Decodable {
        var when: String
        var fore: String
        var late: Bool
    }

    /// "~ Jun · on time", "Jul 15 · 3 weeks late", "No date · no rush".
    static func fore(_ g: RoadmapWorld.Ahead, now: Int, today: DayKey) -> Fore {
        if g.due == nil { return Fore(when: "No date", fore: "no rush", late: false) }
        if g.late != 0, let eta = g.eta { return Fore(when: shortDay(eta, now: now), fore: lateWords(g.late), late: true) }
        return Fore(when: GoalWords.dueShort(GoalMath.Due(of: g.goal), today: today), fore: "on time", late: false)
    }

    /// How far the plan reaches: "Planned all the way · 7 steps", "Planned to May 20, then open", "Nothing planned yet".
    private static func planLine(_ g: RoadmapWorld.Ahead, now: Int) -> String {
        guard let last = g.ahead.last else { return g.gapFrom != nil ? "Nothing planned yet" : "" }
        if g.gapFrom == nil { return "Planned all the way · " + count(g.ahead.count, "{n} step", "{n} steps") }
        return "Planned to \(shortDay(last.n, now: now)), then open"
    }

    /// What got done in a week (its first day `a`), the newest day first; and the goals' steps among it.
    static func weekOfWork(_ W: RoadmapWorld, _ a: Int) -> (days: [(n: Int, tasks: [TaskItem])], all: [TaskItem], steps: [TaskItem]) {
        var days: [(n: Int, tasks: [TaskItem])] = []
        var n = min(a + 6, W.NOW)
        while n >= a {
            if !W.doneOn(n).isEmpty { days.append((n, W.doneOn(n))) }
            n -= 1
        }
        let all = days.flatMap(\.tasks)
        return (days, all, all.filter { $0.goalId.map { W.by[$0] != nil } ?? false })
    }

    /// A goal's name, for a task tied to it.
    static func goalName(_ W: RoadmapWorld, _ id: String?) -> String { id.flatMap { W.by[$0]?.goal.title } ?? "" }

    /// A row of a card: a step (`s`), one done (`d`), something in the way (`ob`), or what Claude suggests (`fix`).
    struct CardRow: Sendable, Hashable, Decodable {
        var k: String
        var t: String
        var n: String
    }

    struct Card: Sendable, Hashable, Decodable {
        var over: String
        var title: String
        var fc: Fore?
        var sum: String
        var rows: [CardRow]
    }

    private static func untitled(_ t: String) -> String { t.isEmpty ? "Untitled" : t }

    /// What the card beside a thing pointed at says.
    static func card(_ W: RoadmapWorld, _ m: RoadmapMark, today: DayKey) -> Card? {
        let NOW = W.NOW
        if case .week(let a, _) = m {
            let q = weekOfWork(W, a)
            return Card(
                over: "Week · " + weekSpan(a, now: NOW),
                title: count(q.all.count, "{n} task done", "{n} tasks done"),
                fc: nil,
                sum: q.steps.isEmpty ? "No goal steps that week" : count(q.steps.count, "{n} step toward goals", "{n} steps toward goals"),
                rows: q.steps.prefix(3).map { CardRow(k: "d", t: untitled($0.title), n: goalName(W, $0.goalId)) })
        }
        guard let line = W.by[m.goal ?? ""] else { return nil }
        let title = line.goal.title
        switch m {
        case .step(_, let s, _, _):
            let idea = s.task == nil
            return Card(
                over: idea ? "Suggested · " + longDay(s.n, now: NOW) : s.done ? "Done · " + longDay(s.n, now: NOW) : longDay(s.n, now: NOW),
                title: untitled(s.title),
                fc: nil,
                sum: idea ? "Not on your plan yet" : s.size.map { "\(title) · \(sizeWords($0))" } ?? title,
                rows: [])
        case .obstacle(_, let h, _, _):
            let rows: [CardRow] = if let fix = h.fix { [CardRow(k: "s", t: "Planned: " + fix.title, n: "")] }
                else if !h.o.step.isEmpty { [CardRow(k: "fix", t: "Claude suggests: " + h.o.step, n: "")] }
                else { [] }
            return Card(over: "On the way · " + longDay(h.n, now: NOW), title: h.o.title, fc: nil, sum: h.o.why, rows: rows)
        default:
            break
        }
        switch line {
        case .reached(let r):
            return Card(over: "Reached · " + shortDay(r.n, now: NOW), title: title, fc: nil,
                        sum: count(r.done.count, "{n} step done", "{n} steps done"), rows: [])
        case .ahead(let g):
            // A goal ahead: what happened, when it is likely to be reached, what is next, and what Claude sees or suggests.
            var rows: [CardRow] = []
            let ob = g.hurdles.first { $0.fix == nil }
            for s in g.ahead.prefix(ob != nil ? 2 : 3) { rows.append(CardRow(k: "s", t: untitled(s.title), n: relDay(s.n, now: NOW))) }
            if let ob {
                rows.append(CardRow(k: "ob", t: ob.o.title, n: shortDay(ob.n, now: NOW)))
                if !ob.o.step.isEmpty { rows.append(CardRow(k: "fix", t: "Claude suggests: " + ob.o.step, n: "")) }
            } else if !g.ideas.isEmpty {
                rows.append(CardRow(k: "fix", t: count(g.ideas.count, "Claude suggests {n} step for the weeks with no plan",
                                                       "Claude suggests {n} steps for the weeks with no plan"), n: ""))
            }
            return Card(over: "Since \(shortDay(g.made, now: NOW)) · " + count(g.done.count, "{n} step done", "{n} steps done"),
                        title: title, fc: fore(g, now: NOW, today: today), sum: planLine(g, now: NOW), rows: rows)
        }
    }
}
