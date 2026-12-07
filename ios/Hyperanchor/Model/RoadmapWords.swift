import Foundation

/// What the Roadmap says (src/components/roadmap/words.ts, with the goal's date words from goals/words.ts), word for
/// word: the days in view as the bar names them, a stretch in a few words, a goal's date.
enum RoadmapWords {
    /// "Today", "Tomorrow", "Yesterday", "In 3 days", "3 days ago".
    static func relDay(_ n: Int, now: Int) -> String {
        let d = n - now
        if d == 0 { return "Today" }
        if d == 1 { return "Tomorrow" }
        if d == -1 { return "Yesterday" }
        return d > 0 ? "In " + Dates.plural(d, "day") : Dates.plural(-d, "day") + " ago"
    }

    /// A date's year, set after it: ", 2025".
    static func yearAfter(_ y: Int) -> String { ", \(y)" }

    /// A day with its year when it isn't this one: "Thursday, December 3" / "Thursday, December 3, 2025".
    static func longDay(_ n: Int, now: Int) -> String {
        let k = DayKey(ordinal: n)
        return Dates.long(k) + (k.year != DayKey(ordinal: now).year ? yearAfter(k.year) : "")
    }

    /// "Dec 3" / "Dec 3, 2025".
    static func shortDay(_ n: Int, now: Int) -> String {
        let k = DayKey(ordinal: n)
        return Dates.short(k) + (k.year != DayKey(ordinal: now).year ? yearAfter(k.year) : "")
    }

    /// The ISO number of a week, by its Thursday.
    static func weekNo(_ a: Int) -> Int {
        var th = a
        while DayKey(ordinal: th).dayOfWeek != 4 { th += 1 }
        let y = DayKey(ordinal: th).year
        return (th - DayKey(year: y, month: 1, day: 1).ordinal) / 7 + 1
    }

    /// The days in view, as the bar says them: "Dec 1 – 14", "Aug – Dec 2026", "Aug 2026 – Jul 2027".
    static func spanLabel(_ a: Double, _ b: Double, now: Int) -> String {
        guard b > a else { return "" }
        let x = DayKey(ordinal: Int(a.rounded(.down))), y = DayKey(ordinal: Int(b.rounded(.up)) - 1)
        if b - a <= 45 { return Dates.shortRange(x, y, thisYear: DayKey(ordinal: now).year) }
        let short = Dates.monthsShort
        if x.year == y.year {
            return (x.month == y.month ? Dates.months[x.month - 1] : "\(short[x.month - 1]) – \(short[y.month - 1])") + " \(x.year)"
        }
        return "\(short[x.month - 1]) \(x.year) – \(short[y.month - 1]) \(y.year)"
    }

    /// A stretch in a few words: "19 done · effort 37 · 17 to go · 2 left open", "A quiet week".
    static func sum(_ q: RoadmapWorld.Stats, kind: RoadmapPick.Stretch.Kind, a: Int, now: Int) -> String {
        var parts: [String] = []
        let togo = q.open + q.plan
        if kind == .day && a == now {
            parts.append("\(q.done) of \(q.done + q.open) done")
            if q.eff > 0 { parts.append("effort \(q.eff)") }
        } else if a > now {
            if q.plan > 0 { parts.append("\(q.plan) planned") }
        } else {
            if q.done > 0 { parts.append("\(q.done) done") }
            if q.eff > 0 { parts.append("effort \(q.eff)") }
            if togo > 0 { parts.append("\(togo) to go") }
        }
        if q.left > 0 { parts.append("\(q.left) left open") }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        if a > now { return kind == .day ? "A free day" : kind == .week ? "A free week" : "A free month" }
        return kind == .day ? "A day off" : kind == .week ? "A quiet week" : "A quiet month"
    }

    /// The over-line and title of a stretch: "Today" over "Monday, December 7"; "Week 49 · this week" over "Dec 1 – 7".
    static func heading(_ s: RoadmapPick.Stretch, now: Int) -> (over: String, title: String) {
        let holdsNow = s.a <= now && now < s.b
        switch s.kind {
        case .day:
            return (relDay(s.a, now: now), longDay(s.a, now: now))
        case .week:
            return ("Week \(weekNo(s.a))" + (holdsNow ? " · this week" : ""),
                    Dates.shortRange(DayKey(ordinal: s.a), DayKey(ordinal: s.b - 1), thisYear: DayKey(ordinal: now).year))
        case .month:
            let k = DayKey(ordinal: s.a)
            return (String(k.year) + (holdsNow ? " · this month" : ""), Dates.months[k.month - 1])
        }
    }

    /// The card for a stretch under the pointer (`cardOf`).
    struct Card: Sendable, Hashable {
        var over: String
        var title: String
        var sum: String
    }

    static func card(_ W: RoadmapWorld, _ s: RoadmapPick.Stretch) -> Card {
        let h = heading(s, now: W.NOW)
        return Card(over: h.over, title: h.title, sum: sum(W.stats(s.a, s.b), kind: s.kind, a: s.a, now: W.NOW))
    }

    /// A goal's line when it is due: "Due Apr 30 · 148 days left", "Due today", "No rush", "Reached Nov 24".
    static func dueLine(_ W: RoadmapWorld, _ id: String, today: DayKey) -> String {
        guard let g = W.goals[id] else { return "" }
        if let at = g.reachedAt { return "Reached " + reachedOn(at, today: today) }
        guard g.due != nil, let s = W.strands.first(where: { $0.goal == id }), let due = s.due else { return "No rush" }
        let left = due - W.NOW
        let date = dueShort(g, today: today)
        if left > 0 { return "Due \(date) · " + Dates.plural(left, "day") + " left" }
        return left == 0 ? "Due today" : "Due \(date) · Overdue"
    }

    /// A goal's date in brief (`dueShort`): "Jan 14", "Jan 14, 2028", "~ Mar", "~ 2027", "No rush".
    static func dueShort(_ g: Goal, today: DayKey) -> String {
        guard let due = g.due else { return "No rush" }
        let y = due.year, now = today.year
        switch g.dueKind {
        case .year: return "~ \(y)"
        case .month: return "~ \(Dates.monthsShort[due.month - 1])" + (y > now + 1 ? " \(y)" : "")
        default: return Dates.short(due) + (y != now ? yearAfter(y) : "")
        }
    }

    /// The day a goal was reached (`reachedOn`): "Nov 24", "Nov 24, 2025".
    static func reachedOn(_ iso: String, today: DayKey) -> String {
        guard let d = GoalDates.day(ofISO: iso) else { return "" }
        return Dates.short(d) + (d.year != today.year ? yearAfter(d.year) : "")
    }
}
