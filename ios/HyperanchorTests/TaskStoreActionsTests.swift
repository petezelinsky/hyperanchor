import XCTest
@testable import Hyperanchor

/// The web's actions on the task store: manual order with renumbering, new tasks at the top in the order written,
/// undo of the last 20 actions, and every task left open on earlier days.
@MainActor
final class TaskStoreActionsTests: XCTestCase {
    let today = DayKey("2026-11-13")!

    private func makeStore(_ backend: Backend = DemoBackend(today: DayKey("2026-11-13")!, seed: false, latency: .zero)) -> TaskStore {
        TaskStore(backend: backend, cache: nil)
    }

    private func titles(_ store: TaskStore, on day: DayKey) -> [String] {
        store.openInOrder(on: day).map(\.title)
    }

    func testNewTasksLandAtTheTopInTheOrderWritten() {
        let store = makeStore()
        store.create(title: "Old one", date: today)
        store.create(title: "Old two", date: today)
        let a = store.createAtTop(title: "A", date: today)
        let b = store.createAtTop(title: "B", date: today, after: a.id)
        store.createAtTop(title: "C", date: today, after: b.id)
        XCTAssertEqual(titles(store, on: today), ["A", "B", "C", "Old one", "Old two"])
        // A new run starts at the top again.
        store.createAtTop(title: "D", date: today)
        XCTAssertEqual(titles(store, on: today).first, "D")
    }

    /// A long run written in one go (the web's `createAtTop`): halving the gap each time would run out after some twenty.
    func testALongRunOfNewTasksKeepsItsOrder() {
        let store = makeStore()
        store.create(title: "Old", date: today)
        var after: String?
        for i in 1...100 { after = store.createAtTop(title: "\(i)", date: today, after: after).id }
        XCTAssertEqual(titles(store, on: today), (1...100).map(String.init) + ["Old"])
        let places = store.openInOrder(on: today).map(TaskSorting.place(of:))
        XCTAssertEqual(Set(places).count, places.count, "every task keeps a place of its own")
    }

    func testPlacingRenumbersWhenTheGapRunsOut() {
        let store = makeStore()
        let ids = ["1", "2", "3"].map { store.create(title: $0, date: today, position: Double($0)! * 0.000_000_1).id }
        // Two neighbours at 1e-7 and 2e-7 apart: halving the gap again and again leaves no number in between in time.
        for _ in 0..<60 {
            store.place(ids[2], on: today, at: 1, today: today)
            store.place(ids[1], on: today, at: 1, today: today)
        }
        let order = titles(store, on: today)
        XCTAssertEqual(Set(order), ["1", "2", "3"])
        let places = store.openInOrder(on: today).map(TaskSorting.place(of:))
        XCTAssertEqual(places, places.sorted())
        XCTAssertEqual(Set(places).count, 3, "every task keeps a place of its own")
    }

    /// Tasks written by hand can be taken back like anything else: a run of them one by one, a handful at once together.
    func testTasksJustWrittenCanBeTakenBack() {
        let store = makeStore()
        for title in ["A", "B"] { store.rememberAdded([store.create(title: title, date: today).id]) }
        XCTAssertEqual(store.undoLast(), "Task removed")
        XCTAssertEqual(titles(store, on: today), ["A"])
        let more = ["C", "D", "E"].map { store.create(title: $0, date: today).id }
        store.rememberAdded(more)
        store.remove(more[1])
        XCTAssertEqual(store.undoLast(), "3 tasks removed")
        XCTAssertEqual(titles(store, on: today), ["A"])
        XCTAssertEqual(store.undoLast(), "Task removed")
        XCTAssertEqual(titles(store, on: today), [])
    }

    func testMovingToAnotherDayAndUndo() {
        let store = makeStore()
        let t = store.create(title: "Call Mom", date: today)
        let notice = store.moveTo(t.id, today.adding(days: 1), today: today)
        XCTAssertEqual(notice?.message, "Moved to tomorrow")
        XCTAssertEqual(store.task(t.id)?.date, today.adding(days: 1))
        XCTAssertEqual(store.undoLast(), "Moved back to today")
        XCTAssertEqual(store.task(t.id)?.date, today)
        XCTAssertNil(store.undoLast())
    }

    /// A task moved goes to the end of the day it moves to; Undo puts it back in the place it had.
    func testAMovedTaskGoesToTheEndAndBackToItsOwnPlace() {
        let store = makeStore()
        let tomorrow = today.adding(days: 1)
        let ids = ["A", "B", "C"].map { store.create(title: $0, date: today).id }
        for title in ["X", "Y"] { store.create(title: title, date: tomorrow) }
        _ = store.moveTo(ids[1], tomorrow, today: today)
        XCTAssertEqual(titles(store, on: today), ["A", "C"])
        XCTAssertEqual(titles(store, on: tomorrow), ["X", "Y", "B"])
        store.undoLast()
        XCTAssertEqual(titles(store, on: today), ["A", "B", "C"])
        XCTAssertEqual(titles(store, on: tomorrow), ["X", "Y"])
        XCTAssertNil(store.moveTo(ids[1], today, today: today), "it is there already")
    }

