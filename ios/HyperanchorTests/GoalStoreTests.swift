import XCTest
@testable import Hyperanchor

/// Waits until `check` says so (five seconds at most), asking every 50 ms; whether it did. For checks that ask a server.
@MainActor
func eventually(seconds: Double = 5, _ check: @MainActor () async -> Bool) async -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    while Date.now < end {
        if await check() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return await check()
}

/// A server with one goal due its week's steps and today's AI allowance used up.
actor LimitedServer: Backend {
    let goal: Goal
    private(set) var asked = 0

    init(goal: Goal) {
        self.goal = goal
    }

    nonisolated func setToken(_ token: String?) {}
    func fetchTasks(from: DayKey, to: DayKey) async throws -> [TaskItem] { [] }
    func createTask(_ task: TaskItem) async throws {}
    func updateTask(id: String, patch: TaskPatch) async throws {}
    func deleteTask(id: String) async throws {}

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        ("t", AppUser(name: "", email: "", image: nil))
    }

    func deleteAccount(appleAuthorizationCode: String?) async throws {}

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        GoalsSnapshot(goals: [goal], tasks: [], steps: [])
    }

    func planWeek(today: DayKey, weekStart: Int) async throws -> WeekPlan {
        asked += 1
        throw AIFailure.limit
    }
}

/// The goals' store on the demo server: the week planned, suggested steps added and waved away (and taken back), goals
/// written, changed, reached and deleted, offline and across launches, the Roadmap's obstacles and plans; with the
/// demo server's own summaries, usage, name and sample data, and Claude's size guesses.
@MainActor
final class GoalStoreTests: XCTestCase {
    /// A Thursday; its week (from Monday) is Oct 19 – 25.
    let day = DayKey("2026-10-22")!
    let week = DayKey("2026-10-19")!

    private func make(_ backend: Backend, cache: GoalCache? = nil, ai: Bool = true) -> (GoalStore, TaskStore) {
        let tasks = TaskStore(backend: backend, cache: nil)
        let today = day
        let goals = GoalStore(backend: backend, cache: cache, tasks: tasks, defaults: nil, today: { today }, weekStart: { 1 },
                              ai: { ai })
        return (goals, tasks)
    }

    private func demo(offline: Bool = false) -> DemoBackend {
        DemoBackend(today: day, seed: false, latency: .zero, offline: offline)
    }

    // MARK: The week's steps

    func testLoadingPlansTheWeekForAGoalWithAIPlanning() async {
        let (goals, _) = make(demo())
        await goals.load()
        XCTAssertTrue(goals.ready)
        XCTAssertEqual(goals.goals, [])
        let goal = goals.create(GoalDraft(title: "Run a 10K", due: Due(date: day.adding(days: 60), kind: .day), ai: true))
        XCTAssertEqual(goals.pendingCount, 1)
        let planned = await waitUntil { goals.steps.count == 3 }
        XCTAssertTrue(planned)
        XCTAssertEqual(goals.steps.map(\.day), [day, day.adding(days: 2), day.adding(days: 3)], "from today to the week's end")
        XCTAssertEqual(goals.goal(goal.id)?.plannedWeek, week)
        XCTAssertEqual(goals.planning, .idle)
        XCTAssertEqual(goals.stepsToOffer(on: day).map(\.day), [day], "one step a day for each goal")
        XCTAssertEqual(goals.stepsToOffer(on: day.adding(days: 2)).map(\.day), [day.adding(days: 2)])
        XCTAssertEqual(goals.stepsToOffer(on: day.adding(days: -1)), [], "a day gone by offers none")
    }

