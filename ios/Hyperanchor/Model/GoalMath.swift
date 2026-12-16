import Foundation

/// Goals, counted the same way as on the web (src/lib/goals.ts): a goal moves by its steps (the tasks tied to it), a
/// week at a time. Three steps done make a full week; a goal's card looks twelve weeks back.
enum GoalMath {
    /// A week with this many steps done is a full one (`WEEK_STEPS`).
    static let weekSteps = 3
    /// How many weeks a goal's card and its history look back (`GOAL_WEEKS`).
    static let weeks = 12

    /// Whether a goal planned in `plannedWeek` is due a new plan in `week` (`needsPlan`). Weeks are told apart by six days,
    /// not seven, so changing the day weeks start on never plans the same days twice.
    static func needsPlan(_ plannedWeek: DayKey?, week: DayKey) -> Bool {
        guard let plannedWeek else { return true }
        return plannedWeek <= week.adding(days: -6)
    }

    /// The first day of the earliest week a goal's card draws: its steps are loaded from here on (`goalsFrom`).
    static func from(today: DayKey) -> DayKey {
        today.startOfWeek.adding(days: -(weeks - 1) * 7)
    }

    /// Whole days from `today` to a goal's deadline (0 on the day itself, negative once it has passed); nil for "no rush".
    static func daysLeft(_ goal: Goal, today: DayKey) -> Int? {
        goal.due.map { $0.days(since: today) }
    }

    // MARK: By when

    /// A deadline: none ("no rush"), or a day and how exactly it is meant (`Due`). A month is kept as its last day, a
    /// year as its last day.
    struct Due: Hashable, Sendable {
        var due: DayKey?
        var kind: DueKind?

        static let noRush = Due()

        init(_ due: DayKey? = nil, _ kind: DueKind? = nil) {
            self.due = due
            self.kind = due == nil ? nil : kind
        }

        init(of goal: Goal) {
            self.init(goal.due, goal.dueKind)
        }

        /// The same, as a goal's change says it.
        var patch: GoalPatch.Due {
            due.map { .on($0, kind ?? .day) } ?? .noRush
        }
    }

    /// The stops of the "By when" slider, soonest first (`dueStops`): no rush; around each of the months one, two, three,
    /// four and six ahead; sometime next year.
    static func dueStops(today: DayKey) -> [Due] {
        func monthEnd(_ ahead: Int) -> DayKey {
            let first = today.startOfMonth.addingMonths(ahead)
            return DayKey(year: first.year, month: first.month, day: DayKey.daysIn(year: first.year, month: first.month))
        }
        return [.noRush] + [1, 2, 3, 4, 6].map { Due(monthEnd($0), .month) } + [Due(DayKey(year: today.year + 1, month: 12, day: 31), .year)]
    }

    /// Where the slider stands for a deadline (`stopOf`): its own stop, or (a day picked in the calendar, an older month)
    /// the first stop at or after it.
    static func stopOf(_ d: Due, today: DayKey) -> Int {
        guard let due = d.due else { return 0 }
        let stops = dueStops(today: today)
        if let own = stops.firstIndex(where: { $0.due == d.due && $0.kind == d.kind }) { return own }
        if d.kind == .year { return stops.count - 1 }
        return stops.indices.first { i in i > 0 && (stops[i].due.map { stop in stop >= due } ?? false) } ?? stops.count - 1
    }

    // MARK: In what order

    /// Goals reached, the latest first; two reached at the same moment, as they were written down (`latestReached`).
    /// (Goals in progress keep the order they were written down in, the order they come in.)
    static func latestReached(_ a: Goal, _ b: Goal) -> Bool {
        let x = a.reachedAt ?? "", y = b.reachedAt ?? ""
        if x != y { return x > y }
        return a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id < b.id
    }

    // MARK: Progress

    /// A week a goal has been going: its first day and the steps done in it (`GoalWeek`).
    struct Week: Hashable, Sendable {
        let start: DayKey
        var done: Int
    }

