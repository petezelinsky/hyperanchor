import XCTest
@testable import Hyperanchor

/// A server that records what reaches it and can go offline or refuse.
actor RecordingBackend: Backend {
    enum Call: Equatable {
        case create(String, String), update(String, TaskPatch), delete(String), fetch
    }

    private(set) var calls: [Call] = []
    var serverTasks: [String: TaskItem] = [:]
    var offline = false
    var failNext: APIError?

    func setOffline(_ v: Bool) { offline = v }
    func setFailNext(_ e: APIError?) { failNext = e }
    func put(_ t: TaskItem) { serverTasks[t.id] = t }
    nonisolated func setToken(_ token: String?) {}

    private func check() throws {
        if offline { throw APIError.offline }
        if let e = failNext { failNext = nil; throw e }
    }

    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) {
        try check()
        calls.append(.fetch)
        return (serverTasks.values.filter { $0.date >= from && $0.date <= to }, serverTasks.values.map(\.date).min())
    }

    func createTask(_ task: TaskItem, stepId: String?) async throws {
        try check()
        calls.append(.create(task.id, task.title))
        serverTasks[task.id] = task
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        try check()
        calls.append(.update(id, patch))
        if let t = serverTasks[id] { serverTasks[id] = patch.applied(to: t) }
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        try check()
        calls.append(.delete(id))
        serverTasks[id] = nil
    }

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        ("t", AppUser(name: "", email: "", image: nil))
    }

    func deleteAccount(appleAuthorizationCode: String?) async throws {}
}

@MainActor
final class TaskStoreTests: XCTestCase {
    let day = DayKey("2026-10-22")!
    var backend: RecordingBackend!
    var cacheDir: URL!

