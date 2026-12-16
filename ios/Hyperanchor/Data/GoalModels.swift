import Foundation

/// What `GET /api/goals?from=&week=` answers: every goal (oldest first), the tasks tied to goals from `from` on (their
/// steps, done or not), and the steps the AI suggested for the week that are still on offer.
struct GoalsSnapshot: Decodable, Hashable, Sendable {
    var goals: [Goal]
    var tasks: [TaskItem]
    var steps: [GoalStep]
}

/// Why a goal wasn't kept, beyond what any request can meet (`APIError`).
enum GoalFailure: String, Error, Sendable {
    /// Past the guard against runaway scripts (a thousand goals): 422 `too_many`.
    case tooMany = "too_many"
}

/// What `POST /api/goals/steps` answers: the week planned (its first day), the goals planned for it, the steps on
/// offer for it now, whether more goals still wait for theirs (ask again), and the tokens left today when any were
/// spent.
struct WeekPlan: Decodable, Hashable, Sendable {
    var week: DayKey
    var planned: [String]
    var steps: [GoalStep]
    var more: Bool
    var left: Int?

    enum CodingKeys: String, CodingKey { case week, planned, steps, more, left }

    init(week: DayKey, planned: [String], steps: [GoalStep], more: Bool = false, left: Int? = nil) {
        self.week = week
        self.planned = planned
        self.steps = steps
        self.more = more
        self.left = left
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = try c.decode(DayKey.self, forKey: .week)
        planned = try c.decodeIfPresent([String].self, forKey: .planned) ?? []
        steps = try c.decodeIfPresent([GoalStep].self, forKey: .steps) ?? []
        more = try c.decodeIfPresent(Bool.self, forKey: .more) ?? false
        left = try c.decodeIfPresent(Int.self, forKey: .left)
    }
}

/// What `POST /api/goals/obstacles` answers: the obstacles of the goals still open, the goals Claude looked at, and
/// whether others still wait for a look (ask again).
struct ObstacleLook: Decodable, Hashable, Sendable {
    var obstacles: [Obstacle]
    var looked: [String]
    var more: Bool

    enum CodingKeys: String, CodingKey { case obstacles, looked, more }

    init(obstacles: [Obstacle], looked: [String] = [], more: Bool = false) {
        self.obstacles = obstacles
        self.looked = looked
        self.more = more
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        obstacles = try c.decodeIfPresent([Obstacle].self, forKey: .obstacles) ?? []
        looked = try c.decodeIfPresent([String].self, forKey: .looked) ?? []
        more = try c.decodeIfPresent(Bool.self, forKey: .more) ?? false
    }
}

/// A step Claude suggests for where a goal's plan runs out (`POST /api/goals/:id/plan`): only offered, nothing is kept
/// until the person adds it (as a task tied to the goal, sized by its minutes).
struct PlannedStep: Codable, Hashable, Sendable {
    var title: String
    var day: DayKey
    var minutes: Int
}

/// Claude's guess for a title being written (`POST /api/tasks/size` with a title): nothing is kept.
struct SizeGuess: Hashable, Sendable {
    /// A task of the person's that reads like it, of the same size: what the guess was likened to.
    struct Like: Codable, Hashable, Sendable {
        var title: String
        var date: DayKey
    }

    /// 0…5.
    var size: Int
    var like: Like?
    /// For a big task of several jobs: the parts Claude offers.
    var split: [SplitPart]?
}

/// Sizes Claude guessed for tasks that had none (`POST /api/tasks/size` with ids), kept on the server as its guesses.
struct SizeGuesses: Hashable, Sendable {
    /// Size by task id: only tasks that still had no size.
    var sizes: [String: Int]
    /// The parts Claude offers, by task id: only for open tasks in one piece without an offer yet.
    var splits: [String: [SplitPart]]
    /// Why the rest weren't sized (the day's guesses ran out midway, say); nil when every one was.
    var failure: AIFailure?
}
