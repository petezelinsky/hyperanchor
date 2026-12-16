import XCTest
@testable import Hyperanchor

/// The Agent against the demo's in-memory server: the morning, an answer, a task given to it, the person's edits, the
/// rules the page and the server share, and the AI gate in front of all of it.
@MainActor
final class AgentTests: XCTestCase {
    let today = DayKey("2026-10-22")!

    override func setUp() {
        AIGate.set(true)
    }

    override func tearDown() {
        AIGate.set(false)
    }

    private func make(_ backend: DemoBackend) -> (AgentModel, TaskStore) {
        let store = TaskStore(backend: backend, cache: nil)
        let defaults = UserDefaults(suiteName: "agent-tests")!
        defaults.removePersistentDomain(forName: "agent-tests")
        let agent = AgentModel(backend: backend, account: "test", defaults: defaults, toaster: Toaster()) { [today] in today }
        agent.onTask = { store.absorb([$0]) }
        return (agent, store)
    }

    func testTheMorningAnAnswerAndATaskGiven() async {
        let backend = DemoBackend(today: today, latency: .zero)
        let (agent, store) = make(backend)
        await store.load(today...today)
        await agent.load()
        XCTAssertEqual(agent.page?.run, nil)
        let started = await agent.run()
        XCTAssertEqual(started, true)
        let run = agent.page?.run
        XCTAssertNotNil(run?.endedAt)
        XCTAssertEqual(run?.seen, 5)
        XCTAssertEqual(run?.started, 2)
        XCTAssertFalse(agent.working)
        // "Call Mom" asks; the answer makes it things to ask, with the answer first.
        let ask = agent.page?.items.first { $0.kind == .ask }
        XCTAssertEqual(agent.asks(store), 1)
        let made = await agent.answer(ask!.taskId, "The trip in May")
        XCTAssertEqual(made?.kind, .questions)
        XCTAssertEqual(made?.body.items?.first, "The trip in May?")
        XCTAssertEqual(agent.asks(store), 0)
        // A task given: added to the day, a draft made of it.
        let id = UUID().uuidString.lowercased()
        let given = await agent.give("Email Priya about the launch", id: id)
        XCTAssertEqual(try? given.get().kind, .letter)
        XCTAssertTrue(agent.giving.isEmpty)
        XCTAssertEqual(store.task(id)?.title, "Email Priya about the launch")
        XCTAssertTrue(store.tasks(on: today).contains { $0.id == id })
        XCTAssertEqual(agent.page?.items.first { $0.taskId == id }?.kind, .letter)
    }

    func testAChangeAndUndo() async {
        let backend = DemoBackend(today: today, latency: .zero)
        let (agent, _) = make(backend)
        await agent.load()
        await agent.run()
        let parts = agent.page!.items.first { $0.kind == .parts }!
        guard case .item(let fewer) = await agent.change(parts.taskId, words: "fewer parts", text: nil) else { return XCTFail("Not changed") }
        XCTAssertEqual(fewer.body.parts?.count, (parts.body.parts?.count ?? 0) - 1)
        XCTAssertEqual(fewer.undo, 1)
        await agent.edit(parts.taskId, AgentEdit(step: .undo))
        let back = agent.page!.items.first { $0.taskId == parts.taskId }!
        XCTAssertEqual(back.body.parts, parts.body.parts)
        XCTAssertEqual(back.redo, 1)
    }

    func testOutOfTokensTheAnswerWaits() async {
        let backend = DemoBackend(today: today, latency: .zero)
        let (agent, _) = make(backend)
        await agent.load()
        await agent.run()
        await backend.setTokensLeft(100)
        await agent.load()
        let ask = agent.page!.items.first { $0.kind == .ask }!
        let made = await agent.answer(ask.taskId, "Dinner on Sunday")
        XCTAssertNil(made)
        let kept = agent.page!.items.first { $0.taskId == ask.taskId }!
        XCTAssertEqual(kept.answer, "Dinner on Sunday")
        XCTAssertFalse(kept.asksYou(left: agent.page!.left))
        XCTAssertEqual(agent.page?.waiting.first?.answer, "Dinner on Sunday")
    }

