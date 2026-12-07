import Foundation

/// What the Roadmap's panel says about a goal or a stretch of days (the board's `panel`, `sumOf` and `bars`): every task
/// in it with what became of it (done or not) and its size. Tasks are only told here; they are ticked in Tasks.
struct RoadmapPanel: Sendable, Equatable {
    enum Kind: Sendable, Equatable { case goal, day, week, month }

    struct Task: Sendable, Hashable {
        enum State: Sendable, Hashable { case done, left, todo }
        var id: String
        var title: String
        var state: State
        /// The goal it leads to (said in a stretch, not in a goal's own panel).
        var tag: String
        /// "In 3 days", "Nov 30", "Left open".
        var note: String
        var size: TaskSize?
    }

    enum Row: Sendable, Hashable, Identifiable {
        /// A day of a week or a month, or a goal's "Next" and "Done": its name and its count.
        case head(title: String, count: String, now: Bool)
        case task(Task)

        var id: String {
            switch self {
            case .head(let title, _, _): "h:" + title
            case .task(let t): t.id
            }
        }
    }

    /// A day of a week or a month as a bar: as tall as the day had tasks, the dark part what got done, the light part what
    /// did not (or not yet). A day with nothing on it is a small mark.
    struct Bar: Sendable, Hashable, Identifiable {
        var n: Int
        var label: String
        var now: Bool
        /// Its parts' heights: what is left (or the mark of an empty day) and what is done.
        var open: Double
        var done: Double
        var empty: Bool
        /// The done part is on top (nothing above it).
        var doneOnTop: Bool
        /// "Mon, Nov 30 · 8 done · effort 14"
        var tip: String
        /// It opens its day.
        var opens: Bool

        var id: Int { n }
    }

    var kind: Kind
    var over = ""
    var title = ""
    var sum = ""
    var why = ""
    var rows: [Row] = []
    var empty = ""
    var bars: [Bar] = []
    /// How far along, 0…1; nil: no meter.
    var meter: Double?
    var m0 = ""
    var m1 = ""

    /// The tallest a bar gets (`BAR_H`).
    static let barHeight = 84.0

    init(_ pick: RoadmapPick, world W: RoadmapWorld) {
        switch pick {
        case .goal(let id): self.init(goal: id, world: W)
        case .stretch(let s): self.init(stretch: s, world: W)
        }
    }

    private init(goal id: String, world W: RoadmapWorld) {
        kind = .goal
        guard let g = W.goals[id] else { return }
        let todo = W.todo(id, cap: 12), done = W.steps(id, cap: 40)
        let nDone = W.stepsDone(id), nTodo = W.todo(id).count
        over = g.reached != nil ? "Goal reached" : "Goal"
        title = g.title
        why = g.notes
        if let r = g.reached {
            sum = "Reached " + Dates.short(DayKey(ordinal: r))
        } else if let due = g.due {
            sum = "Due " + Dates.short(DayKey(ordinal: due)) + " · " + Dates.plural(due - W.NOW, "day") + " left"
        }
        // how far along: the steps taken against the ones still planned
        meter = nDone + nTodo > 0 ? (g.reached != nil ? 1 : Double(nDone) / Double(max(1, nDone + nTodo))) : nil
        m0 = Dates.plural(nDone, "step") + " done"
        m1 = g.reached != nil ? "" : nTodo > 0 ? "\(nTodo) planned" : "Nothing planned yet"
        if !todo.isEmpty {
            rows.append(.head(title: "Next", count: Dates.plural(nTodo, "step"), now: false))
            rows += todo.map { .task(Self.row($0, W, goalPanel: true, note: RoadmapWords.relDay($0.n, today: W.NOW))) }
        }
        if !done.isEmpty {
            rows.append(.head(title: "Done", count: done.count >= 40 ? "The last 40" : Dates.plural(done.count, "step"), now: false))
            rows += done.map { .task(Self.row($0, W, goalPanel: true, note: Dates.short(DayKey(ordinal: $0.n)))) }
        }
        if rows.isEmpty { empty = "No steps yet" }
    }

