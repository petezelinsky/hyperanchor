import Foundation

/// Everything the Roadmap's panel shows for a goal or a stretch of days (`panelOf`, `bars` and `shifted` in
/// src/components/roadmap/words.ts): how far along it is, every task in it with what became of it and its size. Tasks
/// are only told here; they are ticked in Tasks.
struct RoadmapPanel: Sendable, Equatable {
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
        case head(key: String, title: String, count: String, now: Bool)
        case task(Task)

        var id: String {
            switch self {
            case .head(let key, _, _, _): "h:" + key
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
        /// "Thu, Dec 3 · 8 done · effort 14"
        var tip: String

        var id: Int { n }
    }

    /// How far along: the bar (none when there is nothing to measure against) and the words under it.
    struct Meter: Sendable, Hashable {
        /// 0…100.
        var pct: Double?
        var m0: String
        var m1: String
    }

    /// Where the rest of it lives: the day in Tasks, or the goal in Goals.
    enum Link: Sendable, Hashable {
        case day(DayKey)
        case goal(String)
    }

    /// nil: a goal.
    var kind: RoadmapPick.Stretch.Kind?
    var over = ""
    var title = ""
    var sum = ""
    var why = ""
    var rows: [Row] = []
    var bars: [Bar] = []
    var meter: Meter?
    var empty = ""
    var link: Link?

    /// The tallest a bar gets (`BAR_H`).
    static let barHeight = 84.0

    init(_ pick: RoadmapPick, world W: RoadmapWorld, today: DayKey) {
        switch pick {
        case .goal(let id): self.init(goal: id, world: W, today: today)
        case .stretch(let s): self.init(stretch: s, world: W)
        }
    }

    private init(goal id: String, world W: RoadmapWorld, today: DayKey) {
        kind = nil
        guard let g = W.goals[id] else { return }
        let todo = W.todo(id, cap: 60), done = W.steps(id, cap: 40), c = W.count(id)
        over = g.reached ? "Goal reached" : "Goal"
        title = g.title
        why = g.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        sum = RoadmapWords.dueLine(W, id, today: today)
        link = .goal(id)
        // how far along: the steps taken against the ones still planned. With nothing planned there is nothing to measure
        // against, and a full bar would read as "finished", so only the words stay.
        if c.done + c.todo > 0 {
            meter = Meter(pct: g.reached ? 100 : c.todo > 0 ? 100 * Double(c.done) / Double(c.done + c.todo) : nil,
                          m0: Dates.plural(c.done, "step") + " done",
                          m1: g.reached ? "" : c.todo > 0 ? "\(c.todo) planned" : "Nothing planned yet")
        }
        if !todo.isEmpty {
            rows.append(.head(key: "next", title: "Next", count: Dates.plural(c.todo, "step"), now: false))
            rows += todo.map { .task(Self.row($0, W, withGoal: false, note: RoadmapWords.relDay($0.n, now: W.NOW))) }
        }
        if !done.isEmpty {
            rows.append(.head(key: "done", title: "Done", count: done.count >= 40 ? "The last 40" : Dates.plural(done.count, "step"), now: false))
            rows += done.map { .task(Self.row($0, W, withGoal: false, note: RoadmapWords.shortDay($0.n, now: W.NOW))) }
        }
        if rows.isEmpty { empty = "No steps yet" }
    }

    private init(stretch s: RoadmapPick.Stretch, world W: RoadmapWorld) {
        kind = s.kind
        let q = W.stats(s.a, s.b), all = q.done + q.open + q.left + q.plan
        (over, title) = RoadmapWords.heading(s, now: W.NOW)
        sum = RoadmapWords.sum(q, kind: s.kind, a: s.a, now: W.NOW)
        if s.kind == .day {
            link = .day(DayKey(ordinal: s.a))
            if all > 0 { meter = Meter(pct: 100 * Double(q.done) / Double(max(1, all)), m0: "", m1: "") }
        } else {
            bars = Self.bars(s, W)
        }
        var n = max(s.a, W.T0)
        while n < min(s.b, W.END) {
            defer { n += 1 }
            let x = W.day(n)
            if x.list.isEmpty { continue }
            if s.kind != .day {
                let count = n == W.NOW ? "\(x.done) of \(x.done + x.open)" : n < W.NOW ? (x.done > 0 ? "\(x.done) done" : "") : Dates.plural(x.plan, "task")
                rows.append(.head(key: String(n), title: n == W.NOW ? "Today" : Dates.medium(DayKey(ordinal: n)), count: count, now: n == W.NOW))
            }
            // today: what is still to do first
            let list = n == W.NOW ? x.list.filter { $0.kind != .done } + x.list.filter { $0.kind == .done } : x.list
            rows += list.map { .task(Self.row($0, W, withGoal: true, note: $0.kind == .left ? "Left open" : "")) }
        }
        if rows.isEmpty { empty = s.a > W.NOW ? "Nothing planned here yet." : "Nothing here: a rest." }
    }

    private static func row(_ t: RoadmapWorld.Item, _ W: RoadmapWorld, withGoal: Bool, note: String) -> Task {
        Task(id: t.id, title: t.title.isEmpty ? "Untitled" : t.title, state: t.kind == .done ? .done : t.kind == .left ? .left : .todo,
             tag: withGoal ? t.goal.flatMap { W.goals[$0]?.title } ?? "" : "", note: note, size: t.size)
    }

    /// A week or a month as bars: one for a day, as tall as the day had tasks. The dark part is what got done, the light
    /// part what did not, or not yet. A bar opens its day.
    static func bars(_ s: RoadmapPick.Stretch, _ W: RoadmapWorld) -> [Bar] {
        let week = s.kind == .week, holdsToday = s.a <= W.NOW && W.NOW < s.b
        let letters = Dates.weekdayNames(.letter)
        var most = 1
        for n in s.a..<s.b { most = max(most, W.day(n).list.count) }
        return (s.a..<s.b).map { n in
            let x = W.day(n), tot = x.list.count, dn = x.done, rest = tot - dn
            let hT = tot > 0 ? max(week ? 8 : 5, RoadmapWorld.jsRound(Double(tot) / Double(most) * barHeight)) : 0
            var hD = tot > 0 ? RoadmapWorld.jsRound(Double(hT * dn) / Double(tot)) : 0
            var hO = 0
            if dn > 0 && rest > 0 {
                hD = Int(RoadmapWorld.clamp(Double(hD), 3, Double(hT - 5)))
                hO = hT - hD - 2      // two parts: a gap of the ground between them
            } else {
                hO = rest > 0 ? hT : 0
            }
            let key = DayKey(ordinal: n)
            let name = n == W.NOW ? "Today" : Dates.medium(key)
            let what: String = tot == 0 ? (n > W.NOW ? "nothing planned" : n == W.NOW ? "nothing today" : "a day off")
                : n == W.NOW ? "\(dn) of \(tot) done"
                : n < W.NOW ? "\(dn) done" + (rest > 0 ? ", \(rest) left open" : "")
                : Dates.plural(tot, "task") + " planned"
            let label = week ? letters[key.weekday]
                : n == W.NOW || (key.weekday == 0 && !(holdsToday && abs(n - W.NOW) < 3)) ? String(key.day) : ""
            return Bar(n: n, label: label, now: n == W.NOW, open: Double(tot > 0 ? hO : 2), done: Double(hD), empty: tot == 0, doneOnTop: hO <= 0,
                       tip: name + " · " + what + (x.E > 0 && n <= W.NOW ? " · effort \(x.E)" : ""))
        }
    }

    // MARK: Moving along

    /// The goals in the order the panel's arrows walk them: reached (oldest first), then ahead (nearest first).
    static func goalOrder(_ W: RoadmapWorld) -> [String] { W.reached.reversed().map(\.goal) + W.strands.map(\.goal) }

    /// The goal or stretch before or after an open one (`shifted`); nil at either end.
    static func shifted(_ pick: RoadmapPick, by dir: Int, world W: RoadmapWorld) -> RoadmapPick? {
        switch pick {
        case .goal(let id):
            let ids = goalOrder(W)
            guard let i = ids.firstIndex(of: id), ids.indices.contains(i + dir) else { return nil }
            return .goal(ids[i + dir])
        case .stretch(let s):
            var n = s
            if s.kind == .month {
                let start = DayKey(ordinal: s.a).startOfMonth.addingMonths(dir)
                n = RoadmapPick.Stretch(kind: .month, a: start.ordinal, b: start.addingMonths(1).ordinal)
            } else {
                let d = s.kind == .week ? 7 : 1
                n = RoadmapPick.Stretch(kind: s.kind, a: s.a + dir * d, b: s.b + dir * d)
            }
            return n.b <= W.T0 || n.a >= W.END ? nil : .stretch(n)
        }
    }
}
