import XCTest
@testable import Hyperanchor

/// A server that keeps tasks as the real one does (parts merged with their base, done worked out from them) and records
/// what reaches it.
actor PartsServer: Backend {
    enum Call: Equatable {
        case create(String, stepID: String?)
        case patch(String, TaskPatch)
        case delete(String, stepBack: Bool)
    }

    private(set) var calls: [Call] = []
    private(set) var tasks: [String: TaskItem] = [:]
    private var offline = false

    func setOffline(_ value: Bool) { offline = value }
    func put(_ task: TaskItem) { tasks[task.id] = task }
    func drop(_ id: String) { tasks[id] = nil }
    nonisolated func setToken(_ token: String?) {}

    private func check() throws {
        if offline { throw APIError.offline }
    }

    func fetchTasks(from: DayKey, to: DayKey) async throws -> [TaskItem] {
        try check()
        return tasks.values.filter { $0.date >= from && $0.date <= to }
    }

    func createTask(_ task: TaskItem) async throws {
        try await createTask(task, stepID: nil)
    }

    func createTask(_ task: TaskItem, stepID: String?) async throws {
        try check()
        calls.append(.create(task.id, stepID: stepID))
        tasks[task.id] = task
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        _ = try await patchTask(id: id, patch: patch)
    }

    func patchTask(id: String, patch: TaskPatch) async throws -> TaskItem? {
        try check()
        calls.append(.patch(id, patch))
        guard let task = tasks[id] else { throw APIError.server(status: 404, message: "Not found") }
        let changed = patch.applied(to: task)
        tasks[id] = changed
        return changed
    }

    func deleteTask(id: String) async throws {
        try await deleteTask(id: id, stepBack: false)
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        try check()
        calls.append(.delete(id, stepBack: stepBack))
        tasks[id] = nil
    }

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        ("t", AppUser(name: "", email: "", image: nil))
    }

    func deleteAccount(appleAuthorizationCode: String?) async throws {}
}