    func testAStepAddedBecomesATaskAndUndoPutsItBackOnOffer() async {
        let backend = demo()
        let (goals, tasks) = make(backend)
        await goals.load()
        let goal = goals.create(GoalDraft(title: "Run a 10K", ai: true))
        let planned = await waitUntil { goals.steps.count == 3 }
        XCTAssertTrue(planned)
        guard let step = goals.stepsToOffer(on: day).first else { return XCTFail("no step on offer today") }

        let notice = goals.addStep(step)
        XCTAssertEqual(notice.message, "Added to today")
        guard let task = tasks.tasks(on: day).first(where: { $0.title == step.title }) else { return XCTFail("no task for the step") }
        XCTAssertEqual(task.goalID, goal.id)
        XCTAssertEqual(task.sized, TaskSize(Sizes.size(forMinutes: Double(step.minutes)), by: .ai))
        XCTAssertFalse(goals.steps.contains(step))
        XCTAssertEqual(goals.rested, [goal.id])
        XCTAssertEqual(goals.stepsToOffer(on: day), [], "the goal rests until tomorrow")
        let saved = await waitUntil { tasks.pendingCount == 0 }
        XCTAssertTrue(saved)
        // The server has the step as added: reading again doesn't bring it back.
        await goals.load()
        XCTAssertFalse(goals.steps.contains(where: { $0.id == step.id }))
        XCTAssertEqual(goals.tasks(of: goal.id).map(\.id), [task.id])

        XCTAssertTrue(tasks.undo(notice.undo!))
        XCTAssertNil(tasks.task(task.id))
        XCTAssertTrue(goals.steps.contains(where: { $0.id == step.id }), "on offer again at once")
        XCTAssertEqual(goals.rested, [])
        let back = await waitUntil { tasks.pendingCount == 0 }
        XCTAssertTrue(back)
        await goals.load()
        XCTAssertTrue(goals.steps.contains(where: { $0.id == step.id }), "and on the server")
    }

    func testAStepWavedAwayAndBroughtBack() async throws {
        let backend = demo()
        let (goals, tasks) = make(backend)
        await goals.load()
        let goal = goals.create(GoalDraft(title: "Learn to juggle", ai: true))
        let planned = await waitUntil { goals.steps.count == 3 }
        XCTAssertTrue(planned)
        guard let step = goals.stepsToOffer(on: day).first else { return XCTFail("no step on offer today") }

        let notice = goals.dismissStep(step)
        XCTAssertEqual(notice.message, "Step dismissed")
        XCTAssertFalse(goals.steps.contains(step))
        XCTAssertEqual(goals.rested, [goal.id])
        let sent = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(sent)
        let offered = try await backend.fetchGoals(from: week, week: week).steps
        XCTAssertFalse(offered.contains(where: { $0.id == step.id }))

        XCTAssertEqual(tasks.undoLast(), "Step brought back")
        XCTAssertTrue(goals.steps.contains(step))
        XCTAssertEqual(goals.rested, [])
        let back = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(back)
        let again = try await backend.fetchGoals(from: week, week: week).steps
        XCTAssertTrue(again.contains(where: { $0.id == step.id }))
    }

    func testPlanningWaitsOnceTheDaysAllowanceIsUsedUp() async {
        let now = TaskItem.timestamp()
        let server = LimitedServer(goal: Goal(id: "g1", title: "Run", ai: true, createdAt: now, updatedAt: now))
        let (goals, _) = make(server)
        await goals.load()
        XCTAssertEqual(goals.planning, .limit)
        await goals.plan()
        await goals.load()
        XCTAssertEqual(goals.planning, .limit)
        let asked = await server.asked
        XCTAssertEqual(asked, 1, "not asked again for an hour")

        // Without the AI on the server nothing is asked at all.
        let (off, _) = make(server, ai: false)
        await off.load()
        XCTAssertEqual(off.planning, .idle)
        XCTAssertEqual(off.stepsToOffer(on: day), [])
        let still = await server.asked
        XCTAssertEqual(still, 1)
    }

    // MARK: Goals

