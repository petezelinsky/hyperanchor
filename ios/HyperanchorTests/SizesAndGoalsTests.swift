import XCTest
@testable import Hyperanchor

/// Sizes and goals on the wire and in the stores: what the server sends is read, what the app sends is what the server
/// takes (`parsePatch`, `parseGoal` in src/lib/validate.ts).
@MainActor
final class SizesAndGoalsTests: XCTestCase {
    private func json(_ value: some Encodable) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
    }

    func testATaskReadsItsSizeAndGoal() throws {
        let data = Data(#"{"id":"a","date":"2026-12-07","title":"Gym","description":"","done":false,"position":null,"goalId":"g1","size":3,"sizeBy":"ai","createdAt":"x","updatedAt":"x"}"#.utf8)
        let t = try JSONDecoder().decode(TaskItem.self, from: data)
        XCTAssertEqual(t.size, .l)
        XCTAssertEqual(t.sizeBy, .ai)
        XCTAssertEqual(t.goalId, "g1")
        // A size from before anyone said who gave it is the person's.
        let mine = try JSONDecoder().decode(TaskItem.self, from: Data(#"{"id":"a","date":"2026-12-07","title":"Gym","description":"","done":false,"size":1,"createdAt":"x","updatedAt":"x"}"#.utf8))
        XCTAssertEqual(mine.sizeBy, .me)
        // A size this app doesn't know reads as none; an older server sends neither.
        let odd = try JSONDecoder().decode(TaskItem.self, from: Data(#"{"id":"a","date":"2026-12-07","title":"Gym","description":"","done":false,"size":9,"createdAt":"x","updatedAt":"x"}"#.utf8))
        XCTAssertNil(odd.size)
        XCTAssertNil(odd.sizeBy)
        XCTAssertNil(odd.goalId)
    }

    func testAPatchSendsNullToLetAGoalGo() throws {
        XCTAssertTrue(try json(TaskPatch(goal: .cleared)).keys.contains("goalId"))
        XCTAssertTrue(try json(TaskPatch(goal: .cleared))["goalId"] is NSNull)
        XCTAssertEqual(try json(TaskPatch(goal: .to("g1")))["goalId"] as? String, "g1")
        // A size goes with who gave it; Claude's guess put back by an Undo says so (`restore`); none is null.
        let mine = try json(TaskPatch(size: .to(.xl, by: .me)))
        XCTAssertEqual(mine["size"] as? Int, 4)
        XCTAssertEqual(mine["sizeBy"] as? String, "me")
        XCTAssertNil(mine["restore"])
        let restored = try json(TaskPatch(size: .to(.s, by: .ai, restore: true)))
        XCTAssertEqual(restored["sizeBy"] as? String, "ai")
        XCTAssertEqual(restored["restore"] as? Bool, true)
        XCTAssertTrue(try json(TaskPatch(size: .cleared))["size"] is NSNull)
        let queued = try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(size: .to(.s, by: .ai, restore: true))))
        XCTAssertEqual(queued.size, .to(.s, by: .ai, restore: true))
        XCTAssertEqual(try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(size: .cleared))).size, SizeChange.cleared)
        // Unchanged fields stay out.
        XCTAssertEqual(try json(TaskPatch(done: true)).keys.sorted(), ["done"])
        // The queue on disk keeps the difference between "let go" and "unchanged".
        let back = try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(goal: .cleared)))
        XCTAssertEqual(back.goal, .cleared)
        XCTAssertNil(try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(done: true))).goal)
    }

    func testRestoringBringsBackTheGoalAndTheSize() {
        let old = TaskItem(id: "a", date: DayKey("2026-12-07")!, title: "Gym", notes: "", done: false, goalId: "g1", size: .m, sizeBy: .ai,
                           createdAt: "x", updatedAt: "x")
        var now = old
        now.goalId = nil
        now.size = .xl
        now.sizeBy = .me
        XCTAssertEqual(TaskPatch.restoring(old, from: now).applied(to: now), old)
        var unsized = old
        unsized.size = nil
        unsized.sizeBy = nil
        XCTAssertEqual(TaskPatch.restoring(unsized, from: now).applied(to: now).size, nil)
    }

    func testClaudesGuessNeverTakesThePlaceOfThePersonsPick() {
        let mine = TaskItem(id: "a", date: DayKey("2026-12-07")!, title: "Gym", notes: "", done: false, size: .m, sizeBy: .me, createdAt: "x", updatedAt: "x")
        XCTAssertEqual(TaskPatch(size: .to(.xs, by: .ai)).applied(to: mine).size, .m)
        // Unless it is put back by an Undo of that pick.
        let back = TaskPatch(size: .to(.xs, by: .ai, restore: true)).applied(to: mine)
        XCTAssertEqual(back.size, .xs)
        XCTAssertEqual(back.sizeBy, .ai)
        var guessed = mine
        guessed.sizeBy = .ai
        XCTAssertEqual(TaskPatch(size: .to(.xs, by: .ai)).applied(to: guessed).size, .xs)
    }

    func testSizesWeighAndCountAsOnTheWeb() {
        XCTAssertEqual(TaskSize.allCases.map(\.tag), ["XS", "S", "M", "L", "XL", "XXL"])
        XCTAssertEqual(TaskSize.allCases.map(\.weight), [1, 1, 2, 2, 3, 3])
        XCTAssertEqual(TaskSize.allCases.map(\.effort), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(TaskSize.m.word, "Some effort")
        XCTAssertEqual(TaskSize.m.time, "about an hour")
        // minutesToSize in src/lib/sizes.ts.
        XCTAssertEqual([0, 5, 6, 30, 31, 90, 91, 240, 241, 480, 481].map { TaskSize(minutes: $0) },
                       [.xs, .xs, .s, .s, .m, .m, .l, .l, .xl, .xl, .xxl])
    }

    func testAGoalPatchSendsTheDeadlineWhole() throws {
        let day = DayKey("2027-04-30")!
        let on = try json(GoalPatch(due: .on(day, .month)))
        XCTAssertEqual(on["due"] as? String, "2027-04-30")
        XCTAssertEqual(on["dueKind"] as? String, "month")
        let none = try json(GoalPatch(due: .noRush))
        XCTAssertTrue(none["due"] is NSNull)
        XCTAssertTrue(none["dueKind"] is NSNull)
        XCTAssertEqual(try json(GoalPatch(title: "Run")).keys.sorted(), ["title"])
    }

    func testAWeekIsPlannedOnce() {
        let week = DayKey("2026-12-07")!
        XCTAssertTrue(GoalMath.needsPlan(nil, week: week))
        XCTAssertFalse(GoalMath.needsPlan(week, week: week))
        // Weeks that start a day apart (Sunday for Monday) are the same week.
        XCTAssertFalse(GoalMath.needsPlan(week.adding(days: -1), week: week))
        XCTAssertTrue(GoalMath.needsPlan(week.adding(days: -7), week: week))
        XCTAssertEqual(GoalMath.from(today: DayKey("2026-12-09")!), DayKey("2026-09-21")!)
    }

    func testATakenStepIsATaskOfItsGoalAndUndoGivesItBack() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let store = TaskStore(backend: backend, cache: nil)
        let step = GoalStep(id: "s1", goalId: "g1", title: "Easy 4 km", day: today.adding(days: -1), minutes: 30, state: .new)
        var back = false
        let notice = store.takeStep(step, today: today) { back = true }
        let task = try XCTUnwrap(store.tasks(on: today).first)
        XCTAssertEqual(task.goalId, "g1")
        XCTAssertEqual(task.title, "Easy 4 km")
        // Its size from the step's minutes, as Claude's guess.
        XCTAssertEqual(task.size, .s)
        XCTAssertEqual(task.sizeBy, .ai)
        XCTAssertEqual(notice.message, "Added to today")
        XCTAssertTrue(store.undo(notice.undo!))
        XCTAssertTrue(back)
        XCTAssertTrue(store.tasks(on: today).isEmpty)
    }

    func testSizeAndGoalChangesCanBeTakenBack() {
        let today = DayKey("2026-12-07")!
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        let t = store.create(title: "Gym", date: today, size: .m, sizeBy: .ai)
        store.setSize(t.id, .l)
        XCTAssertEqual(store.task(t.id)?.size, .l)
        XCTAssertEqual(store.task(t.id)?.sizeBy, .me)
        // Undo puts Claude's guess back.
        XCTAssertEqual(store.undoLast(), "Size change undone")
        XCTAssertEqual(store.task(t.id)?.size, .m)
        XCTAssertEqual(store.task(t.id)?.sizeBy, .ai)
        // Picking the size Claude guessed makes it the person's.
        store.setSize(t.id, .m)
        XCTAssertEqual(store.task(t.id)?.sizeBy, .me)
        XCTAssertEqual(store.undoLast(), "Size change undone")
        // A first size taken back leaves none.
        let u = store.create(title: "Read", date: today)
        store.setSize(u.id, .s)
        XCTAssertEqual(store.undoLast(), "Size change undone")
        XCTAssertNil(store.task(u.id)?.size)
        store.link(t.id, to: "g1")
        XCTAssertEqual(store.task(t.id)?.goalId, "g1")
        XCTAssertEqual(store.undoLast(), "Goal change undone")
        XCTAssertNil(store.task(t.id)?.goalId)
    }

    func testGuessesKeptOnTheServerFillOnlyTasksWithoutASize() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let store = TaskStore(backend: backend, cache: nil)
        let bare = store.create(title: "Water the plants", date: today)
        let sized = store.create(title: "Gym", date: today, size: .l)
        XCTAssertEqual(store.waitingIDs, [bare.id, sized.id])
        store.sized([bare.id: .xs, sized.id: .xxl])
        XCTAssertEqual(store.task(bare.id)?.size, .xs)
        XCTAssertEqual(store.task(bare.id)?.sizeBy, .ai)
        XCTAssertEqual(store.task(sized.id)?.size, .l)
        // The server sizes only those without one, as guesses.
        _ = try await backend.createTask(TaskItem(id: "t1", date: today, title: "Water the plants", notes: "", done: false, createdAt: "x", updatedAt: "x"), stepId: nil)
        _ = try await backend.createTask(TaskItem(id: "t2", date: today, title: "Gym", notes: "", done: false, size: .l, createdAt: "x", updatedAt: "x"), stepId: nil)
        let batch = try await backend.guessSizes(ids: ["t1", "t2"])
        XCTAssertEqual(batch.sizes, ["t1": .xs])
    }

    func testTasksWithoutASizeGetClaudesGuessInTheBackground() async throws {
        SizeHold.reset()
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let store = TaskStore(backend: backend, cache: nil)
        var wanted = false
        let sizing = SizeGuessing(backend: backend, store: store, today: { today }, allowed: { wanted })
        let bare = store.create(title: "Water the plants", date: today)
        let mine = store.create(title: "Gym", date: today, size: .l)
        for _ in 0..<100 where store.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.pendingCount, 0)
        // Turned off: nothing is asked.
        sizing.soon(after: 0)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(store.task(bare.id)?.size)
        wanted = true
        sizing.soon(after: 0)
        for _ in 0..<100 where store.task(bare.id)?.size == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.task(bare.id)?.size, .xs)
        XCTAssertEqual(store.task(bare.id)?.sizeBy, .ai)
        XCTAssertEqual(store.task(mine.id)?.size, .l)
        XCTAssertEqual(store.task(mine.id)?.sizeBy, .me)
    }

    func testANewTaskWhileGuessesAreOutDoesNotCutThemShort() async throws {
        SizeHold.reset()
        let today = DayKey("2026-12-07")!
        let backend = SlowSizer()
        let store = TaskStore(backend: backend, cache: nil)
        let sizing = SizeGuessing(backend: backend, store: store, today: { today }, allowed: { true })
        let first = store.create(title: "Water the plants", date: today)
        for _ in 0..<100 where store.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        sizing.soon(after: 0)
        try await Task.sleep(for: .milliseconds(100))
        // A new task while the guesses are out: the wait for the next look starts over, the request goes on.
        sizing.soon(after: 0)
        for _ in 0..<100 where store.task(first.id)?.size == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.task(first.id)?.size, .s)
        XCTAssertEqual(store.task(first.id)?.sizeBy, .ai)
        XCTAssertFalse(SizeHold.holding, "a request given up on here is no refusal to wait out")
    }

    func testNothingIsAskedWhileTheAppIsAway() async throws {
        SizeHold.reset()
        let today = DayKey("2026-12-07")!
        let backend = SlowSizer()
        let store = TaskStore(backend: backend, cache: nil)
        let sizing = SizeGuessing(backend: backend, store: store, today: { today }, allowed: { true })
        let task = store.create(title: "Water the plants", date: today)
        for _ in 0..<100 where store.pendingCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        sizing.sleep()
        sizing.soon(after: 0)
        try await Task.sleep(for: .milliseconds(150))
        let asked = await backend.asked
        XCTAssertEqual(asked, 0)
        sizing.wake()
        for _ in 0..<300 where store.task(task.id)?.size == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.task(task.id)?.size, .s)
    }

    func testAGoalPlannedElsewhereIsNotAskedAboutAgainAndAgain() async throws {
        let today = DayKey("2026-12-07")!
        let backend = PlannedElsewhere(week: today.startOfWeek)
        let goals = GoalStore(backend: backend, cache: nil)
        await goals.load(today: today, weekStart: 1, aiOffered: true)
        // The server had nothing left to plan: the goals are read again, and they say the week is planned.
        for _ in 0..<100 where goals.goals.first?.plannedWeek == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(goals.goals.first?.plannedWeek, today.startOfWeek)
        await goals.planIfDue()
        let plans = await backend.plans
        XCTAssertEqual(plans, 1)
    }

    func testAsManyGoalsAsAPersonNeeds() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        for i in 0..<6 { _ = try await backend.createGoal(Goal(title: "Goal \(i)", notes: "", ai: true)) }
        let goals = try await backend.fetchGoals(from: GoalMath.from(today: today), week: today.startOfWeek)
        XCTAssertEqual(goals.goals.filter { !$0.reached }.count, 6)
        // Planned four at a time; the rest on the next call.
        let first = try await backend.planSteps(today: today, weekStart: 1)
        XCTAssertEqual(first.planned.count, 4)
        XCTAssertEqual(first.more, true)
        let second = try await backend.planSteps(today: today, weekStart: 1)
        XCTAssertEqual(second.planned.count, 2)
        XCTAssertEqual(second.more, false)
    }

    func testTheDemoGuessesASizeAndNamesATaskLikeIt() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, latency: .zero)
        let guess = try await backend.guessSize(title: "Water the plants on the balcony")
        XCTAssertEqual(guess.size, .xs)
        XCTAssertNotNil(guess.like)
        let goals = try await backend.fetchGoals(from: GoalMath.from(today: today), week: today.startOfWeek)
        XCTAssertEqual(goals.goals.count, 4)
        XCTAssertEqual(goals.goals.filter(\.reached).count, 1)
        XCTAssertFalse(goals.tasks.isEmpty)
        XCTAssertFalse(goals.steps.isEmpty)
    }
}

