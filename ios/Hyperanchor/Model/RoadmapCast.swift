import Foundation

/// What stands on the road, in words and in its order (src/components/roadmap/cast.ts): ahead of you the next step, every
/// other one, what is in the way and the goals themselves; behind you, what got done, what was left on its day and the
/// goals reached. Where each of them stands is for `RoadmapLayout`.
struct RoadmapCast: Sendable, Hashable {
    typealias World = RoadmapWorld
    typealias Words = RoadmapWords
    typealias Cast = RoadmapLayout.Cast

    var ahead: [Cast]
    var behind: [Cast]
    var lines: [World.Behind]
    var last: String?
    var weeks: Int

    // MARK: Weeks behind you

    /// How many weeks before this one a day's is.
    static func weeksAgo(_ n: Int, now: Int) -> Int { max(0, (World.weekOf(now) - World.weekOf(n)) / 7) }

    /// A week behind you: its first day, what got done in it (the last one first), and how many of those were steps to goals.
    struct Week: Sendable, Hashable, Identifiable {
        var first: Int
        var tasks: [TaskItem]
        var steps: Int
        var id: Int { first }
    }

    /// What got done in the week that begins on that day, the last one first.
    static func week(_ W: World, _ first: Int) -> Week {
        var tasks: [TaskItem] = []
        var n = min(first + 6, W.now)
        while n >= first {
            tasks += W.doneOn(n)
            n -= 1
        }
        return Week(first: first, tasks: tasks, steps: tasks.count { W.line($0.goalId) != nil })
    }

    /// The weeks behind you, this one first, back to the first one with something done: nothing before it, the way begins
    /// there.
    static func weeks(_ W: World) -> [Week] {
        var out = stride(from: World.weekOf(W.now), through: World.weekOf(W.first), by: -7).map { week(W, $0) }
        while out.last?.tasks.isEmpty == true { out.removeLast() }
        return out
    }

    // MARK: Facts

    /// The way you are on: the next step and its goal, else the nearest goal (it has no step yet), else none at all.
    static func lead(_ W: World) -> (step: World.Step?, goal: World.Ahead?) { (W.queue.first?.step, W.queue.first?.goal ?? W.goals.first) }

    /// A step's own facts: its goal, and about how long it takes.
    static func stepFacts(_ s: World.Step, goal: String) -> String { Phrase.of(goal, s.task?.size?.time) }

    /// A goal's: how far it is and when it is likely to be reached; how far its plan goes.
    static func goalFacts(_ g: World.Ahead, now: Int) -> [String] {
        if g.daily, let day = g.ahead.first?.day { return [Words.farOf(g, now: now).text, RunWords.day(day.n, of: day.count)].filter { !$0.isEmpty } }
        // (A goal with no date and no step says so in place of how far it is.)
        let plan = g.due != nil || !g.ahead.isEmpty ? Words.planWords(g, now: now) : nil
        return [Phrase.of(Words.farOf(g, now: now).text, Words.forecast(g, now: now)), plan ?? ""].filter { !$0.isEmpty }
    }

    /// How a goal reached went: by its date, and in how many steps.
    static func reachedFacts(_ r: World.Reached) -> String {
        Phrase.of(Words.arrival(r), r.count > 0 ? trn(r.count, "{n} step done", "{n} steps done") : nil)
    }

    // MARK: Everything on the road

