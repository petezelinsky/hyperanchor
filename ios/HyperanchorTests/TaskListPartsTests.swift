import XCTest
@testable import Hyperanchor

/// What the task lists add for sizes, parts and goals: Today's "From your goals" group, the new task's size, and search
/// finding a task by its parts.
@MainActor
final class TaskListPartsTests: XCTestCase {
    let today = DayKey("2026-11-13")!

    private func task(_ title: String, _ date: DayKey, done: Bool = false) -> TaskItem {
        let stamp = TaskItem.timestamp(date.date().addingTimeInterval(8 * 3600))
        return TaskItem(id: title, date: date, title: title, notes: "", done: done, position: nil, createdAt: stamp, updatedAt: stamp)
    }

    private func step(_ id: String) -> GoalStep {
        GoalStep(id: id, goalID: "g-\(id)", title: "Step \(id)", day: today, minutes: 20)
    }

    func testGoalStepsSitAfterWhatsLeftAndBeforeEarlierDays() {
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [task("a", today)],
                                       carried: [task("old", today.adding(days: -1))], offered: [step("1"), step("2")]))
        XCTAssertEqual(rows.map(\.id), ["new", "a", "fold.goals", "step.1", "step.2", "goals.note", "fold.earlier"])
    }

    func testFoldedGoalStepsShowOnlyTheirCount() {
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [], offered: [step("1")], goalsOpen: false))
        XCTAssertEqual(rows.map(\.id), ["new", "cleared", "fold.goals"])
        guard case .fold(.goals, let count, let open) = rows[2].kind else { return XCTFail("no goals fold") }
        XCTAssertEqual(count, 1)
        XCTAssertFalse(open)
    }

    func testNoStepsNoGroup() {
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [task("a", today)]))
        XCTAssertFalse(rows.contains { $0.id == "fold.goals" || $0.id == "goals.note" })
    }

    func testANewTaskTakesThePersonsPick() {
        let size = ComposerSize()
        XCTAssertNil(size.taken(sizing: true).size)
        size.choose(1)
        let taken = size.taken(sizing: false)
        XCTAssertEqual(taken.size, TaskSize(1, by: .me))
        XCTAssertNil(taken.split)
        size.reset()
        XCTAssertNil(size.taken(sizing: true).size)
    }

    func testSearchFindsATaskByItsParts() {
        var big = task("Move flat", today)
        big.parts = [TaskPart(id: "p1", title: "Book the van", done: false)]
        XCTAssertTrue(TaskSorting.matches(big, query: "van"))
        XCTAssertFalse(TaskSorting.matches(big, query: "piano"))
    }
}