    override func setUp() async throws {
        backend = RecordingBackend()
        cacheDir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: cacheDir)
    }

    private func makeStore() -> TaskStore {
        TaskStore(backend: backend, cache: TaskCache(directory: cacheDir, account: "google:1"))
    }

    /// Lets queued work run.
    private func settle(_ ms: Int = 150) async {
        try? await Task.sleep(for: .milliseconds(ms))
    }

    /// Waits until something has happened, five seconds at most: a busy machine takes its time.
    private func wait(until happened: () async -> Bool) async {
        for _ in 0..<100 {
            if await happened() { return }
            await settle(50)
        }
    }

    func testCreateShowsAtOnceAndReachesTheServer() async {
        let store = makeStore()
        let t = store.create(title: "Write", date: day)
        XCTAssertEqual(store.tasks(on: day).map(\.id), [t.id])
        await settle()
        let calls = await backend.calls
        XCTAssertEqual(calls, [.create(t.id, "Write")])
        XCTAssertEqual(store.pendingCount, 0)
    }

    func testTypingIsSavedOnceAfterAPause() async {
        let store = makeStore()
        let t = store.create(title: "W", date: day)
        await settle()
        store.edit(t.id, TaskPatch(title: "Wr"), debounce: true)
        store.edit(t.id, TaskPatch(title: "Wri"), debounce: true)
        store.edit(t.id, TaskPatch(notes: "n"), debounce: true)
        XCTAssertEqual(store.task(t.id)?.title, "Wri")
        await settle(300)
        var calls = await backend.calls
        XCTAssertEqual(calls.count, 1, "nothing is sent while typing")
        await settle(500)
        calls = await backend.calls
        XCTAssertEqual(calls.last, .update(t.id, TaskPatch(title: "Wri", notes: "n")))
        XCTAssertEqual(calls.count, 2)
    }

    func testOfflineChangesQueueFoldAndGoOutLater() async {
        await backend.setOffline(true)
        let store = makeStore()
        let t = store.create(title: "Draft", date: day)
        store.edit(t.id, TaskPatch(title: "Draft 2"))
        store.setDone(t.id, true)
        let gone = store.create(title: "Temp", date: day)
        store.remove(gone.id)
        XCTAssertEqual(store.pendingCount, 1, "edits fold into the unsent create; create + delete cancel out")
        await settle()
        XCTAssertFalse(store.isOnline)

        await backend.setOffline(false)
        store.networkChanged(available: true)
        await settle(300)
        let calls = await backend.calls
        XCTAssertEqual(calls.filter { if case .fetch = $0 { false } else { true } }, [.create(t.id, "Draft 2")])
        let server = await backend.serverTasks
        XCTAssertEqual(server[t.id]?.done, true)
        XCTAssertTrue(store.isOnline)
        XCTAssertEqual(store.pendingCount, 0)
    }

    func testQueueSurvivesARelaunch() async {
        await backend.setOffline(true)
        let cache = TaskCache(directory: cacheDir, account: "google:1")
        var store: TaskStore? = TaskStore(backend: backend, cache: cache)
        let t = store!.create(title: "Offline", date: day)
        await settle()
        store!.saveNow()
        store = nil
        cache.finish() // it writes in the background; the app waits for it before it is suspended

        let relaunched = makeStore()
        XCTAssertEqual(relaunched.task(t.id)?.title, "Offline", "shown from disk at launch")
        XCTAssertEqual(relaunched.pendingCount, 1)
        await backend.setOffline(false)
        relaunched.sync()
        await wait { await self.backend.serverTasks[t.id] != nil }
        let server = await backend.serverTasks
        XCTAssertNotNil(server[t.id])
    }

    func testServerDataDoesNotOverwriteUnsavedChanges() async {
        let now = TaskItem.timestamp()
        let serverCopy = TaskItem(id: TaskItem.newID(), date: day, title: "Server title", notes: "", done: false, createdAt: now, updatedAt: now)
        await backend.put(serverCopy)
        let store = makeStore()
        await store.load(day...day)
        XCTAssertEqual(store.task(serverCopy.id)?.title, "Server title")

        store.edit(serverCopy.id, TaskPatch(title: "Typing…"), debounce: true)
        await store.load(day...day)
        XCTAssertEqual(store.task(serverCopy.id)?.title, "Typing…")
    }

    func testLoadReplacesTheRangeButKeepsOtherDays() async {
        let store = makeStore()
        let other = store.create(title: "Next week", date: day.adding(days: 7))
        let local = store.create(title: "Deleted elsewhere", date: day)
        await settle()
        await backend.setFailNext(nil)
        // Someone deleted it on the web.
        _ = try? await backend.deleteTask(id: local.id)
        await store.load(day...day)
        XCTAssertNil(store.task(local.id))
        XCTAssertNotNil(store.task(other.id))
    }

    /// Analytics counts from the person's first day, which only the server knows for sure.
    func testTheFirstDayIsTheServersOrAnEarlierOneWrittenSince() async {
        let store = makeStore()
        XCTAssertNil(store.earliest(day), "not known yet: any day")
        await store.load(day...day)
        XCTAssertNil(store.firstDay)
        XCTAssertEqual(store.earliest(day), day, "no task at all: no further back than today")

        let (first, now) = (day.adding(days: -700), TaskItem.timestamp())
        await backend.put(TaskItem(id: TaskItem.newID(), date: first, title: "Long ago", notes: "", done: true, createdAt: now, updatedAt: now))
        await store.load(day...day)
        XCTAssertEqual(store.tasks(on: first), [], "not loaded, but known of")
        XCTAssertEqual(store.earliest(day), first)
        store.create(title: "Earlier still", date: first.adding(days: -1))
        XCTAssertEqual(store.earliest(day), first.adding(days: -1))
    }

    /// Days asked for twice at once come once, for both; a page that moved on meanwhile hears nothing of it.
    func testDaysOnTheirWayAreAskedForOnce() async {
        let store = makeStore()
        var errors: [String] = []
        store.onError = { message, _ in errors.append(message) }
        let page = Task { await store.load(day...day) }
        page.cancel()
        await store.load(day...day)
        await page.value
        let calls = await backend.calls
        XCTAssertEqual(calls, [.fetch])
        XCTAssertEqual(errors, [])
        XCTAssertTrue(store.knows(day...day))
    }

    /// What the server has told of stays known across launches, so a page of those days is there at once.
    func testTheDaysAlreadyKnownSurviveARelaunch() async {
        let store = makeStore()
        let week = day...day.adding(days: 6)
        XCTAssertFalse(store.knows(week))
        await store.load(day...day.adding(days: 3))
        XCTAssertFalse(store.knows(week), "a part of it only")
        await store.load(day.adding(days: 4)...day.adding(days: 9))
        XCTAssertTrue(store.knows(week), "two answers side by side are one stretch of days")
        await store.learn(week)
        let calls = await backend.calls
        XCTAssertEqual(calls.count, 2, "known already")
        store.saveNow()
        await settle(100) // the cache writes in the background

        let relaunched = makeStore()
        XCTAssertTrue(relaunched.knows(week))
        XCTAssertEqual(relaunched.earliest(day), day, "and so does the first day")
        relaunched.reset()
        XCTAssertFalse(relaunched.knows(week))
    }

    /// A task has its words: a title emptied while it is being written waits for them. Nothing goes out that the server would
    /// refuse, and what the server has doesn't come back under the cursor.
    func testAnEmptiedTitleWaitsUntilItHasWords() async {
        let store = makeStore()
        var errors: [String] = []
        store.onError = { message, _ in errors.append(message) }
        let t = store.create(title: "Call Mom", date: day)
        await settle()
        let before = store.task(t.id)!
        store.edit(t.id, TaskPatch(title: " "), debounce: true)
        await settle(800)
        await store.load(day...day)
        XCTAssertEqual(store.task(t.id)?.title, " ")
        var calls = await backend.calls
        XCTAssertEqual(calls, [.create(t.id, "Call Mom"), .fetch])

        // Anything else about the task doesn't wait with it.
        store.edit(t.id, TaskPatch(done: true))
        await settle()
        calls = await backend.calls
        XCTAssertEqual(calls.last, .update(t.id, TaskPatch(done: true)))

        // The edit over, it has its words again.
        store.edit(t.id, TaskPatch(title: before.title))
        store.finishedEditing(t.id, before: before)
        await settle()
        calls = await backend.calls
        XCTAssertEqual(calls.last, .update(t.id, TaskPatch(title: "Call Mom")))
        XCTAssertNil(store.undoLast(), "nothing was changed")
        await store.load(day...day)
        XCTAssertEqual(store.task(t.id)?.title, "Call Mom")
        XCTAssertEqual(errors, [])
    }

    func testARefusedChangeIsDroppedReportedAndReloaded() async {
        let store = makeStore()
        var errors: [String] = []
        store.onError = { message, _ in errors.append(message) }
        let t = store.create(title: "Keep", date: day)
        await settle()
        await store.load(day...day)
        await backend.setFailNext(.server(status: 400, message: "Invalid title"))
        store.edit(t.id, TaskPatch(title: "Bad"))
        await settle(300)
        XCTAssertEqual(errors, ["Couldn’t save “Bad”."])
        XCTAssertEqual(store.task(t.id)?.title, "Keep", "the screen matches the server again")
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertNil(store.trouble)
    }

    /// The web's rule: a server that can't take a change just now (5xx, 408, 429) doesn't lose it. It waits, the status
    /// says "1 change waiting", the message comes once with Try again, and it goes out when tried again.
    func testAServerHiccupKeepsTheChangeUntilItGoesThrough() async {
        let store = makeStore()
        var errors: [String] = []
        var retry: (@MainActor () -> Void)?
        store.onError = { message, action in
            errors.append(message)
            retry = action
        }
        let t = store.create(title: "Gym", date: day)
        await settle()
        await backend.setFailNext(.server(status: 503, message: "Unavailable"))
        store.edit(t.id, TaskPatch(notes: "Legs"))
        await settle(300)
        XCTAssertEqual(errors, ["Couldn’t save “Gym”."])
        XCTAssertEqual(store.trouble, .error)
        XCTAssertEqual(store.pendingCount, 1, "the change waits")
        XCTAssertEqual(store.task(t.id)?.notes, "Legs", "and stays on screen")
        // More changes meanwhile wait with it, without another message.
        store.setDone(t.id, true)
        await settle(100)
        XCTAssertEqual(errors.count, 1)

        XCTAssertNotNil(retry)
        retry?()
        await settle(300)
        let server = await backend.serverTasks
        XCTAssertEqual(server[t.id]?.notes, "Legs")
        XCTAssertEqual(server[t.id]?.done, true)
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertNil(store.trouble, "everything went out: the trouble is over")
    }

    /// Going offline is said once ("You’re offline. Your changes will save when you’re back."), however many changes wait.
    func testOfflineIsSaidOnce() async {
        let store = makeStore()
        var errors: [String] = []
        store.onError = { message, _ in errors.append(message) }
        await backend.setOffline(true)
        let t = store.create(title: "Plan", date: day)
        await settle()
        store.edit(t.id, TaskPatch(notes: "Three things"))
        store.create(title: "Call", date: day)
        await settle(200)
        XCTAssertEqual(errors, ["You’re offline. Your changes will save when you’re back."])
        XCTAssertEqual(store.trouble, .offline)
        await backend.setOffline(false)
        store.networkChanged(available: true)
        await settle(300)
        XCTAssertNil(store.trouble)
        XCTAssertEqual(store.pendingCount, 0)
    }

    /// A change to a task deleted elsewhere (404) or a create that already got through (409) is done: it leaves the queue
    /// quietly.
    func testAlreadyDoneChangesLeaveQuietly() async {
        let store = makeStore()
        var errors: [String] = []
        store.onError = { message, _ in errors.append(message) }
        let t = store.create(title: "Gone", date: day)
        await settle()
        await backend.setFailNext(.server(status: 404, message: "Not found"))
        store.edit(t.id, TaskPatch(title: "Gone 2"))
        await settle(300)
        XCTAssertEqual(errors, [])
        XCTAssertNil(store.task(t.id), "deleted elsewhere: it goes here too")
        XCTAssertEqual(store.pendingCount, 0)
    }

    func testDeleteAndUndo() async {
        let store = makeStore()
        let t = store.create(title: "Oops", date: day)
        await settle()
        let removed = store.remove(t.id)
        XCTAssertNil(store.task(t.id))
        store.restore(removed!)
        await settle(300)
        let server = await backend.serverTasks
        XCTAssertEqual(server[t.id]?.title, "Oops")
        XCTAssertEqual(store.tasks(on: day).map(\.id), [t.id])
    }

    func testUnauthorizedSignsOut() async {
        let store = makeStore()
        var expired = false
        store.onUnauthorized = { expired = true }
        await backend.setFailNext(.unauthorized)
        await store.load(day...day)
        XCTAssertTrue(expired)
    }

    func testDayOrderIsCreationOrder() {
        let store = makeStore()
        let a = store.create(title: "a", date: day)
        let b = store.create(title: "b", date: day)
        let c = store.create(title: "c", date: day)
        store.move(a.id, to: day.adding(days: 1))
        store.move(a.id, to: day)
        XCTAssertEqual(store.tasks(on: day).map(\.id), [a.id, b.id, c.id])
        XCTAssertEqual(store.openTasks(in: day...day).count, 3)
    }
}