/// A server that takes its time sizing and, as URLSession does, gives up when the task asking is cancelled.
private actor SlowSizer: Backend {
    private(set) var asked = 0
    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) { ([], nil) }
    func createTask(_ task: TaskItem, stepId: String?) async throws {}
    func updateTask(id: String, patch: TaskPatch) async throws {}
    func deleteTask(id: String, stepBack: Bool) async throws {}
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        throw APIError.unauthorized
    }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}
    nonisolated func setToken(_ token: String?) {}
    func guessSizes(ids: [String]) async throws -> SizeBatch {
        asked += 1
        try await Task.sleep(for: .milliseconds(300))
        return SizeBatch(sizes: Dictionary(uniqueKeysWithValues: ids.map { ($0, TaskSize.s) }))
    }
}

/// A server whose goal was planned elsewhere in the meantime: the first read shows it due, the plan finds nothing to do.
private actor PlannedElsewhere: Backend {
    let goal = Goal(title: "Run a half marathon", ai: true)
    let week: DayKey
    private(set) var plans = 0
    private var reads = 0
    init(week: DayKey) { self.week = week }
    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) { ([], nil) }
    func createTask(_ task: TaskItem, stepId: String?) async throws {}
    func updateTask(id: String, patch: TaskPatch) async throws {}
    func deleteTask(id: String, stepBack: Bool) async throws {}
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        throw APIError.unauthorized
    }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}
    nonisolated func setToken(_ token: String?) {}
    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        reads += 1
        var g = goal
        if reads > 1 { g.plannedWeek = self.week }
        return GoalsSnapshot(goals: [g], tasks: [], steps: [])
    }
    func planSteps(today: DayKey, weekStart: Int) async throws -> StepPlan {
        plans += 1
        return StepPlan(week: week, planned: [], steps: [], more: false, left: nil)
    }
}
