import Foundation

/// What Claude sees coming on the way to a goal (`Obstacle` in src/lib/types.ts): the day it is likely to start, what it
/// is, why it comes, and a step that goes round it ahead of time (empty when there is none). The Roadmap marks it on the
/// way to the goal; "Not an obstacle" takes it off.
struct Obstacle: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var goalId: String
    var day: DayKey
    var title: String
    var why: String
    var step: String
    /// The planned step it will hit, when it is about one: it moves with that step's day.
    var taskId: String?
}

/// A step Claude offers for where a goal's plan runs out (`Idea` in world.ts; "Plan next steps" on the Roadmap): nothing
/// is kept until the person adds it.
struct PlanIdea: Codable, Hashable, Sendable {
    var title: String
    var day: DayKey
    var minutes: Int
}