    func testWritingChangingReachingAndDeletingGoals() async throws {
        let backend = demo()
        let (goals, tasks) = make(backend, ai: false)
        await goals.load()
        let a = goals.create(GoalDraft(title: "Paint the hallway"))
        let b = goals.create(GoalDraft(title: "Learn ten songs", due: Due(date: DayKey("2026-12-31")!, kind: .month)))
        XCTAssertEqual(goals.inProgress.map(\.id), [a.id, b.id])

        goals.update(b.id, GoalChange(title: "Learn twelve songs", due: .cleared))
        XCTAssertEqual(goals.goal(b.id)?.title, "Learn twelve songs")
        XCTAssertNil(goals.goal(b.id)?.due)
        goals.update(a.id, GoalChange(reached: true))
        XCTAssertEqual(goals.inProgress.map(\.id), [b.id])
        XCTAssertEqual(goals.reached.map(\.id), [a.id])

        let step = goals.newStep(for: b.id, title: "Learn the chords")
        XCTAssertEqual(step.date, day)
        XCTAssertEqual(goals.tasks(of: b.id).map(\.id), [step.id])
        XCTAssertEqual(goals.progress(of: goals.goal(b.id)!).open.map(\.id), [step.id])
        let saved = await waitUntil { goals.pendingCount == 0 && tasks.pendingCount == 0 }
        XCTAssertTrue(saved)
        let kept = try await backend.fetchGoals(from: Goals.from(today: day), week: week)
        XCTAssertEqual(kept.goals.map(\.title), ["Paint the hallway", "Learn twelve songs"])
        XCTAssertNotNil(kept.goals.first?.reachedAt)
        XCTAssertNil(kept.goals.last?.due)
        XCTAssertEqual(kept.tasks.map(\.id), [step.id])

        goals.remove(b.id)
        XCTAssertNil(goals.goal(b.id))
        XCTAssertNotNil(tasks.task(step.id), "its tasks stay")
        XCTAssertNil(tasks.task(step.id)?.goalID, "no longer tied to it")
        let gone = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(gone)
        let after = try await backend.fetchGoals(from: Goals.from(today: day), week: week)
        XCTAssertEqual(after.goals.map(\.id), [a.id])
        XCTAssertEqual(after.tasks, [])

        // Reading again keeps what is here.
        await goals.load()
        XCTAssertEqual(goals.goals.map(\.id), [a.id])
        XCTAssertNil(tasks.task(step.id)?.goalID)
    }

    func testAGoalDeletedBeforeItWasSentNeverReachesTheServer() async throws {
        let backend = demo(offline: true)
        let (goals, _) = make(backend)
        let goal = goals.create(GoalDraft(title: "Try pottery"))
        goals.update(goal.id, GoalChange(notes: "Once a week"))
        XCTAssertEqual(goals.pendingCount, 2)
        goals.remove(goal.id)
        XCTAssertEqual(goals.pendingCount, 0)
        XCTAssertEqual(goals.goals, [])
        await backend.setOffline(false)
        await goals.load()
        XCTAssertTrue(goals.ready)
        XCTAssertEqual(goals.goals, [])
        let kept = try await backend.fetchGoals(from: week, week: week)
        XCTAssertEqual(kept.goals, [])
    }

    func testGoalsWaitingToBeSavedOutliveTheApp() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let backend = demo(offline: true)
        let due = Due(date: DayKey("2027-05-31")!, kind: .month)
        let (first, _) = make(backend, cache: GoalCache(directory: dir, account: "google:1"))
        let goal = first.create(GoalDraft(title: "Visit Lisbon", due: due))
        first.saveNow()
        let cache = GoalCache(directory: dir, account: "google:1")
        let written = await waitUntil { cache.load()?.goals.isEmpty == false }
        XCTAssertTrue(written)

