import XCTest
@testable import Hyperanchor

/// "Suggested for today": the Swift port of src/lib/suggest.ts and of `Passed` (src/components/prefs.ts) must agree with
/// the web exactly (expected values from `node scripts/ios-fixtures.mjs`), and the page keeps its lines still while the
/// person goes through them.
@MainActor
final class SuggestTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct PastRow: Decodable {
            let title: String, date: DayKey, done: Bool, goalId: String?
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                title = try c.decode(String.self)
                date = try c.decode(DayKey.self)
                done = try c.decode(Int.self) == 1
                goalId = try c.decode(String?.self)
            }
        }
        struct DayRow: Decodable {
            let day: DayKey, habits: [Habit]
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                day = try c.decode(DayKey.self)
                habits = try c.decode([Habit].self)
            }
        }
        struct History: Decodable { let past: [PastRow], usual: Int, days: [DayRow] }
        struct Step: Decodable { let id: String, title: String, goalId: String }
        struct Task: Decodable { let id: String, title: String, goalId: String? }
        struct Dealt: Decodable { let day: DayKey, task: String?, step: Step?, habit: String? }
        struct Did: Decodable { let took: [String], held: [String], habits: [String] }
        struct Page: Decodable {
            let steps: [Step], dealt: [Dealt], onDay: [Task], usual: Int, open: [String], resting: [String], gone: [String], muted: [String]
            let did: Did, habits: [Habit]
        }
        struct Pass: Decodable { let key: String, day: DayKey?, on: Bool, passed: [String: [DayKey]], muted: [String], here: Bool }
        struct Read: Decodable {
            let day: DayKey, passed: [String: [DayKey]]
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                day = try c.decode(DayKey.self)
                passed = try c.decode([String: [DayKey]].self)
            }
        }
        let today: DayKey, light: Int, reach: Int, days: Int, ahead: Int
        let keys: [[String]], histories: [History], rooms: [[Int]], pageHabits: [Habit], pages: [Page], passes: [Pass], reads: [Read]
    }

    private static let web: Fixtures = {
        let url = Bundle(for: SuggestTests.self).url(forResource: "web-suggest", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()
    private var web: Fixtures { Self.web }

    private func step(_ s: Fixtures.Step) -> GoalStep { GoalStep(id: s.id, goalId: s.goalId, title: s.title, day: web.today, minutes: 30, state: .new) }

    // MARK: The same as the web

    func testTheNumbersAndTheKeysAreTheWebs() {
        XCTAssertEqual([Suggest.lightDay, Suggest.habitReach, Suggest.habitDays, Suggest.habitAhead], [web.light, web.reach, web.days, web.ahead])
        for pair in web.keys { XCTAssertEqual(Suggest.habitKey(pair[0]), pair[1], pair[0]) }
        for r in web.rooms { XCTAssertEqual(Suggest.roomFor(have: r[0], usual: r[1]), r[2], "\(r)") }
    }

    func testTheHabitsFoundAreTheWebs() {
        for (i, h) in web.histories.enumerated() {
            let past = h.past.map { Suggest.Past(title: $0.title, date: $0.date, done: $0.done, goalId: $0.goalId) }
            XCTAssertEqual(Suggest.usualDay(web.today, past: past), h.usual, "history \(i)")
            for d in h.days { XCTAssertEqual(Suggest.habitsFor(d.day, today: web.today, past: past), d.habits, "history \(i), \(d.day)") }
        }
    }

    func testWhatAPageOffersIsTheWebs() {
        for (i, p) in web.pages.enumerated() {
            let steps = p.steps.map(step)
            let dealt = p.dealt.map { Suggest.Dealt(day: $0.day, task: $0.task, step: $0.step.map(step), habit: $0.habit) }
            let did = Suggest.dealtOn(web.today, dealt, onDay: Set(p.onDay.map(\.id)), steps: steps)
            XCTAssertEqual(did.took.sorted(), p.did.took, "page \(i)")
            XCTAssertEqual(did.held.map(\.id), p.did.held, "page \(i)")
            XCTAssertEqual(did.habits.sorted(), p.did.habits, "page \(i)")
            let got = Suggest.offersFor(
                steps: steps, held: did.held, habits: web.pageHabits,
                onDay: p.onDay.filter { !did.took.contains($0.id) }.map { ($0.title, $0.goalId) },
                usual: p.usual, open: Set(p.open), resting: Set(p.resting),
                gone: { p.gone.contains($0) || did.habits.contains($0) }, muted: { p.muted.contains($0) })
            XCTAssertEqual(got, p.habits, "page \(i)")
        }
    }

    func testWhatWasWavedAwayIsRememberedAsOnTheWeb() {
        var passed = Passed()
        for (i, p) in web.passes.enumerated() {
            if let day = p.day { passed.pass(p.key, on: day, p.on) } else { passed.forget(p.key) }
            XCTAssertEqual(passed.days, p.passed, "change \(i)")
            XCTAssertEqual(passed.days.keys.filter(passed.isMuted).sorted(), p.muted.sorted(), "change \(i)")
            XCTAssertEqual(passed.isPassed(p.key, on: p.day ?? web.today), p.here, "change \(i)")
        }
        let defaults = freshDefaults()
        var saved = Passed()
        let t = web.today
        for (key, back) in [("run", 29), ("run", 28), ("run", 1), ("read", 30), ("shop", 0)] { saved.pass(key, on: t.adding(days: -back), true) }
        saved.save(account: "a", defaults: defaults)
        for r in web.reads { XCTAssertEqual(Passed.read(account: "a", today: r.day, defaults: defaults).days, r.passed, "\(r.day)") }
        // Another account on the same phone knows nothing of it.
        XCTAssertEqual(Passed.read(account: "b", today: t, defaults: defaults), Passed())
    }

    // MARK: The page

    private let today = DayKey("2026-12-21")!

    private func freshDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "SuggestTests")!
        defaults.removePersistentDomain(forName: "SuggestTests")
        return defaults
    }

    /// The day page's parts over a server that knows two habits and offers a step for one goal.
    @MainActor
    private struct Page {
        let server: HabitServer
        let store: TaskStore
        let goals: GoalStore
        let habits: HabitStore
        let actions: TaskActions
        let today: DayKey

        init(today: DayKey, defaults: UserDefaults) async {
            server = HabitServer(today: today)
            store = TaskStore(backend: server, cache: nil)
            goals = GoalStore(backend: server, cache: nil)
            habits = HabitStore(backend: server, account: "a", today: today, defaults: defaults)
            actions = TaskActions(store: store, toaster: Toaster(), today: today)
            self.today = today
            await goals.load(today: today, weekStart: 1, aiOffered: false)
        }

        func offers(_ day: DayKey) -> [DayOffer] {
            let steps = DayEntry.steps(goals.steps, of: goals.goals, on: day, today: today, offered: true, rested: habits.resting(today))
            return steps.map(DayOffer.step) + habits.offers(on: day, today: today, stored: store.tasks(on: day), steps: steps, open: ["g"]).map(DayOffer.habit)
        }

        func titles(_ day: DayKey) -> [String] { offers(day).map(\.title) }
        func add(_ title: String, _ day: DayKey) { actions.add(offers(day).filter { $0.title == title }, to: day, goals: goals, habits: habits) }
        func pass(_ title: String, _ day: DayKey) { actions.pass(offers(day).first { $0.title == title }!, on: day, goals: goals, habits: habits) }
    }

    func testALineTakenLeavesTheOthersWhereTheyAreAndUndoPutsItBack() async {
        let page = await Page(today: today, defaults: freshDefaults())
        await page.habits.read(today, today: today)
        XCTAssertEqual(page.titles(today), ["Easy 4 km", "Water the plants", "Read 20 pages"])
        page.add("Water the plants", today)
        XCTAssertEqual(page.titles(today), ["Easy 4 km", "Read 20 pages"])
        XCTAssertEqual(page.store.tasks(on: today).map(\.title), ["Water the plants"])
        XCTAssertEqual(page.actions.toaster.current?.message, "Added to today")
        XCTAssertEqual(page.store.undoLast(), "Task removed")
        XCTAssertEqual(page.titles(today), ["Easy 4 km", "Water the plants", "Read 20 pages"])
        XCTAssertTrue(page.store.tasks(on: today).isEmpty)
    }

    func testAddAllKeepsTheOrderAndOneUndoTakesItBack() async {
        let page = await Page(today: today, defaults: freshDefaults())
        await page.habits.read(today, today: today)
        page.store.create(title: "Mine", date: today, position: 1000)
        page.actions.add(page.offers(today), to: today, goals: page.goals, habits: page.habits)
        XCTAssertEqual(page.store.openInOrder(on: today).map(\.title), ["Easy 4 km", "Water the plants", "Read 20 pages", "Mine"])
        XCTAssertEqual(page.titles(today), [])
        XCTAssertEqual(page.actions.toaster.current?.message, "Added 3 tasks")
        XCTAssertEqual(page.store.undoLast(), "3 tasks removed")
        XCTAssertEqual(page.store.openInOrder(on: today).map(\.title), ["Mine"])
        XCTAssertEqual(page.titles(today), ["Easy 4 km", "Water the plants", "Read 20 pages"])
    }

    func testAStepGoesOnThePagesDayAndOnlyTodaysPageRestsItsGoal() async {
        let page = await Page(today: today, defaults: freshDefaults())
        let tomorrow = today.adding(days: 1)
        page.pass("Foam roll", tomorrow)
        XCTAssertEqual(page.titles(tomorrow), [])
        XCTAssertEqual(page.titles(today), ["Easy 4 km"])
        XCTAssertEqual(page.store.undoLast(), "Suggestion brought back")
        XCTAssertEqual(page.titles(tomorrow), ["Foam roll"])
        page.add("Easy 4 km", today)
        XCTAssertEqual(page.titles(today), [], "the goal rests until tomorrow")
        XCTAssertEqual(page.titles(tomorrow), ["Foam roll"])
        XCTAssertEqual(page.store.undoLast(), "Step taken back")
        XCTAssertEqual(page.titles(today), ["Easy 4 km"])
    }

    func testNotNowIsKeptForTheDayAndForgottenWithTheData() async {
        let defaults = freshDefaults()
        let page = await Page(today: today, defaults: defaults)
        await page.habits.read(today, today: today)
        page.pass("Read 20 pages", today)
        XCTAssertEqual(page.actions.toaster.current?.message, "Suggestion dismissed")
        XCTAssertEqual(page.titles(today), ["Easy 4 km", "Water the plants"])
        // The app opened again: still not offered.
        let again = await Page(today: today, defaults: defaults)
        await again.habits.read(today, today: today)
        XCTAssertEqual(again.titles(today), ["Easy 4 km", "Water the plants"])
        again.habits.forget()
        let afresh = await Page(today: today, defaults: defaults)
        await afresh.habits.read(today, today: today)
        XCTAssertEqual(afresh.titles(today), ["Easy 4 km", "Water the plants", "Read 20 pages"])
    }

    /// A session that ends drops its store without a reset: the undo steps kept in it must not hold it in memory.
    func testTheUndoStepsLetTheirStoreGo() async throws {
        for act: (Page) -> Void in [{ $0.add("Easy 4 km", self.today) }, { $0.add("Water the plants", self.today) },
                                    { $0.pass("Easy 4 km", self.today) }, { $0.pass("Water the plants", self.today) }] {
            weak var store: TaskStore?
            do {
                let page = await Page(today: today, defaults: freshDefaults())
                await page.habits.read(today, today: today)
                act(page)
                // The toast's own Undo holds the store too, but only while the toast is up.
                page.actions.toaster.dismiss()
                store = page.store
            }
            // What was being sent ends first.
            for _ in 0..<100 where store != nil { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNil(store)
        }
    }

    func testADayIsAskedAboutOnceAndNotWhenLeafedPastOrOutOfReach() async {
        let page = await Page(today: today, defaults: freshDefaults())
        await page.habits.read(today, today: today)
        await page.habits.read(today, today: today)
        await page.habits.read(today.adding(days: -1), today: today)
        await page.habits.read(today.adding(days: 32), today: today)
        let past = Task { await page.habits.read(today.adding(days: 2), today: today) }
        past.cancel()
        await past.value
        let asked = await page.server.asked
        XCTAssertEqual(asked, [today])
    }

    /// The demo has habits to show on the light days after its today.
    func testTheDemoKnowsHabits() async throws {
        let demo = DemoBackend(today: today, rich: true, latency: .zero)
        for n in 0...6 {
            let answer = try await demo.habits(for: today.adding(days: n), today: today)
            XCTAssertFalse(answer.habits.isEmpty, "day \(n)")
            XCTAssertGreaterThan(answer.usual, 0)
        }
    }
}