    /// How a goal is going (`GoalProgress`).
    struct Progress: Sendable {
        /// The weeks the goal has been going (twelve at most), oldest first, this week last, with the steps done in each.
        var weeks: [Week]
        /// Steps done in those weeks…
        var inWeeks: Int
        /// …and in all.
        var total: Int
        /// The steps done in those weeks, newest first.
        var done: [TaskItem]
        /// The steps still to do, soonest first (ones left open on earlier days lead).
        var open: [TaskItem]

        /// Nothing yet: this week, empty (the card of a goal not written down yet).
        static func none(today: DayKey) -> Progress {
            Progress(weeks: [Week(start: today.startOfWeek, done: 0)], inWeeks: 0, total: 0, done: [], open: [])
        }
    }

    /// How a goal is going, from its steps (`goalProgress`): every task tied to it that is loaded (they are asked for
    /// from `from(today:)` on, and `goal.doneBefore` counts the ones done before that).
    static func goalProgress(_ goal: Goal, steps: [TaskItem], today: DayKey) -> Progress {
        let thisWeek = today.startOfWeek
        let from = from(today: today)
        let done = stableSorted(steps.filter { $0.done && $0.date >= from }) { a, b in
            a.date != b.date ? (a.date > b.date ? .before : .after) : a.updatedAt > b.updatedAt ? .before : a.updatedAt < b.updatedAt ? .after : .same
        }
        // The goal's first week: the one it was written down in, or that of its first step if that came earlier.
        let born = goal.createdDay.startOfWeek
        var start = born < from ? from : born
        for t in done where t.date.startOfWeek < start {
            start = t.date.startOfWeek
        }
        let count = min(weeks, max(1, jsRound(Double(thisWeek.days(since: start)) / 7) + 1))
        var list = (0..<count).map { Week(start: thisWeek.adding(days: ($0 - count + 1) * 7), done: 0) }
        for t in done {
            // A step ticked ahead of its day counts now, in this week.
            let back = jsRound(Double(thisWeek.days(since: t.date.startOfWeek)) / 7)
            list[min(count - 1, max(0, count - 1 - back))].done += 1
        }
        let open = stableSorted(steps.filter { !$0.done }) { a, b in
            a.date != b.date ? (a.date < b.date ? .before : .after) : a.createdAt < b.createdAt ? .before : a.createdAt > b.createdAt ? .after : .same
        }
        return Progress(weeks: list, inWeeks: done.count, total: (goal.doneBefore ?? 0) + done.count, done: done, open: open)
    }

    /// What a day of this week holds for a goal (`DayMark`): a step done, one planned, one the AI suggests, or nothing yet.
    enum DayMark: Sendable {
        case done, plan, suggested, none
    }

    struct MarkedDay: Hashable, Sendable {
        let day: DayKey
        let mark: DayMark
        let today: Bool
    }

    /// This week, day by day, for a goal's steps and what the AI suggests for it (`weekMarks`).
    static func weekMarks(_ steps: [TaskItem], suggested: [GoalStep], today: DayKey) -> [MarkedDay] {
        let start = today.startOfWeek
        return (0..<7).map { i in
            let day = start.adding(days: i)
            let mark: DayMark = steps.contains { $0.date == day && $0.done } ? .done
                : steps.contains { $0.date == day && !$0.done } ? .plan
                : suggested.contains { $0.day == day } ? .suggested
                : .none
            return MarkedDay(day: day, mark: mark, today: day == today)
        }
    }

    // MARK: As JavaScript does it

    private enum Order { case before, same, after }

    /// A stable sort by a three-way comparison, like JavaScript's `Array.prototype.sort`.
    private static func stableSorted<T>(_ list: [T], by compare: (T, T) -> Order) -> [T] {
        list.enumerated().sorted { a, b in
            switch compare(a.element, b.element) {
            case .before: true
            case .after: false
            case .same: a.offset < b.offset
            }
        }.map(\.element)
    }

    /// `Math.round`: halves go up.
    private static func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }
}