    func testAMessageQuotesALongTitleShort() {
        XCTAssertEqual(TaskStore.quoted("Gym"), "Gym")
        let whole = String(repeating: "a", count: 60)
        XCTAssertEqual(TaskStore.quoted(whole), whole)
        // 58 of its characters, less the space it was cut at.
        XCTAssertEqual(TaskStore.quoted(String(repeating: "b", count: 57) + " and so on"), String(repeating: "b", count: 57) + "…")
        let store = makeStore()
        let t = store.create(title: whole + whole, date: today)
        XCTAssertEqual(store.delete(t.id)?.message, "Deleted “" + String(repeating: "a", count: 58) + "…”")
        XCTAssertEqual(store.undoLast(), "Restored “" + String(repeating: "a", count: 58) + "…”")
    }

    func testDeleteAndRestoreKeepTheTask() {
        let store = makeStore()
        let t = store.create(title: "Gym", notes: "Upper body", date: today)
        let notice = store.delete(t.id)
        XCTAssertEqual(notice?.message, "Deleted “Gym”")
        XCTAssertNil(store.task(t.id))
        XCTAssertTrue(store.undo(notice!.undo!))
        XCTAssertEqual(store.task(t.id)?.notes, "Upper body")
    }

    func testToggleUndoSkipsStepsThatNoLongerApply() {
        let store = makeStore()
        let a = store.create(title: "A", date: today)
        let b = store.create(title: "B", date: today)
        store.toggle(a.id)
        store.toggle(b.id)
        _ = store.delete(b.id)
        // The delete is taken back first, then B's tick.
        XCTAssertEqual(store.undoLast(), "Restored “B”")
        XCTAssertEqual(store.undoLast(), "“B” is open again")
        XCTAssertEqual(store.task(b.id)?.done, false)
        // Ticking A back by hand makes its step moot: undo skips it.
        store.setDone(a.id, false)
        XCTAssertNil(store.undoLast())
    }

    func testUndoKeepsTheLastTwentyActions() {
        let store = makeStore()
        let t = store.create(title: "T", date: today)
        for _ in 0..<25 { store.toggle(t.id) }
        XCTAssertEqual(store.undoCount, 20)
    }

    func testMoveAllToTodayIsOneStep() {
        let store = makeStore()
        let old = (1...3).map { store.create(title: "Old \($0)", date: today.adding(days: -$0)).id }
        let moved = store.moveAllToToday(old, today: today)
        XCTAssertEqual(moved?.message, "Moved 3 tasks to today")
        XCTAssertTrue(old.allSatisfy { store.task($0)?.date == today })

        XCTAssertEqual(store.undoLast(), "Moved 3 tasks back")
        XCTAssertEqual(old.compactMap { store.task($0)?.date }, [-1, -2, -3].map { today.adding(days: $0) })
    }

    /// They come after today's own, in the order they stood in; one ticked a moment ago is done where it was.
    func testWhatComesToTodayStandsAtItsEnd() {
        let store = makeStore()
        store.create(title: "Own", date: today)
        let old = (1...3).map { store.create(title: "Old \($0)", date: today.adding(days: -$0)).id }
        store.toggle(old[1])
        XCTAssertEqual(store.moveAllToToday(old, today: today)?.message, "Moved 2 tasks to today")
        XCTAssertEqual(titles(store, on: today), ["Own", "Old 1", "Old 3"])
        XCTAssertEqual(store.task(old[1])?.date, today.adding(days: -2))
        store.undoLast()
        XCTAssertEqual(titles(store, on: today), ["Own"])
        XCTAssertNil(store.moveAllToToday([old[1]], today: today), "nothing is left to bring")
    }

    func testEditUndoRestoresTheWords() {
        let store = makeStore()
        let t = store.create(title: "Draft", date: today)
        let before = store.task(t.id)!
        store.edit(t.id, TaskPatch(title: "Draft the newsletter"), debounce: true)
        store.finishedEditing(t.id, before: before)
        XCTAssertEqual(store.undoLast(), "Edit undone")
        XCTAssertEqual(store.task(t.id)?.title, "Draft")
    }

    func testEarlierOpenTasksCountEveryOldDay() async {
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let store = makeStore(backend)
        let long = store.create(title: "From last year", date: today.adding(days: -400))
        let recent = store.create(title: "Yesterday's", date: today.adding(days: -1))
        _ = store.create(title: "Done long ago", date: today.adding(days: -30), done: true)
        store.sync()
        try? await Task.sleep(for: .milliseconds(100))
        await store.loadEarlier(before: today)
        XCTAssertEqual(store.openBefore(today).map(\.id), [recent.id, long.id], "most recent first, done ones left out")
    }

    func testRestoringPatchKeepsThePlaceOfATaskNeverMoved() {
        let t = TaskItem(id: "x", date: today, title: "T", notes: "", done: false, createdAt: "2026-11-13T08:00:00.000Z", updatedAt: "2026-11-13T08:00:00.000Z")
        var moved = t
        moved.position = 5
        let back = TaskPatch.restoring(t, from: moved)
        XCTAssertEqual(back.position, TaskSorting.milliseconds("2026-11-13T08:00:00.000Z"))
        XCTAssertEqual(TaskSorting.place(of: back.applied(to: moved)), TaskSorting.place(of: t))
    }
}