    /// Nothing goes to Claude before the person allows the AI: not the morning, not an answer.
    func testTheGateIsShut() async {
        AIGate.set(false)
        let backend = DemoBackend(today: today, latency: .zero)
        let (agent, _) = make(backend)
        await agent.load()
        XCTAssertNotNil(agent.page)
        let started = await agent.run(quiet: true)
        XCTAssertEqual(started, false)
        XCTAssertNil(agent.page?.run)
    }

    func testTheClaudeLinkCutsAtAWholeCharacter() {
        let short = AgentRules.claudeLink("Find a hotel in Lisbon")
        XCTAssertFalse(short.cut)
        XCTAssertEqual(short.url.absoluteString, "https://claude.ai/new?q=Find%20a%20hotel%20in%20Lisbon")
        let long = AgentRules.claudeLink(String(repeating: "żółw ", count: 2000))
        XCTAssertTrue(long.cut)
        let ask = long.url.absoluteString.replacingOccurrences(of: "https://claude.ai/new?q=", with: "")
        XCTAssertLessThanOrEqual(ask.utf16.count, AgentRules.linkAskMax)
        XCTAssertNotNil(ask.removingPercentEncoding)
    }

    func testWordsAsTheWebSaysThem() {
        XCTAssertEqual(AgentWords.endedHead(1, 1), "This morning the agent started your task")
        XCTAssertEqual(AgentWords.endedHead(3, 0), "This morning the agent went through your 3 tasks")
        XCTAssertEqual(AgentWords.endedHead(12, 4), "This morning the agent started 4 of your 12 tasks")
        XCTAssertEqual(AgentWords.tokensLeft(1), "1 token left")
        XCTAssertEqual(AgentWords.tokensLeft(13160), "13,160 tokens left")
        XCTAssertEqual(AgentScreen.sameTitle("Email  Priya — about the LAUNCH!"), AgentScreen.sameTitle("email priya about the launch"))
    }

    /// Split: the suggested parts become the task's own; the row then counts them, shows the next one, and can't be
    /// changed in a few words any more.
    func testSplitIntoTheTasksOwnParts() async {
        let backend = DemoBackend(today: today, latency: .zero)
        let (agent, store) = make(backend)
        await store.load(today...today)
        await agent.load()
        await agent.run()
        let item = agent.page!.items.first { $0.kind == .parts && store.task($0.taskId)?.parts == nil }!
        let suggested = item.body.parts ?? []
        XCTAssertEqual(AgentWords.label(item, parts: nil, busy: nil, reading: false, short: false)?.text, "\(suggested.count) parts")
        let next = suggested.map { TaskPart(id: Parts.newID(), title: $0.title, size: $0.taskSize) }
        let outcome = store.changeParts(item.taskId, to: next, undone: "Split undone", toast: "Split into \(next.count) parts")
        XCTAssertEqual(outcome.notice?.message, "Split into \(next.count) parts")
        let own = store.task(item.taskId)!.parts!
        XCTAssertEqual(own.map(\.title), suggested.map(\.title))
        XCTAssertEqual(AgentWords.label(item, parts: own, busy: nil, reading: false, short: false)?.text, "0 of \(own.count)")
        XCTAssertEqual(AgentWords.preview(item, parts: own), "Next: \(own[0].title)")
        store.togglePart(item.taskId, part: own[0].id)
        let ticked = store.task(item.taskId)!.parts!
        XCTAssertEqual(AgentWords.label(item, parts: ticked, busy: nil, reading: false, short: false)?.text, "1 of \(own.count)")
        XCTAssertEqual(AgentWords.preview(item, parts: ticked), "Next: \(own[1].title)")
        XCTAssertFalse(item.kind.changeable(inParts: true))
        XCTAssertTrue(item.kind.changeable(inParts: false))
        // Undo takes the split back.
        XCTAssertNotNil(store.undoLast())
        XCTAssertNotNil(store.undoLast())
        XCTAssertNil(store.task(item.taskId)?.parts)
    }
}
