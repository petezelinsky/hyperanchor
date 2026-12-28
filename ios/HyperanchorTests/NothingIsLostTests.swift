import XCTest
@testable import Hyperanchor

/// A server that behaves as the real one on a bad day: it can fail in any way, take a change and lose the answer, answer
/// a read with what it had when it was asked, and it stamps the creation time itself.
private actor RealisticBackend: Backend {
    private(set) var tasks: [String: TaskItem] = [:]
    private(set) var goals: [String: Goal] = [:]
    private(set) var reads: [ClosedRange<DayKey>] = []
    private(set) var earlierReads = 0
    /// The most changes on their way at once, in all and of one task.
    private(set) var together = 0
    private(set) var togetherOfOneTask = 0
    private var going: [String] = []

    private var failure: Error?
    private var losesAnswers = false
    private var latency: Duration = .zero
    /// Reads answer only once they are let go.
    private var readsWait = false
    private var held: [CheckedContinuation<Void, Never>] = []

    func fail(with error: Error?) { failure = error }
    func loseAnswers(_ on: Bool) { losesAnswers = on }
    func takeTime(_ time: Duration) { latency = time }
    func holdReads() { readsWait = true }
    func letReadsGo() {
        readsWait = false
        held.forEach { $0.resume() }
        held = []
    }
    func has(_ t: TaskItem) { tasks[t.id] = t }
    func has(_ g: Goal) { goals[g.id] = g }
    func forget(_ id: String) {
        tasks[id] = nil
        goals[id] = nil
    }

    private func change(_ id: String, _ make: () throws -> Void) async throws {
        going.append(id)
        together = max(together, going.count)
        togetherOfOneTask = max(togetherOfOneTask, going.count { $0 == id })
        defer { going.remove(at: going.firstIndex(of: id)!) }
        if latency > .zero { try await Task.sleep(for: latency) }
        if let failure { throw failure }
        try make()
        if losesAnswers { throw APIError.offline }
    }

    private func answer<T>(_ now: () -> T) async throws -> T {
        if let failure { throw failure }
        let was = now()
        if readsWait { await withCheckedContinuation { held.append($0) } }
        try Task.checkCancellation()
        return was
    }

    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) {
        reads.append(from...to)
        return try await answer { (tasks.values.filter { $0.date >= from && $0.date <= to }, tasks.values.map(\.date).min()) }
    }

    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem] {
        earlierReads += 1
        return try await answer { tasks.values.filter { !$0.done && $0.date < before } }
    }

    func createTask(_ task: TaskItem, stepId: String?) async throws {
        try await change(task.id) {
            guard tasks[task.id] == nil else { throw APIError.server(status: 409, message: "Exists") }
            var t = task
            t.createdAt = TaskItem.timestamp()
            tasks[task.id] = t
        }
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        try await change(id) {
            guard let t = tasks[id] else { throw APIError.server(status: 404, message: "Not found") }
            tasks[id] = patch.applied(to: t)
        }
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        try await change(id) { tasks[id] = nil }
    }

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        try await answer {
            GoalsSnapshot(goals: goals.values.sorted { $0.createdAt < $1.createdAt }, tasks: tasks.values.filter { $0.goalId != nil && $0.date >= from }, steps: [])
        }
    }

    func createGoal(_ goal: Goal) async throws -> Goal {
        try await change(goal.id) { goals[goal.id] = goal }
        return goal
    }

    func updateGoal(id: String, patch: GoalPatch) async throws -> Goal {
        try await change(id) { goals[id] = goals[id].map { patch.applied(to: $0) } }
        return goals[id]!
    }

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        throw APIError.unauthorized
    }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}
    nonisolated func setToken(_ token: String?) {}
}

/// Answers `HTTPBackend`'s requests in the network's place.
final class StubbedNetwork: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answer: (URLRequest) -> Result<(Int, String, String), URLError> = { _ in .success((200, "application/json", "{}")) }

    static func backend() -> HTTPBackend {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StubbedNetwork.self]
        return HTTPBackend(baseURL: URL(string: "https://example.test")!, configuration: c)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        switch Self.answer(request) {
        case .success(let (status, type, body)):
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}

