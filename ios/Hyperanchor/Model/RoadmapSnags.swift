import Foundation

/// Something in the way of a goal (`Hurdle` in src/components/roadmap/snags.ts), at the day it is likely to start (`n`;
/// today: it is here already, so it has no place ahead). Claude saw it coming, or the person's own plan says it: a day with
/// far more on it than they get done, steps after the goal's date, more steps than there is time for, a goal nothing was
/// done for in weeks. Of the plan's own nothing is asked of Claude: each is counted from the tasks and says what was
/// counted, has one way round it, and is gone once it is no longer so.
struct RoadmapHurdle: Sendable, Hashable, Identifiable {
    /// The one thing to do about it: a step to add, a step to move, or another date for the goal.
    enum Remedy: Sendable, Hashable {
        case add(title: String, n: Int)
        case move(task: TaskItem, n: Int)
        case due(n: Int)
    }

    enum Snag: Sendable, Hashable {
        /// Claude saw it coming.
        case claude(Obstacle)
        /// So many tasks on one day, and so many are done on a usual one.
        case full(count: Int, usual: Int)
        /// So many steps after the goal's date.
        case past(count: Int)
        /// So many steps left, and so many done in the last four weeks.
        case pace(left: Int, done: Int)
        /// Nothing done since that day, and the next step only on that one.
        case quiet(last: Int, next: Int)

        /// What counts most comes first: the goal's date, then the nearest day, then what Claude sees.
        fileprivate var weight: Int {
            switch self {
            case .past, .pace: 0
            case .full: 1
            case .claude: 2
            case .quiet: 3
            }
        }
    }

    typealias Step = RoadmapWorld.Step

    var id: String
    var n: Int
    var what: Snag
    /// The step it is about; and the one that takes care of it, once it is planned.
    var step: Step?
    var fix: Step?
    var remedy: Remedy?

    /// Claude's own, as it came.
    var seen: Obstacle? { if case .claude(let o) = what { o } else { nil } }

    /// How far back a person's own pace is read, in days.
    private static let back = 28

    /// How many tasks a person gets done on a day they do any (nil: there is too little to tell by).
    static func usualDay(_ done: [Int: [TaskItem]], now: Int) -> Int? {
        let counts = (now - back..<now).compactMap { done[$0]?.count }.filter { $0 > 0 }.sorted()
        return counts.count < 5 ? nil : counts[counts.count / 2]
    }

    /// Far more than usual: not one or two over.
    private static func tooMany(_ count: Int, _ usual: Int) -> Bool {
        count >= 5 && count >= max(usual + 3, Int((Double(usual) * 1.7).rounded(.up)))
    }

    /// How far ahead days are looked at: later ones will still change.
    private static let soon = 21

    /// The days ahead with far more on them than usual. Each is said once, by the goal whose step comes last that day: that
    /// one can move, to the nearest day with room for it (not past its goal's date).
    static func fullDays(_ open: [Int: [TaskItem]], usual: Int?, goals: [String: Goal], now: Int) -> [String: RoadmapHurdle] {
        var out: [String: RoadmapHurdle] = [:]
        guard let usual else { return out }
        for n in now + 1...now + soon {
            guard let list = open[n], tooMany(list.count, usual) else { continue }
            guard let task = list.stableSorted(by: { TaskSorting.place(of: $1) - TaskSorting.place(of: $0) })
                .first(where: { t in t.goalId.map { goals[$0] != nil && out[$0] == nil } ?? false }), let id = task.goalId else { continue }
            let last = goals[id]?.due?.ordinal ?? .max
            guard let to = [1, -1, 2, -2, 3, -3, 4, 5, 6].map({ n + $0 })
                .first(where: { $0 > now && $0 <= last && (open[$0]?.count ?? 0) + 1 <= max(usual, 1) }) else { continue }
            out[id] = RoadmapHurdle(id: "own:full:\(id):\(task.date)", n: n, what: .full(count: list.count, usual: usual),
                                    step: Step(key: task.id, title: task.title, n: n, done: false, task: task), fix: nil,
                                    remedy: .move(task: task, n: to))
        }
        return out
    }

    /// What a goal's own steps say. `since`: the day it was set.
    static func ownSnags(goal id: String, due: Int?, since: Int, done: [Step], ahead: [Step], missed: [Step], now: Int) -> [RoadmapHurdle] {
        var out: [RoadmapHurdle] = []
        if let due, due > now {
            let past = ahead.filter { $0.n > due }
            let lately = done.count { $0.n > now - back }
            let span = min(back, now - since)
            let left = ahead.count + missed.count
            // At the pace of the last weeks: said only when the date is clearly out of reach, by a week at least.
            let need = lately > 0 ? Int((Double(left * span) / Double(lately)).rounded(.up)) : 0
            if let last = past.last {
                out.append(RoadmapHurdle(id: "own:past:\(id):\(due)", n: due, what: .past(count: past.count), remedy: .due(n: last.n)))
            } else if left >= 3, lately >= 2, span >= 14, Double(need) > Double(due - now) * 1.35, need - (due - now) >= 7 {
                out.append(RoadmapHurdle(id: "own:pace:\(id):\(due)", n: due, what: .pace(left: left, done: lately), remedy: .due(n: now + need)))
            }
        }
        if let last = done.last, let next = ahead.first, let task = next.task, now - last.n >= 14, next.n - now >= 4 {
            out.append(RoadmapHurdle(id: "own:quiet:\(id):\(last.n)", n: now, what: .quiet(last: last.n, next: next.n), step: next,
                                     remedy: .move(task: task, n: now)))
        }
        return out
    }

    /// The most a goal has at once: more would only be noise.
    private static let most = 3

    /// The ones worth showing, soonest first; those with a step planned for them don't count.
    static func worthSaying(_ list: [RoadmapHurdle]) -> [RoadmapHurdle] {
        let open = list.filter { $0.fix == nil }
            .stableSorted { p, q in Double(p.what.weight != q.what.weight ? p.what.weight - q.what.weight : p.n - q.n) }
        let kept = Set(open.prefix(most).map(\.id))
        return list.filter { $0.fix != nil || kept.contains($0.id) }.stableSorted { Double($0.n - $1.n) }
    }
}
