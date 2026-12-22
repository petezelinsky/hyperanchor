import Foundation

/// What Analytics and its AI summary are about: a person's week, month or year.
struct AnalyticsPeriod: Hashable, Sendable {
    let account: String
    let period: Stats.Period
    /// How many back from now: 0, the one running.
    let offset: Int
    let today: DayKey
    /// (The dates below count from it.)
    let weekStart: Int

    var start: DayKey { Stats.bounds(period, offset: offset, today: today).start }
    /// "This week", "Last month", "Nov 9 – 15".
    var name: String { AnalyticsWords.period(period, offset: offset, today: today).name }
    /// The days its page needs.
    var range: ClosedRange<DayKey> { Stats.analyticsRange(period, offset: offset, today: today) }
    /// What the app knows its summary by.
    var summary: String { SummaryBook.key(account, period, start) }

    /// The page before any task has come: nothing done on any day, however long ago.
    var blank: Stats.Page {
        Stats.analytics(period, offset: offset, today: today, firstDay: DayKey(ordinal: 0)) { _ in [] }
    }
}

@MainActor
extension AnalyticsPeriod {
    /// The page's numbers; nil until the period's tasks have come (they would be half there).
    func page(_ store: TaskStore) -> Stats.Page? {
        guard store.knows(range) else { return nil }
        return Stats.analytics(period, offset: offset, today: today, firstDay: store.firstDay, byDate: store.tasks(on:))
    }

    /// The tasks done in it, as the page counts them.
    func done(_ store: TaskStore) -> Int? {
        guard store.knows(range) else { return nil }
        let end = Stats.bounds(period, offset: offset, today: today).end
        return (start.ordinal...end.ordinal).reduce(0) { $0 + store.tasks(on: DayKey(ordinal: $1)).count(where: \.done) }
    }

    /// What its summary is written from: each day's tasks in the person's own order.
    func summaryInput(_ store: TaskStore) -> SummaryInput {
        Stats.summaryInput(period, offset: offset, today: today, firstDay: store.firstDay) { day in
            let tasks = store.tasks(on: day)
            return tasks.contains { $0.position != nil } ? TaskSorting.inOrder(tasks) : tasks
        }
    }

    /// The periods whose summaries are read together: this one, the one before it, and those running now, so that each has
    /// its summary there when it comes on screen.
    var summaries: [(period: Stats.Period, start: DayKey)] {
        [(period, start), (period, Stats.bounds(period, offset: offset - 1, today: today).start)]
            + Stats.Period.allCases.map { ($0, Stats.bounds($0, offset: 0, today: today).start) }
    }
}