/// Nothing a person writes is lost, and no page goes back to an older state.
@MainActor
final class NothingIsLostTests: XCTestCase {
    private let day = DayKey("2026-12-21")!
    private var backend: RealisticBackend!
    private var dir: URL!

    override func setUp() async throws {
        backend = RealisticBackend()
        dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeStore() -> TaskStore { TaskStore(backend: backend, cache: TaskCache(directory: dir, account: "google:1")) }
    private func makeGoals() -> GoalStore {
        let goals = GoalStore(backend: backend, cache: GoalCache(directory: dir, account: "google:1"))
        goals.mayPlan = { false }
        return goals
    }

    private func wait(_ what: String = "", until condition: () async -> Bool) async {
        for _ in 0..<400 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("waited too long \(what)")
    }

    private func item(_ title: String, on date: DayKey? = nil, goalId: String? = nil) -> TaskItem {
        let now = TaskItem.timestamp()
        return TaskItem(id: TaskItem.newID(), date: date ?? day, title: title, notes: "", done: false, goalId: goalId, createdAt: now, updatedAt: now)
    }

    // MARK: Failures

    func testOnlyTheServersAnswerEndsAChange() async {
        let failures: [Error] = [URLError(.serverCertificateUntrusted), URLError(.cancelled), URLError(.cannotParseResponse),
                                 DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: ""))]
        for failure in failures {
            await backend.fail(with: failure)
            let store = TaskStore(backend: backend, cache: nil)
            let t = store.create(title: "On the train", date: day)
            await wait("for the try") { !store.isSending }
            XCTAssertEqual(store.pendingCount, 1, "\(failure)")
            XCTAssertNotNil(store.task(t.id))
            await backend.fail(with: nil)
            store.resume()
            await wait("to be sent") { store.pendingCount == 0 }
            let there = await backend.tasks[t.id]
            XCTAssertNotNil(there)
        }
    }

    func testGoalChangesWaitTheSameWay() async {
        await backend.fail(with: URLError(.cannotParseResponse))
        let goals = makeGoals()
        let g = goals.create(title: "Run a half marathon")
        await wait("for the try") { !goals.isSending }
        XCTAssertEqual(goals.pendingCount, 1)
        XCTAssertEqual(goals.trouble, .offline)
        await backend.fail(with: nil)
        goals.networkChanged(available: true)
        await wait("to be sent") { goals.pendingCount == 0 }
        let there = await backend.goals[g.id]
        XCTAssertNotNil(there)
    }

    func testTheNetworksOwnFailuresAndSignInPagesAreOffline() async {
        let http = StubbedNetwork.backend()
        let answers: [Result<(Int, String, String), URLError>] = [
            .failure(URLError(.serverCertificateHasUnknownRoot)), .failure(URLError(.badServerResponse)),
            .success((200, "text/html", "<html>Welcome to our Wi-Fi</html>")), .success((401, "text/html", "<html>Sign in</html>")),
        ]
        for answer in answers {
            StubbedNetwork.answer = { _ in answer }
            do {
                try await http.updateTask(id: "a", patch: TaskPatch(done: true))
                XCTFail("\(answer) passed for saved")
            } catch {
                XCTAssertEqual(error as? APIError, .offline)
            }
        }
        StubbedNetwork.answer = { _ in .success((401, "application/json", "{}")) }
        do { try await http.eraseData(); XCTFail("signed out") } catch { XCTAssertEqual(error as? APIError, .unauthorized) }
        nonisolated(unsafe) var asked: URLRequest?
        StubbedNetwork.answer = { asked = $0; return .success((200, "application/json", #"{"tasks":3,"goals":1}"#)) }
        do { try await http.eraseData() } catch { XCTFail("\(error)") }
        XCTAssertEqual(asked?.httpMethod, "DELETE")
        XCTAssertEqual(asked?.url?.path, "/api/account/data")
    }

    // MARK: Answers that got lost

    func testAnEditAfterALostAnswerGetsThrough() async {
        await backend.loseAnswers(true)
        let store = makeStore()
        let t = store.create(title: "Call mom", date: day)
        await wait("for the try") { !store.isSending }
        store.edit(t.id, TaskPatch(title: "Call Mom at six"))
        await backend.loseAnswers(false)
        store.networkChanged(available: true)
        await wait("to be sent") { store.pendingCount == 0 }
        let there = await backend.tasks[t.id]
        XCTAssertEqual(there?.title, "Call Mom at six")
    }

    func testADeleteAfterALostAnswerGetsThrough() async {
        await backend.loseAnswers(true)
        let store = makeStore()
        let t = store.create(title: "Oops", date: day)
        await wait("for the try") { !store.isSending }
        store.remove(t.id)
        await backend.loseAnswers(false)
        store.networkChanged(available: true)
        await wait("to be sent") { store.pendingCount == 0 }
        await store.load(day...day)
        XCTAssertNil(store.task(t.id), "the server doesn't bring it back")
    }

    func testAnEditAfterARelaunchIsNotFoldedIntoACreateThatMayHaveArrived() async {
        await backend.loseAnswers(true)
        var store: TaskStore? = makeStore()
        let t = store!.create(title: "Before", date: day)
        await wait("for the try") { !store!.isSending }
        store!.close()
        store = nil
        await backend.loseAnswers(false)
        let relaunched = makeStore()
        relaunched.edit(t.id, TaskPatch(title: "After"))
        await wait("to be sent") { relaunched.pendingCount == 0 }
        let there = await backend.tasks[t.id]
        XCTAssertEqual(there?.title, "After")
    }

    // MARK: Reads and changes that cross

    func testAReadThatWasOnItsWayDoesNotUndoWhatWasSavedMeanwhile() async {
        let ticked = item("Tick"), deleted = item("Delete")
        await backend.has(ticked)
        await backend.has(deleted)
        let store = makeStore()
        await store.load(day...day)
        await backend.holdReads()
        let read = Task { await store.load(day...day) }
        await wait("for the read") { await self.backend.reads.count == 2 }
        store.setDone(ticked.id, true)
        store.remove(deleted.id)
        let added = store.create(title: "Add", date: day)
        await wait("to be saved") { store.pendingCount == 0 }
        await backend.letReadsGo()
        await read.value
        XCTAssertEqual(store.task(ticked.id)?.done, true)
        XCTAssertNil(store.task(deleted.id))
        XCTAssertNotNil(store.task(added.id))
    }

    func testLeavingAPageWhileItLoadsSaysNothingAndStillLoads() async {
        let t = item("There")
        await backend.has(t)
        let store = makeStore()
        var said: [String] = []
        store.onError = { message, _ in said.append(message) }
        await backend.holdReads()
        let page = Task { await store.load(day...day) }
        await wait("for the read") { await self.backend.reads.count == 1 }
        page.cancel()
        let second = Task { await store.load(day...day) }
        try? await Task.sleep(for: .milliseconds(50))
        await backend.letReadsGo()
        await second.value
        XCTAssertEqual(said, [])
        XCTAssertNotNil(store.task(t.id), "the answer is kept")
        let reads = await backend.reads.count
        XCTAssertEqual(reads, 1, "whoever asks for the same waits for the read that runs")
    }

    func testAGoalsReadThatWasOnItsWayDoesNotUndoWhatWasSavedMeanwhile() async {
        let goal = Goal(title: "Learn Polish")
        await backend.has(goal)
        let goals = makeGoals()
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        await backend.holdReads()
        let read = Task { await goals.load(today: self.day, weekStart: 1, aiOffered: false) }
        try? await Task.sleep(for: .milliseconds(50))
        goals.update(goal.id, GoalPatch(reached: true))
        let added = goals.create(title: "Read more")
        await wait("to be saved") { goals.pendingCount == 0 }
        await backend.letReadsGo()
        await read.value
        XCTAssertEqual(goals.goal(goal.id)?.reached, true)
        XCTAssertNotNil(goals.goal(added.id))
    }

    func testAGoalLinkUndoneElsewhereIsUndoneHere() async {
        let tied = item("Run", goalId: "g"), old = item("Long ago", on: day.adding(days: -200), goalId: "g")
        await backend.has(tied)
        await backend.has(old)
        let store = makeStore()
        await store.load(day.adding(days: -300)...day)
        let mine = store.create(title: "Mine", date: day, goalId: "g")
        store.absorb([], from: day.adding(days: -84), mark: store.mark)
        XCTAssertNil(store.task(tied.id)?.goalId)
        XCTAssertEqual(store.task(old.id)?.goalId, "g", "from before the list begins: nothing is known")
        XCTAssertEqual(store.task(mine.id)?.goalId, "g", "not saved yet")
    }

    // MARK: Leaving

    func testTheLastChangesSurviveTheEndOfTheSession() async {
        var store: TaskStore? = makeStore()
        let t = store!.create(title: "Typed", date: day)
        await wait("to be sent") { store!.pendingCount == 0 }
        await backend.fail(with: APIError.unauthorized)
        store!.edit(t.id, TaskPatch(title: "Typed to the end"), debounce: true)
        var ended = false
        store!.onUnauthorized = { [unowned s = store!] in s.close(); ended = true }
        let last = store!.create(title: "The last thing", date: day)
        await wait("for the 401") { ended }
        store = nil
        await backend.fail(with: nil)
        let back = makeStore()
        XCTAssertEqual(back.task(last.id)?.title, "The last thing")
        XCTAssertEqual(back.task(t.id)?.title, "Typed to the end")
        await back.load(day...day)
        await wait("to be sent") { back.pendingCount == 0 }
        let there = await backend.tasks
        XCTAssertEqual(there[last.id]?.title, "The last thing")
        XCTAssertEqual(there[t.id]?.title, "Typed to the end")
    }

    func testGoalsAreOnDiskWhenTheAppIsLeft() {
        let goals = makeGoals()
        let g = goals.create(title: "Written on the way out")
        goals.saveAll()
        XCTAssertNotNil(makeGoals().goal(g.id))
    }

    func testNoGoalsAreRememberedToo() async {
        let goals = makeGoals()
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        goals.saveAll()
        XCTAssertTrue(makeGoals().ready, "the empty page shows at once at the next launch")
    }

    func testWhatCouldNotBeSentWaitsForTheAccountsNextVisit() async {
        let store = makeStore(), goals = makeGoals()
        let sent = store.create(title: "Sent", date: day)
        await wait("to be sent") { store.pendingCount == 0 }
        await backend.fail(with: APIError.offline)
        let unsent = store.create(title: "Unsent", date: day)
        let goal = goals.create(title: "Unsent goal")
        store.reset(keepingUnsent: true)
        goals.reset(keepingUnsent: true)
        XCTAssertTrue(store.tasks.isEmpty && store.pendingCount == 0)
        await backend.fail(with: nil)
        let back = makeStore(), goalsBack = makeGoals()
        XCTAssertNil(back.task(sent.id), "nothing else of the account stays")
        XCTAssertNotNil(back.task(unsent.id))
        XCTAssertFalse(goalsBack.ready, "the goals are still to be read")
        back.sync()
        goalsBack.sync()
        await wait("to be sent") { back.pendingCount + goalsBack.pendingCount == 0 }
        let there = await (backend.tasks[unsent.id], backend.goals[goal.id])
        XCTAssertNotNil(there.0)
        XCTAssertNotNil(there.1)
    }

    // MARK: Coming back

    func testGoalsComeBackWithTheConnection() async {
        await backend.has(Goal(title: "There"))
        await backend.fail(with: APIError.offline)
        let goals = makeGoals()
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        XCTAssertEqual(goals.loadError, .offline)
        await backend.fail(with: nil)
        goals.networkChanged(available: true)
        await wait("for the goals") { goals.ready }
        XCTAssertNil(goals.trouble)
        XCTAssertEqual(goals.goals.count, 1)
    }

    func testTheRangeOnScreenIsReadFirstEveryTimeAndEarlierDaysToo() async {
        let store = makeStore()
        let year = day.adding(days: -365)...day, month = day.adding(days: -20)...day.adding(days: 20), week = day...day.adding(days: 6)
        for range in [year, month, week] { await store.load(range) }
        let old = item("Old", on: day.adding(days: -500))
        await backend.has(old)
        await store.loadEarlier(before: day)
        XCTAssertNotNil(store.task(old.id))
        await backend.forget(old.id)
        for round in 1...2 {
            let before = await backend.reads.count
            await store.refresh()
            let reads = await Array(backend.reads.dropFirst(before))
            XCTAssertEqual(reads.first, week, "round \(round)")
            XCTAssertEqual(Set(reads), [week, month, year])
        }
        XCTAssertNil(store.task(old.id), "done or deleted elsewhere: gone from the earlier days")
        let earlier = await backend.earlierReads
        XCTAssertEqual(earlier, 3)
    }

    // MARK: Sending

    func testDifferentTasksGoOutTogetherAndOneTasksChangesInOrder() async {
        await backend.takeTime(.milliseconds(60))
        let store = makeStore()
        let ids = (0..<12).map { store.create(title: "Task \($0)", date: day).id }
        try? await Task.sleep(for: .milliseconds(20))
        store.edit(ids[0], TaskPatch(title: "Once"))
        store.edit(ids[0], TaskPatch(title: "Twice"))
        await wait("to be sent") { store.pendingCount == 0 }
        let (together, ofOne, there) = await (backend.together, backend.togetherOfOneTask, backend.tasks)
        XCTAssertEqual(together, 6)
        XCTAssertEqual(ofOne, 1)
        XCTAssertEqual(there.count, 12)
        XCTAssertEqual(there[ids[0]]?.title, "Twice")
    }

    func testATaskBroughtBackKeepsItsPlaceAfterTheNextRead() async {
        let store = makeStore()
        let first = store.create(title: "A", date: day)
        store.create(title: "B", date: day)
        store.create(title: "C", date: day)
        await wait("to be sent") { store.pendingCount == 0 }
        await store.load(day...day)
        let step = store.delete(first.id)!.undo!
        await wait("to be sent") { store.pendingCount == 0 }
        XCTAssertTrue(store.undo(step))
        await wait("to be sent") { store.pendingCount == 0 }
        await store.load(day...day)
        XCTAssertEqual(store.openInOrder(on: day).map(\.title), ["A", "B", "C"])
    }

    // MARK: Erasing and signing out

    func testNothingOnItsWayComesBackAfterErasing() async {
        await backend.takeTime(.milliseconds(80))
        let store = makeStore()
        store.create(title: "On its way", date: day)
        try? await Task.sleep(for: .milliseconds(20))
        await store.hold()
        let there = await backend.tasks.count
        XCTAssertEqual(there, 1, "it arrived before the erasing")
        let step = store.delete(store.tasks(on: day)[0].id)!.undo!
        store.reset()
        XCTAssertFalse(store.undo(step))
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(store.tasks.isEmpty)
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertTrue(makeStore().tasks.isEmpty, "nor from the disk")
        // The store goes on as before.
        store.create(title: "A fresh start", date: day)
        await wait("to be sent") { store.pendingCount == 0 }
    }

    func testErasingEverythingKeepsThePersonSignedIn() async throws {
        let model = AppModel(launch: LaunchOptions(["-uitest", "-today", "2026-12-21"]))
        let store = model.store!, goals = model.goals!
        await store.load(day.adding(days: -30)...day.adding(days: 30))
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        XCTAssertFalse(store.tasks.isEmpty)
        XCTAssertFalse(goals.goals.isEmpty)
        model.prefs.sizeGuesses = false
        try await model.eraseData()
        XCTAssertTrue(model.store === store && store.tasks.isEmpty && goals.goals.isEmpty && goals.steps.isEmpty)
        XCTAssertNotNil(model.session.user)
        XCTAssertFalse(model.prefs.sizeGuesses)
        await store.refresh()
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        XCTAssertTrue(store.tasks.isEmpty && goals.goals.isEmpty, "gone from the server too")
        XCTAssertTrue(goals.ready)
    }

    func testErasingOfflineChangesNothing() async {
        let model = AppModel(launch: LaunchOptions(["-uitest", "-offline", "-today", "2026-12-21"]))
        let t = model.store!.create(title: "Stays", date: day)
        do {
            try await model.eraseData()
            XCTFail("erased without the server")
        } catch {
            XCTAssertEqual(error as? APIError, .offline)
        }
        XCTAssertNotNil(model.store?.task(t.id))
        XCTAssertEqual(model.store?.pendingCount, 1)
    }

    func testATryThatCameDueDuringAFailedErasingIsMadeAfterIt() async {
        await backend.fail(with: APIError.offline)
        let store = makeStore(), goals = makeGoals()
        await store.load(day...day)
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        XCTAssertEqual(store.trouble, .offline)
        XCTAssertEqual(goals.trouble, .offline)
        await store.hold()
        await goals.hold()
        // (The first try comes two seconds after the failure.)
        try? await Task.sleep(for: .milliseconds(2300))
        await backend.fail(with: nil)
        let before = await backend.reads.count
        XCTAssertEqual(before, 1, "nothing is tried while everything is held")
        store.release()
        goals.release()
        await wait("to be back online") { store.isOnline && goals.trouble == nil }
        XCTAssertTrue(goals.ready)
        let after = await backend.reads.count
        XCTAssertEqual(after, 2, "read again, once")
    }

    func testAnErasingWhoseAnswerWasLostShowsWhatTheServerHas() async {
        let t = item("Erased"), g = Goal(title: "Erased too")
        await backend.has(t)
        await backend.has(g)
        let store = makeStore(), goals = makeGoals()
        await store.load(day...day)
        await goals.load(today: day, weekStart: 1, aiOffered: false)
        XCTAssertEqual(store.tasks.count, 1)
        XCTAssertEqual(goals.goals.count, 1)
        await store.hold()
        await goals.hold()
        await backend.forget(t.id)
        await backend.forget(g.id)
        store.release()
        goals.release()
        await wait("for what the server has") { store.tasks.isEmpty && goals.goals.isEmpty }
    }

    func testSigningOutSendsWhatWaitsFirst() async {
        let model = AppModel(launch: LaunchOptions(["-uitest", "-today", "2026-12-21"]))
        let t = model.store!.create(title: "Typing", date: day)
        model.store!.edit(t.id, TaskPatch(notes: "to the end"), debounce: true)
        let out = await model.signOut()
        XCTAssertTrue(out)
        XCTAssertNil(model.session.user)
        XCTAssertNil(model.store)
        let there = try? await model.session.backend.fetchTasks(from: day, to: day).tasks.first { $0.id == t.id }
        XCTAssertEqual(there?.notes, "to the end")
    }

    func testSigningOutStopsWhenSomethingCannotBeSent() async {
        let model = AppModel(launch: LaunchOptions(["-uitest", "-offline", "-today", "2026-12-21"]))
        model.store!.create(title: "Unsent", date: day)
        let out = await model.signOut()
        XCTAssertFalse(out)
        XCTAssertNotNil(model.session.user, "still signed in")
        XCTAssertEqual(model.store?.pendingCount, 1)
        model.signOutAnyway()
        XCTAssertNil(model.session.user)
    }
}