    /// Everything on the road, for the map to place. With a goal open (`only`) it is that goal's own road: its next step, its
    /// steps and what is in their way, what got done for it and what it left behind. Of the others only the goals themselves
    /// stay, to go on to; a goal reached has them behind you, one ahead has them ahead. `alone`: not even those (a phone
    /// shows the open goal's route and nothing else).
    init(_ W: World, weeks: Int, only: String? = nil, alone: Bool = false) {
        let now = W.now
        let open = W.line(only)
        let mine = open?.ahead
        let (first, lead) = mine.map { ($0.ahead.first, $0) } ?? Self.lead(W)
        func of(_ g: World.Ahead, _ list: [World.Step]) -> [World.Next] { list.map { World.Next(step: $0, goal: g) } }
        /// The steps after the next one, the ones left on their day, and the one done last.
        let rest = mine.map { of($0, Array($0.ahead.dropFirst())) } ?? (open != nil ? [] : Array(W.queue.dropFirst()).filter { !$0.goal.daily || $0.step.key == $0.goal.ahead.first?.key })
        let missed = mine.map { of($0, $0.missed) } ?? (open != nil ? [] : W.missed)
        let latest = mine.map { of($0, Array($0.done.suffix(1))).first } ?? (open != nil ? nil : W.last)
        let reached = mine != nil ? [] : W.reached
        /// Whose step it is (unless the map is all about that goal, or the step is called just the same), and which of its days.
        func whose(_ s: World.Step, _ g: Goal) -> String {
            guard g.id != open?.id else { return "" }
            let goal = g.title == s.title ? nil : g.title, day = s.day.map { RunWords.day($0.n, of: $0.count) }
            return Phrase.of(goal, day)
        }
        func named(_ s: World.Step, _ g: Goal) -> String { g.id == open?.id ? Words.called(s, on: g) : Words.untitled(s.title) }
        func some(_ lines: String...) -> [String] { lines.filter { !$0.isEmpty } }

        /// A thing ahead with the day it is placed by.
        struct Row {
            var cast: Cast
            /// (nil: a goal, after everything on its day.)
            var n: Int?
            var rank: Int
        }
        /// Whatever is on the way to a goal stands before it, also what comes after its date.
        func by(_ g: World.Ahead, _ n: Int) -> Int { g.due.map { min(n, max($0, now)) } ?? n }
        var rows: [Row] = []
        var says: [String: Int] = [:]
        for q in rest {
            let s = q.step
            rows.append(Row(cast: Cast(key: s.key, kind: .step, goal: q.goal.id, days: by(q.goal, s.n) - now, title: named(s, q.goal.goal), date: "",
                                       more: some(Self.stepFacts(s, goal: whose(s, q.goal.goal)))), n: s.n, rank: 1))
            says[s.key] = s.n
        }
        for g in W.goals {
            if alone, mine != nil, g.id != mine?.id { continue }
            if open == nil || g.id == open?.id {
                // (One with a step planned for it is taken care of; one that is here already has no place ahead.)
                for h in g.hurdles where h.fix == nil && h.n > now {
                    let words = Words.snagWords(h, now: now)
                    let way = if case .add(let title, _)? = h.remedy { tr("AI suggests: {step}", ["step": title]) } else { "" }
                    rows.append(Row(cast: Cast(key: h.id, kind: .snag, goal: g.id, days: by(g, h.n) - now, title: words.title, date: "",
                                               more: some(words.why, way)), n: h.n, rank: 0))
                    says[h.id] = h.n
                }
                for s in g.ideas {
                    rows.append(Row(cast: Cast(key: s.key, kind: .idea, goal: g.id, days: by(g, s.n) - now, title: s.title, date: "", more: [tr("AI suggests")]),
                                    n: s.n, rank: 1))
                    says[s.key] = s.n
                }
            }
            rows.append(Row(cast: Cast(key: g.id, kind: .goal, goal: g.id, days: g.due.map { max(0, $0 - now) }, title: g.goal.title,
                                       date: Words.dateOf(g, now: now), more: Self.goalFacts(g, now: now)), n: nil, rank: 2))
        }
        rows = rows.stableSorted { p, q in
            let a = p.cast.days ?? .max, b = q.cast.days ?? .max
            if a != b { return a < b ? -1 : 1 }
            if p.rank != q.rank { return Double(p.rank - q.rank) }
            return Double((p.n ?? 0) - (q.n ?? 0))
        }
        // The next step is the nearest thing there is, but for something in the way before it.
        let near = first.map { $0.n - now } ?? 0
        let split = rows.firstIndex { !($0.cast.kind == .snag && ($0.n ?? .max) - now < near) } ?? rows.count
        let next = Row(cast: Cast(key: first?.key ?? "next", kind: .next, goal: lead?.id, days: near,
                                  title: first.map { s in lead.map { named(s, $0.goal) } ?? Words.untitled(s.title) } ?? lead.map(Words.addWords)
                                      ?? (W.reached.isEmpty ? tr("Set your first goal") : tr("Set the next goal")),
                                  // (Over a route the banner says the rest of it.)
                                  date: "", more: alone ? [] : lead == nil && W.reached.isEmpty ? [tr("Your tasks become steps on its road")]
                                      : first.flatMap { s in lead.map { some(Self.stepFacts(s, goal: whose(s, $0.goal))) } } ?? []),
                       n: now + near, rank: 1)
        says[next.cast.key] = now + near
        rows.insert(next, at: split)
        // A day says itself once: at the first thing on it (today's stands at you).
        var day = now
        ahead = rows.map { r in
            var cast = r.cast
            if let n = says[cast.key], n != day {
                day = n
                cast.date = Words.lineDay(n, now: now)
            }
            cast.real = r.n.map { $0 - now }
            return cast
        }

        /// What is behind you, with the moment it was.
        struct Gone {
            var cast: Cast
            var n: Int
            var at: String
        }
        var gone: [Gone] = []
        last = latest?.step.key
        for l in W.lines {
            if open == nil || l.id == open?.id {
                // (Of a goal's days, one like another, the nearest ahead and the last behind say it all.)
                for s in l.ahead?.daily == true ? Array(l.done.suffix(1)) : l.done {
                    gone.append(Gone(cast: Cast(key: s.key, kind: .done, goal: l.id, days: s.n - now, title: named(s, l.goal), date: "",
                                                more: some(whose(s, l.goal)), week: Self.weeksAgo(s.n, now: now)), n: s.n, at: s.task?.updatedAt ?? ""))
                }
            }
            if let r = l.reached, mine == nil {
                gone.append(Gone(cast: Cast(key: r.id, kind: .won, goal: r.id, days: r.n - now, title: r.goal.title, date: Words.lineDay(r.n, now: now),
                                            more: some(Self.reachedFacts(r)), week: Self.weeksAgo(r.n, now: now)), n: r.n, at: r.goal.reachedAt ?? ""))
            }
        }
        // (A step left on its day has no hour: whatever was done that day came before it.)
        for q in missed {
            gone.append(Gone(cast: Cast(key: q.step.key, kind: .late, goal: q.goal.id, days: q.step.n - now, title: named(q.step, q.goal.goal), date: "",
                                        more: some(whose(q.step, q.goal.goal)), week: Self.weeksAgo(q.step.n, now: now)), n: q.step.n, at: "~"))
        }
        gone = gone.stableSorted { p, q in p.n != q.n ? Double(q.n - p.n) : q.at < p.at ? -1 : q.at > p.at ? 1 : 0 }
        day = now
        for i in gone.indices {
            let r = gone[i]
            if r.n == day, r.cast.key != last, r.cast.kind != .won { continue }
            if r.n != now || r.cast.kind == .won { gone[i].cast.date = Words.lineDay(r.n, now: now) }
            day = r.n
        }
        // Several steps left behind are one line, from afar.
        if missed.count > 1, let i = gone.firstIndex(where: { $0.cast.kind == .late }), let oldest = missed.last?.step.n {
            var fold = gone[i]
            fold.cast.key = "left"
            fold.cast.kind = .fold
            fold.cast.goal = nil
            fold.cast.title = trn(missed.count, "{n} step left behind", "{n} steps left behind")
            fold.cast.date = oldest == now - 1 ? Words.lineDay(oldest, now: now) : tr("Since {date}", ["date": Words.midDay(oldest, now: now)])
            fold.cast.more = []
            gone.insert(fold, at: i)
        }
        behind = gone.map { r in
            var cast = r.cast
            cast.real = r.n - now
            return cast
        }
        lines = World.justBehind(last: latest, missed: missed, reached: reached)
        self.weeks = weeks
    }
}