    private init(stretch s: RoadmapPick.Stretch, world W: RoadmapWorld) {
        let q = W.stats(s.a, s.b), all = q.done + q.open + q.left + q.plan
        let holdsToday = s.a <= W.NOW && W.NOW < s.b
        switch s.kind {
        case .day:
            kind = .day
            over = RoadmapWords.relDay(s.a, today: W.NOW)
            title = Dates.long(DayKey(ordinal: s.a))
            meter = all > 0 ? Double(q.done) / Double(max(1, all)) : nil
        case .week:
            kind = .week
            let monday = s.a + (7 - RoadmapWords.dow(s.a)) % 7
            over = "Week \(RoadmapWords.isoWeek(monday))" + (holdsToday ? " · this week" : "")
            title = RoadmapWords.span(s.a, s.b - 1)
        case .month:
            kind = .month
            let m = DayKey(ordinal: s.a)
            over = String(m.year) + (holdsToday ? " · this month" : "")
            title = Dates.months[m.month - 1]
        }
        sum = Self.sum(q, s, W)
        if s.kind != .day { bars = Self.bars(s, W) }
        var n = max(s.a, W.T0)
        while n < min(s.b, W.END) {
            defer { n += 1 }
            guard let x = W.day(n), !x.list.isEmpty else { continue }
            if s.kind != .day {
                let name = n == W.NOW ? "Today" : Dates.medium(DayKey(ordinal: n))
                let count = n == W.NOW ? "\(x.done) of \(x.done + x.open)" : n < W.NOW ? (x.done > 0 ? "\(x.done) done" : "") : Dates.plural(x.plan, "task")
                rows.append(.head(title: name, count: count, now: n == W.NOW))
            }
            // Today: what is still to do first.
            let list = n == W.NOW ? x.list.filter { $0.kind != .done } + x.list.filter { $0.kind == .done } : x.list
            rows += list.map { .task(Self.row($0, W, goalPanel: false, note: nil)) }
        }
        if rows.isEmpty { empty = s.a > W.NOW ? "Nothing planned here yet." : "Nothing here: a rest." }
    }

    private static func row(_ t: RoadmapWorld.Item, _ W: RoadmapWorld, goalPanel: Bool, note: String?) -> Task {
        Task(id: t.id, title: t.title, state: t.kind == .done ? .done : t.kind == .left ? .left : .todo,
             tag: goalPanel ? "" : t.goal.flatMap { W.goals[$0]?.title } ?? "",
             note: note ?? (t.kind == .left ? "Left open" : ""), size: t.size)
    }

    /// A stretch in a few words (`sumOf`): "2 of 9 done · effort 14", "8 planned", "31 done · effort 70 · 9 to go".
    static func sum(_ q: RoadmapWorld.Stats, _ s: RoadmapPick.Stretch, _ W: RoadmapWorld) -> String {
        var parts: [String] = []
        let unit = s.kind == .week ? "week" : s.kind == .month ? "month" : "day", togo = q.open + q.plan
        if s.kind == .day && s.a == W.NOW {
            parts.append("\(q.done) of \(q.done + q.open) done")
            if q.effort > 0 { parts.append("effort \(q.effort)") }
        } else if s.a > W.NOW {
            if q.plan > 0 { parts.append("\(q.plan) planned") }
        } else {
            if q.done > 0 { parts.append("\(q.done) done") }
            if q.effort > 0 { parts.append("effort \(q.effort)") }
            if togo > 0 { parts.append("\(togo) to go") }
        }
        if q.left > 0 { parts.append("\(q.left) left open") }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return s.a > W.NOW ? "A free \(unit)" : s.kind == .day ? "A day off" : "A quiet \(unit)"
    }

