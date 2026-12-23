import Foundation
import Observation

/// What the server found in the person's history for a day (`GET /api/tasks/habits`): the things they keep coming back
/// to, the surest first, and how many tasks a day of theirs usually holds (0: not known).
struct DayHabits: Codable, Equatable, Sendable {
    var habits: [Habit] = []
    var usual = 0
}

/// What a day is offered from the person's own history (`useHabits` on the web), and what they said to it: read for the
/// day on screen and kept while the app is open, so a day looked at again shows at once. Nothing is offered until the
/// answer has come or when it can't be had, and nothing is said about that: the day is whole without it.
@MainActor
@Observable
final class HabitStore {
    /// Read for one day, on one day: tomorrow the same day is asked about afresh.
    private struct Ask: Hashable {
        let day: DayKey
        let today: DayKey
    }

    private var found: [Ask: (answer: DayHabits, at: Date)] = [:]
    /// "Not now", remembered for weeks.
    private var passed: Passed
    /// The goals resting until tomorrow.
    private var rested: RestedGoals
    /// What was taken or waved away since the app was opened (not kept).
    private var dealt: [Suggest.Dealt] = []

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let account: String
    /// Where the answers are kept; nil: only in memory (the demo, whose tasks are too).
    @ObservationIgnored private let defaults: UserDefaults?

    /// How long what was read for a day is good for: after that it is read again, the old shown meanwhile.
    static let fresh: TimeInterval = 5 * 60
    /// Days leafed through quickly aren't asked about one by one: only the one the person stops on.
    static let pause: Duration = .milliseconds(150)

    init(backend: Backend, account: String, today: DayKey, defaults: UserDefaults?) {
        self.backend = backend
        self.account = account
        self.defaults = defaults
        passed = defaults.map { Passed.read(account: account, today: today, defaults: $0) } ?? Passed()
        rested = defaults.map(RestedGoals.read) ?? RestedGoals()
    }

    // MARK: Reading

    /// Asks about `day` (today or one of the next 31), unless it was read a moment ago. Cancelled when the person leafs on.
    func read(_ day: DayKey, today: DayKey) async {
        guard day >= today, day <= today.adding(days: Suggest.habitReach) else { return }
        let ask = Ask(day: day, today: today)
        if let had = found[ask] {
            if Date.now.timeIntervalSince(had.at) < Self.fresh { return }
        } else {
            do { try await Task.sleep(for: Self.pause) } catch { return }
        }
        guard let answer = try? await backend.habits(for: day, today: today) else { return }
        found = found.filter { $0.key.today == today }
        found[ask] = (answer, .now)
    }

    /// The habits to offer on `day`'s page after `steps`, the goals' steps on offer for it. `stored`: the day's tasks;
    /// `open`: the goals still being worked on.
    func offers(on day: DayKey, today: DayKey, stored: [TaskItem], steps: [GoalStep], open: Set<String>) -> [Habit] {
        guard let answer = found[Ask(day: day, today: today)]?.answer, !answer.habits.isEmpty else { return [] }
        let did = Suggest.dealtOn(day, dealt, onDay: Set(stored.map(\.id)), steps: steps)
        let passed = passed.since(today)
        return Suggest.offersFor(
            steps: steps, held: did.held, habits: answer.habits,
            onDay: stored.filter { !did.took.contains($0.id) }.map { ($0.title, $0.goalId) },
            usual: answer.usual, open: open, resting: day == today ? resting(today) : [],
            gone: { passed.isPassed($0, on: day) || did.habits.contains($0) },
            muted: passed.isMuted)
    }

    /// The goals that rest today: their step for today was added or waved away.
    func resting(_ today: DayKey) -> Set<String> { rested.on(today) }

    // MARK: What was done with the offers

    /// A step or a habit became `task` on `day`. A habit taken after all is no longer held against.
    func took(_ step: GoalStep? = nil, habit: Habit? = nil, as task: String, on day: DayKey) {
        dealt.append(.init(day: day, task: task, step: step, habit: habit?.key))
        if let habit { pass { $0.forget(habit.key) } }
    }

    /// A step waved away on `day`'s page (`on`), or that taken back.
    func waved(_ step: GoalStep, on day: DayKey, _ on: Bool) {
        if on {
            dealt.append(.init(day: day, step: step))
        } else {
            dealt.removeAll { $0.task == nil && $0.step?.id == step.id }
        }
    }

    /// A habit waved away for `day` (`on`), or that taken back.
    func pass(_ habit: Habit, on day: DayKey, _ on: Bool) {
        pass { $0.pass(habit.key, on: day, on) }
    }

    /// A goal rests for the rest of `today`, or wakes again (Undo).
    func rest(_ goalId: String, today: DayKey, _ on: Bool) {
        // An Undo pressed after midnight has nothing to wake: the goals rested yesterday are awake already.
        guard on || rested.day == today else { return }
        var goals = rested.on(today)
        if on { goals.insert(goalId) } else { goals.remove(goalId) }
        rested = RestedGoals(day: today, goals: goals)
        if let defaults { rested.save(defaults: defaults) }
    }

    /// Forgets everything, on this device too: the account's data was erased, or the account is gone.
    func forget() {
        found = [:]
        dealt = []
        passed = Passed()
        rested = RestedGoals()
        guard let defaults else { return }
        Passed.forget(account: account, defaults: defaults)
        rested.save(defaults: defaults)
    }

    private func pass(_ change: (inout Passed) -> Void) {
        var next = passed
        change(&next)
        guard next != passed else { return }
        passed = next
        if let defaults { next.save(account: account, defaults: defaults) }
    }
}