/// Waits until `done` says so (five seconds at most), looking every 50 ms; whether it did.
@MainActor
func waitUntil(seconds: Double = 5, _ done: () -> Bool) async -> Bool {
    let end = Date.now.addingTimeInterval(seconds)
    while Date.now < end {
        if done() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return done()
}

/// The task store's goals, sizes and parts: steps taken up and taken back, parts edited from a copy that is behind,
/// Claude's offer, and what the goals' read brings.
@MainActor
final class TaskStoreGoalsTests: XCTestCase {
    let day = DayKey("2026-10-22")!
    private let parts = [TaskPart(id: "p1", title: "One"), TaskPart(id: "p2", title: "Two"), TaskPart(id: "p3", title: "Three")]
    private let offer = [SplitPart(title: "List it", size: 1), SplitPart(title: "Do it", size: 3), SplitPart(title: "Check it", size: 1)]

    private func settle(_ ms: Int = 250) async {
        try? await Task.sleep(for: .milliseconds(ms))
    }

    private func demoStore() -> TaskStore {
        TaskStore(backend: DemoBackend(today: day, seed: false, latency: .zero), cache: nil)
    }

    // MARK: Steps the AI suggested

    func testAStepTakenUpGoesWithItsTask() async {
        let server = PartsServer()
        await server.setOffline(true)
        let store = TaskStore(backend: server, cache: nil)
        let t = store.create(title: "Run 5 km", date: day, goalID: "g1", size: TaskSize(2, by: .ai), stepID: "s1")
        XCTAssertEqual(t.goalID, "g1")
        XCTAssertEqual(t.sized, TaskSize(2, by: .ai))
        XCTAssertEqual(store.stepsTaken(), ["s1"], "until the server hears of the task, the step isn't offered beside it")
        XCTAssertEqual(store.waitingIDs(), [t.id])
        await settle(100)
        await server.setOffline(false)
        store.sync()
        let sent = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(sent)
        let calls = await server.calls
        XCTAssertEqual(calls, [.create(t.id, stepID: "s1")])
        XCTAssertEqual(store.stepsTaken(), [])
        let kept = await server.tasks[t.id]
        XCTAssertEqual(kept?.sized, TaskSize(2, by: .ai))
    }

    func testTakingBackAStepNotYetSentSendsNothing() async {
        let server = PartsServer()
        await server.setOffline(true)
        let store = TaskStore(backend: server, cache: nil)
        let t = store.create(title: "Run", date: day, goalID: "g1", stepID: "s1")
        await settle(100)
        XCTAssertNotNil(store.takeBack(t.id))
        XCTAssertNil(store.task(t.id))
        XCTAssertEqual(store.stepsTaken(), [])
        XCTAssertEqual(store.pendingCount, 0)
        await server.setOffline(false)
        store.sync()
        await settle()
        let calls = await server.calls
        XCTAssertEqual(calls, [])
    }

    func testTakingBackASavedStepPutsItBackOnOffer() async {
        let server = PartsServer()
        let store = TaskStore(backend: server, cache: nil)
        let t = store.create(title: "Run", date: day, goalID: "g1", stepID: "s1")
        let first = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(first)
        store.takeBack(t.id)
        let mine = store.create(title: "Mine", date: day)
        let second = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(second)
        store.remove(mine.id)
        let third = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(third)
        let calls = await server.calls
        XCTAssertEqual(calls, [.create(t.id, stepID: "s1"), .delete(t.id, stepBack: true), .create(mine.id, stepID: nil),
                               .delete(mine.id, stepBack: false)])
    }

    func testAnEditThenTakingBackGoAsOneDelete() async {
        let server = PartsServer()
        let store = TaskStore(backend: server, cache: nil)
        let t = store.create(title: "Run", date: day, goalID: "g1", stepID: "s1")
        let saved = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(saved)
        await server.setOffline(true)
        store.edit(t.id, TaskPatch(title: "Run far"))
        await settle(100)
        store.takeBack(t.id)
        XCTAssertEqual(store.pendingCount, 1)
        // (The attempt the delete starts fails offline and is over before the connection is back.)
        await settle(100)
        await server.setOffline(false)
        store.sync()
        let sent = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(sent)
        let calls = await server.calls
        XCTAssertEqual(calls, [.create(t.id, stepID: "s1"), .delete(t.id, stepBack: true)])
    }

    /// Undo of a delete brings the task back whole: its goal, its size, its parts and Claude's offer.
    func testAnUndoneDeleteBringsTheTaskBackWhole() async {
        let server = PartsServer()
        let store = TaskStore(backend: server, cache: nil)
        let t = store.create(title: "Plan", date: day, goalID: "g1", size: TaskSize(4, by: .ai), parts: parts, split: offer)
        let saved = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(saved)
        let notice = store.delete(t.id)
        XCTAssertTrue(store.undo(notice!.undo!))
        let back = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(back)
        let kept = await server.tasks[t.id]
        XCTAssertEqual(kept?.goalID, "g1")
        XCTAssertEqual(kept?.sized, TaskSize(4, by: .ai))
        XCTAssertEqual(kept?.parts, parts)
        XCTAssertEqual(kept?.split, offer)
    }

    // MARK: Parts

    func testPartsGoWithTheirBaseAndMeetChangesMadeElsewhere() async {
        let server = PartsServer()
        let store = TaskStore(backend: server, cache: nil)
        let t = store.create(title: "Review", date: day, parts: parts)
        let saved = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(saved)
        // Another device adds a part meanwhile…
        var elsewhere = t
        elsewhere.parts = parts + [TaskPart(id: "p4", title: "Four")]
        await server.put(elsewhere)
        // …while here the first part is ticked, from the parts as they were shown.
        var next = parts
        next[0].done = true
        store.setParts(t.id, next, undone: "Part unticked")
        let sent = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(sent)
        let calls = await server.calls
        XCTAssertEqual(calls, [PartsServer.Call.create(t.id, stepID: nil), PartsServer.Call.patch(t.id, TaskPatch(parts: next, from: parts))])
        let shown = await waitUntil { store.task(t.id)?.parts?.count == 4 }
        XCTAssertTrue(shown, "the part added elsewhere shows here too")
        XCTAssertEqual(store.task(t.id)?.parts?.map(\.id), ["p1", "p2", "p3", "p4"])
        XCTAssertEqual(store.task(t.id)?.parts?.first?.done, true)
        XCTAssertEqual(store.task(t.id)?.done, false)
    }

    func testTickingEveryPartFinishesTheTaskAndUndoOpensItAgain() {
        let store = demoStore()
        let t = store.create(title: "Review", date: day, parts: parts)
        XCTAssertEqual(t.done, false)
        let all = parts.map { (p: TaskPart) -> TaskPart in
            var q = p
            q.done = true
            return q
        }
        store.setParts(t.id, all, undone: "Parts unticked")
        XCTAssertEqual(store.task(t.id)?.done, true, "done once every part is")
        XCTAssertEqual(store.task(t.id)?.progress, 1)
        XCTAssertEqual(store.undoLast(), "Parts unticked")
        XCTAssertEqual(store.task(t.id)?.parts, parts)
        XCTAssertEqual(store.task(t.id)?.done, false)
        // A task in parts made already done is done only when its parts are.
        XCTAssertEqual(store.create(title: "Done?", date: day, done: true, parts: parts).done, false)
    }

    func testTickingTheWholeTaskTicksItsPartsAndOpeningItOpensThemAgain() {
        let store = demoStore()
        var some = parts
        some[0].done = true
        let t = store.create(title: "Review", date: day, parts: some)
        store.setDone(t.id, true)
        XCTAssertEqual(store.task(t.id)?.parts?.map(\.done), [true, true, true])
        XCTAssertEqual(store.task(t.id)?.parts?.map(\.withTask), [false, true, true])
        store.setDone(t.id, false)
        XCTAssertEqual(store.task(t.id)?.parts?.map(\.done), [true, false, false], "the parts are as they were")
    }

    func testPartsWrittenByHandAnswerClaudesOffer() {
        let store = demoStore()
        let t = store.create(title: "Plan the quarter", date: day, size: TaskSize(4, by: .ai), split: offer)
        XCTAssertEqual(store.task(t.id)?.offer, offer)
        store.setParts(t.id, [TaskPart(id: "m1", title: "Mine")], undone: "Parts taken back")
        XCTAssertNil(store.task(t.id)?.split, "the offer goes for good")
        XCTAssertEqual(store.undoLast(), "Parts taken back")
        XCTAssertNil(store.task(t.id)?.parts)
        XCTAssertEqual(store.task(t.id)?.split, offer, "and comes back with Undo")
    }

    func testTakingAndWavingAwayClaudesOffer() {
        let store = demoStore()
        let t = store.create(title: "Plan the quarter", date: day, size: TaskSize(4, by: .ai), split: offer)
        store.takeSplit(t.id)
        XCTAssertEqual(store.task(t.id)?.parts?.map(\.title), ["List it", "Do it", "Check it"])
        XCTAssertEqual(store.task(t.id)?.parts?.map(\.size), [1, 3, 1])
        XCTAssertNil(store.task(t.id)?.split)
        XCTAssertNil(store.task(t.id)?.offer)
        XCTAssertEqual(store.undoLast(), "Split undone")
        XCTAssertNil(store.task(t.id)?.parts)
        XCTAssertEqual(store.task(t.id)?.offer, offer)

        let notice = store.keepWhole(t.id)
        XCTAssertEqual(notice?.message, "Kept as one task")
        XCTAssertNil(store.task(t.id)?.split)
        XCTAssertTrue(store.undo(notice!.undo!))
        XCTAssertEqual(store.task(t.id)?.offer, offer)
        XCTAssertNil(store.keepWhole(store.create(title: "Small", date: day).id), "nothing offered, nothing to keep whole")
    }

    // MARK: Sizes and goals

    func testSizeAndGoalChangesCanBeTakenBack() {
        let store = demoStore()
        let t = store.create(title: "Write", date: day, size: TaskSize(2, by: .ai))
        store.setSize(t.id, 3)
        XCTAssertEqual(store.task(t.id)?.sized, TaskSize(3))
        XCTAssertEqual(store.undoLast(), "Size change undone")
        XCTAssertEqual(store.task(t.id)?.sized, TaskSize(2, by: .ai), "Claude's guess comes back as a guess")
        store.setSize(t.id, 2)
        XCTAssertEqual(store.task(t.id)?.sized, TaskSize(2), "picking the size Claude guessed makes it the person's")
        store.setSize(t.id, nil)
        XCTAssertNil(store.task(t.id)?.size)
        XCTAssertNil(store.task(t.id)?.sizeBy)

        store.setGoal(t.id, "g1")
        XCTAssertEqual(store.task(t.id)?.goalID, "g1")
        XCTAssertEqual(store.undoLast(), "Goal change undone")
        XCTAssertNil(store.task(t.id)?.goalID)
    }

    func testAChangeToATaskGoneElsewhereIsDroppedQuietly() async {
        let server = PartsServer()
        let store = TaskStore(backend: server, cache: nil)
        var errors: [String] = []
        store.onError = { errors.append($0) }
        let t = store.create(title: "Gone", date: day)
        let saved = await waitUntil { store.pendingCount == 0 }
        XCTAssertTrue(saved)
        await server.drop(t.id)
        store.setDone(t.id, true)
        let gone = await waitUntil { store.task(t.id) == nil }
        XCTAssertTrue(gone)
        XCTAssertEqual(errors, [])
        XCTAssertEqual(store.pendingCount, 0)
    }

    func testWhatTheGoalsReadBrings() {
        let store = demoStore()
        let from = day.adding(days: -7)
        let now = TaskItem.timestamp()
        let mine = store.create(title: "Mine", date: day, goalID: "g1")
        let tied = TaskItem(id: "t-tied", date: day, title: "Tied", notes: "", done: false, createdAt: now, updatedAt: now, goalID: "g2")
        XCTAssertTrue(store.linked(from: from, list: [tied], mark: store.mark))
        XCTAssertEqual(store.task("t-tied")?.goalID, "g2")
        // Read again without it: it was untied elsewhere. A task still being saved keeps its own goal.
        XCTAssertTrue(store.linked(from: from, list: [], mark: store.mark))
        XCTAssertNotNil(store.task("t-tied"))
        XCTAssertNil(store.task("t-tied")?.goalID)
        XCTAssertEqual(store.task(mine.id)?.goalID, "g1")
        XCTAssertFalse(store.linked(from: from, list: [tied], mark: store.mark - 1), "a save confirmed meanwhile: read again")
        XCTAssertNil(store.task("t-tied")?.goalID)
    }

    func testADeletedGoalLetsGoOfItsTasks() {
        let store = demoStore()
        let a = store.create(title: "A", date: day, goalID: "g9")
        let b = store.create(title: "B", date: day, goalID: "g8")
        let now = TaskItem.timestamp()
        let saved = TaskItem(id: "t-saved", date: day, title: "Saved", notes: "", done: false, createdAt: now, updatedAt: now, goalID: "g9")
        XCTAssertTrue(store.linked(from: day, list: [saved], mark: store.mark))
        store.untie(goalID: "g9")
        XCTAssertNil(store.task(a.id)?.goalID, "a task still being saved lets go in what it sends")
        XCTAssertNil(store.task("t-saved")?.goalID)
        XCTAssertEqual(store.task(b.id)?.goalID, "g8")
        XCTAssertEqual(store.waitingIDs(), [a.id, b.id], "nothing new to send for a task the server unties itself")
    }

    func testClaudesSizesShowForTasksWithoutOne() {
        let store = demoStore()
        let none = store.create(title: "Move flats", date: day)
        let picked = store.create(title: "Picked", date: day, size: TaskSize(1))
        let finished = store.create(title: "Finished", date: day, done: true)
        store.sized(sizes: [none.id: 4, picked.id: 5, finished.id: 4, "unknown": 2], splits: [none.id: offer, finished.id: offer])
        XCTAssertEqual(store.task(none.id)?.sized, TaskSize(4, by: .ai))
        XCTAssertEqual(store.task(none.id)?.offer, offer)
        XCTAssertEqual(store.task(picked.id)?.sized, TaskSize(1), "a size the person picked stays")
        XCTAssertEqual(store.task(finished.id)?.sized, TaskSize(4, by: .ai))
        XCTAssertNil(store.task(finished.id)?.split, "a done task isn't offered parts")
    }
}
