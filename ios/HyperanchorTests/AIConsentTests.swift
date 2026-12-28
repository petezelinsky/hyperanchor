import XCTest
@testable import Hyperanchor

/// The consent to the AI (`AIConsent`, the web's AiConsent.tsx): kept on this device for each account, and nothing goes to
/// the AI while it isn't given — not from the screens, not from the stores, not from the backend.
@MainActor
final class AIConsentTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() async throws {
        suite = "AIConsentTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        // The app's own consent decides the gate again.
        AIGate.set(AIConsent.shared.granted)
    }

    func testTheAnswerIsKeptForEachAccount() {
        let consent = AIConsent(defaults: defaults)
        consent.use(account: "a", defaults: defaults)
        XCTAssertTrue(consent.unanswered)
        XCTAssertFalse(consent.granted)
        XCTAssertFalse(AIGate.isOpen)

        consent.allow()
        XCTAssertTrue(consent.granted)
        XCTAssertFalse(consent.unanswered)
        XCTAssertTrue(AIGate.isOpen)

        // Another account signing in here is asked afresh.
        consent.use(account: "b", defaults: defaults)
        XCTAssertTrue(consent.unanswered)
        XCTAssertFalse(AIGate.isOpen)
        consent.decline()
        XCTAssertEqual(consent.answer, .no)
        XCTAssertFalse(consent.unanswered)
        XCTAssertFalse(AIGate.isOpen)

        // The first account's answer stands, read back from the disk.
        let later = AIConsent(defaults: defaults)
        later.use(account: "a", defaults: defaults)
        XCTAssertTrue(later.granted)
        XCTAssertTrue(AIGate.isOpen)
        later.use(account: "b", defaults: defaults)
        XCTAssertEqual(later.answer, .no)

        // No one signed in: nothing to ask, and the gate is shut.
        later.use(account: nil, defaults: defaults)
        XCTAssertFalse(later.unanswered)
        XCTAssertFalse(AIGate.isOpen)
    }

    func testTurningItOffShutsTheGateAtOnce() {
        let consent = AIConsent(defaults: defaults)
        consent.use(account: "a", defaults: defaults)
        consent.allow()
        XCTAssertTrue(AIGate.isOpen)
        consent.decline()
        XCTAssertFalse(consent.granted)
        XCTAssertFalse(AIGate.isOpen)
    }

    func testADeletedAccountsAnswerGoesWithIt() {
        let consent = AIConsent(defaults: defaults)
        consent.use(account: "a", defaults: defaults)
        consent.allow()
        consent.forget(account: "a")
        XCTAssertNil(consent.answer)
        XCTAssertFalse(AIGate.isOpen)
        consent.use(account: "a", defaults: defaults)
        XCTAssertTrue(consent.unanswered)
    }

    func testAnAnswerFixedForTheLaunch() {
        let consent = AIConsent(defaults: defaults)
        consent.use(account: "a", defaults: defaults)
        consent.allow()
        // `-aiConsent ask`: asked, whatever was answered before.
        consent.use(account: "a", defaults: defaults, fixed: .some(nil))
        XCTAssertTrue(consent.unanswered)
        XCTAssertFalse(AIGate.isOpen)
        consent.use(account: "a", defaults: defaults, fixed: .no)
        XCTAssertEqual(consent.answer, .no)
        consent.use(account: "a", defaults: defaults, fixed: .yes)
        XCTAssertTrue(AIGate.isOpen)
        // Signed out, a fixed answer means nothing.
        consent.use(account: nil, defaults: defaults, fixed: .yes)
        XCTAssertNil(consent.answer)
    }

    func testTheObstaclesAreAskedAboutApartWhereTheAnswerIsOlder() {
        // An answer from version 1.0.1 or before: its question didn't speak of them.
        defaults.set(["a": "yes", "b": "no"], forKey: "aiConsent")
        let consent = AIConsent(defaults: defaults)
        consent.use(account: "a", defaults: defaults)
        XCTAssertTrue(consent.granted)
        XCTAssertFalse(consent.knowsObstacles)
        XCTAssertTrue(consent.obstaclesUnasked)
        // Answered, either way, they aren't asked about again; the rest of the AI stays allowed.
        consent.answeredObstacles()
        XCTAssertFalse(consent.obstaclesUnasked)
        XCTAssertTrue(consent.granted)
        consent.use(account: "a", defaults: defaults)
        XCTAssertTrue(consent.knowsObstacles)

        // With the AI off there is nothing to ask about apart: allowing it now names them.
        consent.use(account: "b", defaults: defaults)
        XCTAssertFalse(consent.obstaclesUnasked)
        consent.allow()
        XCTAssertTrue(consent.knowsObstacles)
        XCTAssertFalse(consent.obstaclesUnasked)

        // The account gone, that goes with it, and only its own.
        consent.forget(account: "b")
        XCTAssertFalse(consent.knowsObstacles)
        consent.use(account: "a", defaults: defaults)
        XCTAssertTrue(consent.knowsObstacles)

        consent.use(account: "a", defaults: defaults, fixed: .yes, early: true)
        XCTAssertTrue(consent.obstaclesUnasked)
        consent.use(account: "a", defaults: defaults, fixed: .yes)
        XCTAssertFalse(consent.obstaclesUnasked)
    }

    func testNothingGoesToTheAIBeforeItIsAllowed() async {
        AIGate.set(false)
        // A server nothing can reach: were the call to go out, it would fail as offline, not as the AI not being there.
        let backend = HTTPBackend(baseURL: URL(string: "http://127.0.0.1:9")!)
        let today = DayKey("2026-12-07")!
        let input = SummaryInput(period: .week, start: today, end: today, label: "Dec 7 – 13", current: true, today: today,
                                 done: 8, planned: 8, upcoming: 0, activeDays: 1, elapsedDays: 1, previous: nil, series: [],
                                 weekdays: [], doneTitles: ["Water the plants"], openTitles: [])
        let calls: [(String, () async throws -> Void)] = [
            ("speak", { _ = try await backend.speak(SpeakAsk(today: today, weekStart: 1, day: today, words: "Call mom"), audio: nil) }),
            ("summarize", { _ = try await backend.summarize(input) }),
            ("guessSize", { _ = try await backend.guessSize(title: "Water the plants") }),
            ("guessSizes", { _ = try await backend.guessSizes(ids: ["a"]) }),
            ("planSteps", { _ = try await backend.planSteps(today: today, weekStart: 1) }),
        ]
        for (name, call) in calls {
            do {
                try await call()
                XCTFail("\(name) went out")
            } catch {
                XCTAssertEqual(error as? AIFailure, .notConfigured, name)
            }
        }
    }

    func testGoalsAreNotPlannedBeforeItIsAllowed() async throws {
        let today = DayKey("2026-12-07")!
        let backend = CountingPlans()
        let goals = GoalStore(backend: backend, cache: nil)
        var allowed = false
        goals.mayPlan = { allowed }
        await goals.load(today: today, weekStart: 1, aiOffered: true)
        await goals.planIfDue()
        var plans = await backend.plans
        XCTAssertEqual(plans, 0)
        XCTAssertEqual(goals.planning, .idle)
        // Allowed: the goal due its plan gets it.
        allowed = true
        await goals.planIfDue()
        plans = await backend.plans
        XCTAssertEqual(plans, 1)
    }
}

/// A goal with "Plan with AI" on, due this week's plan; counts the plans asked for.
private actor CountingPlans: Backend {
    let goal = Goal(title: "Run a half marathon", ai: true)
    private(set) var plans = 0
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
        GoalsSnapshot(goals: [goal], tasks: [], steps: [])
    }
    func planSteps(today: DayKey, weekStart: Int) async throws -> StepPlan {
        plans += 1
        return StepPlan(week: today.startOfWeek, planned: [goal.id], steps: [], more: false, left: nil)
    }
}