        let (second, _) = make(backend, cache: cache)
        XCTAssertEqual(second.goals.map(\.title), ["Visit Lisbon"])
        XCTAssertEqual(second.goals.first?.due, due)
        XCTAssertEqual(second.pendingCount, 1)
        XCTAssertNil(GoalCache(directory: dir, account: "google:2").load(), "each account has its own")

        await backend.setOffline(false)
        second.resume()
        let sent = await waitUntil { second.pendingCount == 0 && second.ready }
        XCTAssertTrue(sent)
        let kept = try await backend.fetchGoals(from: week, week: week)
        XCTAssertEqual(kept.goals.map(\.id), [goal.id])
        XCTAssertEqual(kept.goals.first?.due, due)
    }

    // MARK: The Roadmap

    func testObstaclesAreLookedForTakenOffAndPutBack() async throws {
        let backend = demo()
        let (goals, tasks) = make(backend)
        await goals.load()
        let goal = goals.create(GoalDraft(title: "Run a marathon", due: Due(date: day.adding(days: 120), kind: .day)))
        let saved = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(saved)

        await goals.lookAtObstacles(look: true)
        XCTAssertEqual(goals.obstacles.map(\.goalID), [goal.id])
        guard let obstacle = goals.obstacles.first else { return XCTFail("no obstacle") }
        XCTAssertEqual(obstacle.day, day.adding(days: 60))
        let key = goals.obstacleKey
        // Nothing changed: nothing is looked at again.
        await goals.lookAtObstacles(look: true)
        XCTAssertEqual(goals.obstacles, [obstacle])

        let notice = goals.removeObstacle(obstacle)
        XCTAssertEqual(notice.message, "Obstacle removed")
        XCTAssertEqual(goals.obstacles, [], "off the line at once")
        let off = await eventually { (try? await backend.fetchObstacles()) == [] }
        XCTAssertTrue(off)
        XCTAssertTrue(tasks.undo(notice.undo!))
        let back = await waitUntil { goals.obstacles == [obstacle] }
        XCTAssertTrue(back)
        let on = await eventually { (try? await backend.fetchObstacles()) == [obstacle] }
        XCTAssertTrue(on)

        // A new deadline: Claude looks again, and what it sees replaces what it saw.
        goals.update(goal.id, GoalChange(due: .set(Due(date: day.adding(days: 30), kind: .day))))
        XCTAssertNotEqual(goals.obstacleKey, key)
        let changed = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(changed)
        await goals.lookAtObstacles(look: true)
        XCTAssertEqual(goals.obstacles.map(\.day), [day.adding(days: 15)])
        XCTAssertNotEqual(goals.obstacles.first?.id, obstacle.id)
    }

    func testStepsForWhereAPlanRunsOutAreOfferedThenAdded() async {
        let backend = demo()
        let (goals, tasks) = make(backend)
        await goals.load()
        let goal = goals.create(GoalDraft(title: "Write a novel", due: Due(date: DayKey("2027-06-30")!, kind: .month)))
        let saved = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(saved)
        let from = day.adding(days: 10)
        let to = day.adding(days: 40)

        await goals.askPlan(for: goal.id, from: from, to: to)
        guard case .offer(let offered)? = goals.plans[goal.id] else { return XCTFail("no steps offered") }
        XCTAssertEqual(offered.map(\.day), [from, from.adding(days: 15), to])
        let notice = goals.addFromMap(offered.map { GoalStore.MapStep(goalID: goal.id, title: $0.title, day: $0.day, minutes: $0.minutes) })
        goals.dropPlan(goal.id)
        XCTAssertNil(goals.plans[goal.id])
        XCTAssertEqual(notice?.message, "Added 3 tasks")
        let added = goals.tasks(of: goal.id).sorted { $0.date < $1.date }
        XCTAssertEqual(added.map(\.title), offered.map(\.title))
        XCTAssertEqual(added.map(\.date), offered.map(\.day))
        XCTAssertEqual(added.map(\.sized), offered.map { (s: PlannedStep) -> TaskSize? in
            TaskSize(Sizes.size(forMinutes: Double(s.minutes)), by: .ai)
        })
        XCTAssertEqual(tasks.undoLast(), "3 tasks removed")
        XCTAssertEqual(goals.tasks(of: goal.id), [])

        // A goal reached has no plan to offer.
        goals.update(goal.id, GoalChange(reached: true))
        let reached = await waitUntil { goals.pendingCount == 0 }
        XCTAssertTrue(reached)
        await goals.askPlan(for: goal.id, from: from, to: to)
        XCTAssertEqual(goals.plans[goal.id], GoalStore.Plan.failed(GoalStore.planProblem(.failed)))
    }

    // MARK: The demo server

    func testTheDemoHasSomethingOfEverything() async throws {
        let backend = DemoBackend(today: day, latency: .zero)
        let (goals, tasks) = make(backend)
        await goals.load()
        await tasks.load(day.adding(days: -30)...day.adding(days: 10))
        XCTAssertEqual(goals.inProgress.map(\.due?.kind), [.month, .day, .year, nil])
        XCTAssertEqual(goals.reached.map(\.title), ["Read 12 books this year", "Move to the new flat"])
        XCTAssertEqual(goals.planning, .idle, "the goals planned by the AI have their steps for this week")
        let planned = goals.inProgress.filter(\.ai)
        XCTAssertEqual(planned.count, 2)
        XCTAssertEqual(Set(goals.stepsToOffer(on: day).map(\.goalID)), Set(planned.map(\.id)))
        guard let marathon = goals.goals.first(where: { $0.title == "Run a half marathon" }) else { return XCTFail("no marathon") }
        XCTAssertEqual(goals.weekMarks(of: marathon).map(\.mark), [.done, .empty, .empty, .suggested, .empty, .planned, .empty])
        XCTAssertEqual(goals.progress(of: marathon).total, 14)

        let today = tasks.tasks(on: day)
        XCTAssertTrue(today.contains(where: { $0.title == "Call Mom" }))
        XCTAssertFalse(today.contains(where: { $0.goalID != nil }), "no goal's step is on today")
        let all = Array(tasks.tasks.values)
        XCTAssertTrue(all.contains(where: { $0.sizeBy == .ai }))
        XCTAssertTrue(all.contains(where: { $0.sizeBy == .me }))
        XCTAssertTrue(all.contains(where: { $0.title == "Review the design feedback" && $0.progress == 0.5 }))
        XCTAssertTrue(all.contains(where: { $0.title == "Quarterly planning" && $0.offer != nil }))

        await goals.lookAtObstacles(look: false)
        XCTAssertEqual(goals.obstacles.count, 4)
        let summaries = try await backend.savedSummaries()
        XCTAssertEqual(summaries.map(\.period), [.week, .month])
    }

    func testASummaryWaitsForEnoughDoneThenIsKept() async throws {
        let backend = demo()
        let bounds = SummaryPeriod.week.bounds(offset: 0, today: day)
        XCTAssertEqual(bounds.start, week)
        let input = summaryInput(.week, start: bounds.start, end: bounds.end)
        do {
            _ = try await backend.summarize(input)
            XCTFail("a week with nothing done waits")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 0, need: 8))
        }
        for i in 0..<8 {
            try await backend.createTask(doneTask("Done \(i)", on: bounds.start.adding(days: i % 4)))
        }
        let answer = try await backend.summarize(input)
        let saved = try XCTUnwrap(answer.saved)
        XCTAssertEqual(saved.done, 8)
        XCTAssertEqual(saved.period, .week)
        let state = try await backend.summaryState(.week, start: bounds.start)
        XCTAssertEqual(state.current, saved)
        XCTAssertEqual(state.since, 8)
        let states = try await backend.summaryStates([(period: .week, start: bounds.start), (period: .day, start: day)])
        XCTAssertEqual(states[SummaryState.key(.week, start: bounds.start)]?.current, saved)
        XCTAssertNil(states[SummaryState.key(.day, start: day)]?.current)
        do {
            _ = try await backend.summarize(input)
            XCTFail("the next one waits for eight more")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 8, need: 16))
        }
        try await backend.deleteSummary(id: saved.id)
        let left = try await backend.savedSummaries()
        XCTAssertEqual(left, [])
        let after = try await backend.summaryState(.week, start: bounds.start)
        XCTAssertNil(after.current)
        XCTAssertEqual(after.since, 8, "a deleted summary still counts for the next one")
    }

    func testUsageHistoryEndsToday() async throws {
        let backend = demo()
        let usage = try await backend.usage(history: 14)
        let history = try XCTUnwrap(usage.history)
        XCTAssertEqual(history.count, 14)
        XCTAssertEqual(history.first?.day, day.adding(days: -13))
        XCTAssertEqual(history.last?.day, day)
        XCTAssertEqual(history.last?.tokens, usage.today.used)
        let most = try await backend.usage(history: 500)
        XCTAssertEqual(most.history?.count, 60)
        XCTAssertEqual(most.features?.goals, true)
    }

    func testRenamingTheAccount() async throws {
        let backend = demo()
        let name = try await backend.renameAccount("  Sam   Lee ")
        XCTAssertEqual(name, "Sam Lee")
        let signedIn = try await backend.signIn(provider: .apple, idToken: "t", nonce: nil, name: nil)
        XCTAssertEqual(signedIn.user.name, "Sam Lee")
        do {
            _ = try await backend.renameAccount("   ")
            XCTFail("an empty name isn't kept")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 400)
        }
    }

    // MARK: Size guesses

    func testClaudeSizesTasksThatHaveNone() async {
        let backend = demo()
        let tasks = TaskStore(backend: backend, cache: nil)
        let bank = tasks.create(title: "Call the bank", date: day)
        let flat = tasks.create(title: "Move to the new flat", date: day.adding(days: 1))
        let mine = tasks.create(title: "Mine", date: day, size: TaskSize(2))
        let sizes = SizeGuesser(backend: backend)
        sizes.sizeSoon(tasks, today: day)
        let sized = await waitUntil(seconds: 8) { tasks.task(bank.id)?.size != nil && tasks.task(flat.id)?.size != nil }
        XCTAssertTrue(sized)
        XCTAssertEqual(tasks.task(bank.id)?.sized, TaskSize(0, by: .ai))
        XCTAssertEqual(tasks.task(flat.id)?.sized, TaskSize(4, by: .ai))
        XCTAssertEqual(tasks.task(flat.id)?.offer, DemoBackend.offer)
        XCTAssertEqual(tasks.task(mine.id)?.sized, TaskSize(2), "a size the person picked stays")

        let guess = await sizes.guess("Call the bank")
        XCTAssertEqual(guess?.size, 0)
        await backend.setOffline(true)
        let again = await sizes.guess("  call THE bank ")
        XCTAssertEqual(again?.size, 0, "the same words are answered from memory")
        let other = await sizes.guess("Something else")
        XCTAssertNil(other, "offline: no guess")
        sizes.reset()
    }

    // MARK: Helpers

    private func summaryInput(_ period: SummaryPeriod, start: DayKey, end: DayKey) -> SummaryInput {
        SummaryInput(period: period, label: "This week", current: true, today: day, done: 0, planned: 0, upcoming: 0, activeDays: 0,
                     elapsedDays: 1, previous: nil, series: [], weekdays: [], doneTitles: [], openTitles: [], start: start, end: end)
    }

    private func doneTask(_ title: String, on date: DayKey) -> TaskItem {
        let now = TaskItem.timestamp()
        return TaskItem(id: TaskItem.newID(), date: date, title: title, notes: "", done: true, createdAt: now, updatedAt: now)
    }
}
