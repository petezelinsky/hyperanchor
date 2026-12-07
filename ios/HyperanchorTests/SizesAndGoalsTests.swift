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
        let data = Data(#"{"id":"a","date":"2026-12-07","title":"Gym","description":"","done":false,"position":null,"goalId":"g1","size":3,"createdAt":"x","updatedAt":"x"}"#.utf8)
        let t = try JSONDecoder().decode(TaskItem.self, from: data)
        XCTAssertEqual(t.size, .l)
        XCTAssertEqual(t.goalId, "g1")
        // A size this app doesn't know reads as none; an older server sends neither.
        let odd = try JSONDecoder().decode(TaskItem.self, from: Data(#"{"id":"a","date":"2026-12-07","title":"Gym","description":"","done":false,"size":9,"createdAt":"x","updatedAt":"x"}"#.utf8))
        XCTAssertNil(odd.size)
        XCTAssertNil(odd.goalId)
    }

    func testAPatchSendsNullToLetAGoalGo() throws {
        XCTAssertTrue(try json(TaskPatch(goal: .cleared)).keys.contains("goalId"))
        XCTAssertTrue(try json(TaskPatch(goal: .cleared))["goalId"] is NSNull)
        XCTAssertEqual(try json(TaskPatch(goal: .to("g1")))["goalId"] as? String, "g1")
        XCTAssertEqual(try json(TaskPatch(size: .xl))["size"] as? Int, 4)
        // Unchanged fields stay out.
        XCTAssertEqual(try json(TaskPatch(done: true)).keys.sorted(), ["done"])
        // The queue on disk keeps the difference between "let go" and "unchanged".
        let back = try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(goal: .cleared)))
        XCTAssertEqual(back.goal, .cleared)
        XCTAssertNil(try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(done: true))).goal)
    }

    func testRestoringBringsBackTheGoalAndTheSize() {
        let old = TaskItem(id: "a", date: DayKey("2026-12-07")!, title: "Gym", notes: "", done: false, goalId: "g1", size: .m, createdAt: "x", updatedAt: "x")
        var now = old
        now.goalId = nil
        now.size = .xl
        XCTAssertEqual(TaskPatch.restoring(old, from: now).applied(to: now), old)
    }

    func testSizesWeighAndCountAsOnTheWeb() {
        XCTAssertEqual(TaskSize.allCases.map(\.tag), ["XS", "S", "M", "L", "XL", "XXL"])
        XCTAssertEqual(TaskSize.allCases.map(\.weight), [1, 1, 2, 2, 3, 3])
        XCTAssertEqual(TaskSize.allCases.map(\.effort), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(TaskSize.m.word, "Some effort")
        XCTAssertEqual(TaskSize.m.time, "about an hour")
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
        XCTAssertEqual(notice.message, "Added to today")
        XCTAssertTrue(store.undo(notice.undo!))
        XCTAssertTrue(back)
        XCTAssertTrue(store.tasks(on: today).isEmpty)
    }

    func testSizeAndGoalChangesCanBeTakenBack() {
        let today = DayKey("2026-12-07")!
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        let t = store.create(title: "Gym", date: today, size: .m)
        store.setSize(t.id, .l)
        XCTAssertEqual(store.task(t.id)?.size, .l)
        XCTAssertEqual(store.undoLast(), "Size changed back")
        XCTAssertEqual(store.task(t.id)?.size, .m)
        store.link(t.id, to: "g1")
        XCTAssertEqual(store.task(t.id)?.goalId, "g1")
        XCTAssertEqual(store.undoLast(), "Goal change undone")
        XCTAssertNil(store.task(t.id)?.goalId)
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
