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
}