/// A server with a goal that has a step for today and one for tomorrow, and two habits for any day.
private actor HabitServer: Backend {
    let today: DayKey
    private(set) var asked: [DayKey] = []
    init(today: DayKey) { self.today = today }

    func habits(for day: DayKey, today: DayKey) async throws -> DayHabits {
        asked.append(day)
        return DayHabits(habits: ["Water the plants", "Read 20 pages"].map { Habit(key: Suggest.habitKey($0), title: $0, goalId: nil) }, usual: 4)
    }

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        let goal = Goal(id: "g", title: "Half-marathon", ai: true, plannedWeek: week)
        return GoalsSnapshot(goals: [goal], tasks: [], steps: [
            GoalStep(id: "s1", goalId: "g", title: "Easy 4 km", day: today, minutes: 30, state: .new),
            GoalStep(id: "s2", goalId: "g", title: "Foam roll", day: today.adding(days: 1), minutes: 15, state: .new),
        ])
    }

    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) { ([], nil) }
    func createTask(_ task: TaskItem, stepId: String?) async throws {}
    func updateTask(id: String, patch: TaskPatch) async throws {}
    func deleteTask(id: String, stepBack: Bool) async throws {}
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        throw APIError.unauthorized
    }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}
    nonisolated func setToken(_ token: String?) {}
}