    /// A week or a month as bars, one a day (`bars`).
    static func bars(_ s: RoadmapPick.Stretch, _ W: RoadmapWorld) -> [Bar] {
        let week = s.kind == .week, holdsToday = s.a <= W.NOW && W.NOW < s.b
        let letters = Dates.weekdayNames(.letter)
        var most = 1
        for n in s.a..<s.b { if let x = W.day(n) { most = max(most, x.list.count) } }
        return (s.a..<s.b).enumerated().map { i, n in
            let x = W.day(n), tot = x?.list.count ?? 0, dn = x?.done ?? 0, rest = tot - dn
            let hT = tot > 0 ? max(week ? 8 : 5, RoadmapWorld.jsRound(Double(tot) / Double(most) * barHeight)) : 0
            var hD = tot > 0 ? RoadmapWorld.jsRound(Double(hT * dn) / Double(tot)) : 0, hO = 0
            if dn > 0 && rest > 0 {      // two parts: a gap of the ground between them
                hD = hD < 3 ? 3 : hD > hT - 5 ? hT - 5 : hD      // the board's clamp, low bound first
                hO = hT - hD - 2
            } else {
                hO = rest > 0 ? hT : 0
            }
            let key = DayKey(ordinal: n)
            let name = n == W.NOW ? "Today" : Dates.medium(key)
            let what: String = tot == 0 ? (n > W.NOW ? "nothing planned" : n == W.NOW ? "nothing today" : "a day off")
                : n == W.NOW ? "\(dn) of \(tot) done"
                : n < W.NOW ? "\(dn) done" + (rest > 0 ? ", \(rest) left open" : "")
                : Dates.plural(tot, "task") + " planned"
            let effort = x?.sized ?? 0
            let label = week ? letters[i % 7] : n == W.NOW || (key.weekday == 0 && !(holdsToday && abs(n - W.NOW) < 3)) ? String(key.day) : ""
            return Bar(n: n, label: label, now: n == W.NOW, open: Double(tot > 0 ? hO : 2), done: Double(hD), empty: tot == 0,
                       doneOnTop: hO <= 0, tip: name + " · " + what + (effort > 0 && n <= W.NOW ? " · effort \(effort)" : ""),
                       opens: n >= W.T0 && n < W.END)
        }
    }

    // MARK: Moving along

    /// The goals in the panel's order: the ones reached, the oldest first, then the ones ahead, the nearest first.
    static func goalOrder(_ W: RoadmapWorld) -> [String] { W.reached.reversed().map(\.goal) + W.strands.map(\.goal) }

    /// The one before or after (`shiftSel`); nil past either end.
    static func shift(_ pick: RoadmapPick, by dir: Int, world W: RoadmapWorld) -> RoadmapPick? {
        switch pick {
        case .goal(let id):
            let ids = goalOrder(W)
            guard let i = ids.firstIndex(of: id), ids.indices.contains(i + dir) else { return nil }
            return .goal(ids[i + dir])
        case .stretch(let s):
            var n = s
            switch s.kind {
            case .month:
                let start = DayKey(ordinal: s.a).addingMonths(dir)
                n = RoadmapPick.Stretch(kind: .month, a: start.ordinal, b: start.addingMonths(1).ordinal)
            case .week, .day:
                let d = s.kind == .week ? 7 : 1
                n = RoadmapPick.Stretch(kind: s.kind, a: s.a + dir * d, b: s.b + dir * d)
            }
            if n.b <= W.T0 || n.a >= W.last { return nil }
            return .stretch(n)
        }
    }

    /// Whether there is one before or after (`canShift`).
    static func canShift(_ pick: RoadmapPick, by dir: Int, world W: RoadmapWorld) -> Bool {
        switch pick {
        case .goal(let id):
            let ids = goalOrder(W)
            guard let i = ids.firstIndex(of: id) else { return false }
            return ids.indices.contains(i + dir)
        case .stretch(let s):
            return dir < 0 ? s.a > W.T0 : s.b < W.last
        }
    }
}
