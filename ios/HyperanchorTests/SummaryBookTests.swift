import XCTest
@testable import Hyperanchor

/// The AI summary: when it unlocks, what its panel says of it (AiSummary.tsx), what the app keeps of it (`SummaryBook`,
/// the web's summaryStore.ts) and how the demo's server answers.
@MainActor
final class SummaryBookTests: XCTestCase {
    private let today = DayKey("2026-12-07")!
    private let week = "a:week:2026-12-07"
    private let month = "a:month:2026-12-01"

    /// The demo's server with so many tasks done today, and what the page would send for a period of them.
    private func server(done: Int) async throws -> (backend: DemoBackend, input: @MainActor (Stats.Period) -> SummaryInput) {
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let tasks = (0..<done).map { self.done("Task \($0)") }
        for task in tasks { try await backend.createTask(task, stepId: nil) }
        return (backend, { [today] period in
            Stats.summaryInput(period, offset: 0, today: today, firstDay: today) { $0 == today ? tasks : [] }
        })
    }

    private func done(_ title: String) -> TaskItem {
        TaskItem(id: TaskItem.newID(), date: today, title: title, notes: "", done: true, createdAt: "", updatedAt: "")
    }

    private func saved(_ id: String = "s", period: String = "week", start: String = "2026-12-07", end: String = "2026-12-13",
                       createdAt: String = "2026-12-07T20:05:00.000Z") -> SavedSummary {
        SavedSummary(id: id, period: period, start: DayKey(start)!, end: DayKey(end)!, label: "", done: 9,
                     summary: AISummary(headline: "A good week.", points: ["One.", "Two."], next: "Rest."), tokens: 2800, createdAt: createdAt)
    }

    // MARK: When it can be written, and what the panel says

    func testWhenASummaryUnlocks() {
        XCTAssertEqual(Stats.Period.allCases.map(\.unlock), [8, 32, 128])
        XCTAssertEqual(Stats.Period.week.toUnlock(done: 5, since: nil), 3)
        XCTAssertEqual(Stats.Period.week.toUnlock(done: 10, since: nil), 0)
        XCTAssertEqual(Stats.Period.week.toUnlock(done: 10, since: 8), 6)
        XCTAssertEqual(Stats.Period.week.toUnlock(done: 20, since: 8), 0)
        XCTAssertEqual(Stats.Period.month.toUnlock(done: 0, since: nil), 32)
    }

    func testWhereASummaryStands() {
        func standing(_ known: SummaryBook.Known, done: Int? = 8, left: Int? = 50_000) -> SummaryStanding {
            SummaryStanding(known, .week, done: done, left: left)
        }
        let none = SummaryBook.Known(state: SummaryState(current: nil, since: nil, total: 0))
        // Nothing is offered, nor said to be missing, before the server's word and the page's tasks are both here.
        XCTAssertNil(standing(.init()).toGo)
        XCTAssertNil(standing(none, done: nil).toGo)
        XCTAssertFalse(standing(none, done: nil).can)
        XCTAssertEqual(standing(none, done: 5).toGo, 3)
        XCTAssertFalse(standing(none, done: 5).can)
        XCTAssertTrue(standing(none).can)
        // Today's tokens: not enough of them left, or not known yet.
        XCTAssertTrue(standing(none, left: 2999).spent)
        XCTAssertFalse(standing(none, left: 2999).can)
        XCTAssertTrue(standing(none, left: 3000).can)
        XCTAssertTrue(standing(none, left: nil).can)

        func problem(_ problem: SummaryProblem, done: Int = 8, writing: Bool = false) -> SummaryStanding {
            standing(.init(state: none.state, writing: writing, problem: problem), done: done)
        }
        XCTAssertEqual(problem(.failed(.busy)).trouble, "Claude is busy right now. Try again in a moment.")
        XCTAssertTrue(problem(.failed(.busy)).can)
        XCTAssertNil(problem(.failed(.busy), writing: true).trouble)
        XCTAssertNil(problem(.failed(.limit)).trouble)
        XCTAssertTrue(problem(.failed(.limit)).spent)
        XCTAssertEqual(problem(.unread).trouble, "The summary didn’t load. Check your connection.")
        // The server's own count is said only where the page doesn't say it already.
        XCTAssertEqual(problem(.locked(toGo: 2)).trouble, "Unlocks after 2 more tasks done")
        XCTAssertNil(problem(.locked(toGo: 2), done: 7).trouble)
    }

    func testWhatThePanelSays() {
        XCTAssertEqual(AnalyticsWords.lead(current: true), "How it’s going, in a few lines from Claude.")
        XCTAssertEqual(AnalyticsWords.lead(current: false), "How it went, in a few lines from Claude.")
        XCTAssertEqual(AnalyticsWords.unlocks(after: 1), "Unlocks after 1 more task done")
        XCTAssertEqual(AnalyticsWords.another(after: 7), "A new one after 7 more tasks done")
        XCTAssertEqual(AnalyticsWords.none(deleted: true), "Its summary was deleted.")
        XCTAssertEqual(AnalyticsWords.none(deleted: false), "Too few tasks done for a summary.")
        XCTAssertEqual(AnalyticsWords.next(saved()), "Next week:")
        XCTAssertEqual([SummaryMark.none, .written, .writing].map(AnalyticsWords.summary),
                       ["AI summary", "AI summary: one is written for this period", "AI summary: Claude is writing it"])
    }

    func testWhenAndWhatASummaryIsAbout() {
        let evening = saved(createdAt: TaskItem.timestamp(today.date().addingTimeInterval(21 * 3600 + 5 * 60)))
        // The time is written as the device writes it.
        let (us, de) = (Locale(identifier: "en_US"), Locale(identifier: "de_DE"))
        XCTAssertEqual(AnalyticsWords.written(evening, today: today, locale: us), "Written today at 9:05\u{202F}PM")
        XCTAssertEqual(AnalyticsWords.written(evening, today: today.adding(days: 1), locale: us), "Written Dec 7, 9:05\u{202F}PM")
        XCTAssertEqual(AnalyticsWords.written(evening, today: DayKey("2027-01-02")!, locale: us), "Written Dec 7, 2026, 9:05\u{202F}PM")
        XCTAssertEqual(AnalyticsWords.written(evening, today: today, locale: de), "Written today at 21:05")
        XCTAssertEqual(AnalyticsWords.about(saved(), today: today), "Dec 7 – 13")
        XCTAssertEqual(AnalyticsWords.about(saved(period: "month", start: "2026-11-01", end: "2026-11-30"), today: today), "November 2026")
        XCTAssertEqual(AnalyticsWords.about(saved(period: "year", start: "2025-01-01", end: "2025-12-31"), today: today), "2025")
        // (One written for a day, back when the web had them.)
        XCTAssertEqual(AnalyticsWords.about(saved(period: "day", start: "2025-11-03", end: "2025-11-03"), today: today), "Nov 3, 2025")
    }

    // MARK: Its sidebar

    func testTheSidebarIsAsWideAsThereIsRoomFor() {
        // Beside the page, which keeps 660 points to itself; over it, up to three fifths.
        let cases: [(area: CGFloat, beside: Bool, widest: CGFloat)] = [
            (1376, true, 600), (1128, true, 468), (980, true, 320), (979, false, 587), (834, false, 500), (520, false, 320),
        ]
        for c in cases {
            XCTAssertEqual(SummaryWidth.beside(c.area), c.beside, "\(c.area)")
            XCTAssertEqual(SummaryWidth.fit(900, in: c.area), c.widest, "\(c.area)")
            XCTAssertEqual(SummaryWidth.fit(100, in: c.area), 320, "\(c.area)")
        }
        XCTAssertEqual(SummaryWidth.fit(412.4, in: 1376), 412)
    }

    // MARK: The book

    /// Stepped past quickly, a period's summary is read to the end all the same: nobody is told that it didn't load.
    func testAPeriodSteppedPastIsStillRead() async {
        let backend = DemoBackend(today: today, seed: false, latency: .milliseconds(20))
        let book = SummaryBook()
        let reading = Task { await book.read(backend, account: "a", [(.week, today)]) }
        await Task.yield()
        reading.cancel()
        await reading.value
        XCTAssertNil(book[week].problem)
        XCTAssertNotNil(book[week].state)
    }

    func testTheBookReadsWhatTheServerKeeps() async throws {
        let (backend, input) = try await server(done: 8)
        let book = SummaryBook()
        XCTAssertNil(book[week].state)
        await book.read(backend, account: "a", [(.week, today), (.month, today.startOfMonth), (.week, today)])
        XCTAssertEqual(book[week].state, SummaryState(current: nil, since: nil, total: 0))
        XCTAssertEqual(book[month].state?.total, 0)
        XCTAssertEqual(book.mark(week), .none)

        // One is written elsewhere: heard of only when asked again, a minute on or on purpose.
        let answer = try await backend.summarize(input(.week))
        await book.read(backend, account: "a", [(.week, today)])
        XCTAssertNil(book[week].state?.current)
        await book.read(backend, account: "a", [(.week, today)], again: true)
        XCTAssertEqual(book[week].state?.current, answer.saved)
        XCTAssertEqual(book.mark(week), .written)
    }

    func testTheBookSaysWhatItCouldNotRead() async throws {
        let (backend, _) = try await server(done: 8)
        await backend.setOffline(true)
        let book = SummaryBook()
        await book.read(backend, account: "a", [(.week, today)])
        XCTAssertEqual(book[week].problem, .unread)
        // Back online, it asks again at once.
        await backend.setOffline(false)
        await book.read(backend, account: "a", [(.week, today)])
        XCTAssertNil(book[week].problem)
        XCTAssertNotNil(book[week].state)
        // What is known already stays, whatever happens to the next question.
        await backend.setOffline(true)
        await book.read(backend, account: "a", [(.week, today)], again: true)
        XCTAssertNil(book[week].problem)
        XCTAssertNotNil(book[week].state)
    }

    func testTheBookWritesASummary() async throws {
        let (backend, input) = try await server(done: 32)
        let (book, offer) = (SummaryBook(), AIOffer())
        await book.read(backend, account: "a", [(.week, today), (.month, today.startOfMonth)])
        try await book.write(backend, account: "a", input(.week), offer: offer)
        let known = book[week]
        XCTAssertFalse(known.writing)
        XCTAssertNil(known.problem)
        XCTAssertEqual(known.state?.since, 32)
        XCTAssertEqual(known.state?.total, 1)
        XCTAssertNotNil(known.fresh)
        XCTAssertEqual(known.fresh, known.state?.current?.id)
        // The history is offered from the other periods too.
        XCTAssertEqual(book[month].state?.total, 1)
        // It has been seen arriving once its period leaves the screen.
        book.leave(week)
        XCTAssertNil(book[week].fresh)
        XCTAssertNotNil(book[week].state?.current)
    }

    /// The server counts the tasks itself: too few there, the panel says how many more, and reads its count again.
    func testTheServersCountHasTheLastWord() async throws {
        let (backend, input) = try await server(done: 8)
        let (book, offer) = (SummaryBook(), AIOffer())
        await book.read(backend, account: "a", [(.week, today)])
        _ = try await backend.summarize(input(.week))
        try await book.write(backend, account: "a", input(.week), offer: offer)
        XCTAssertEqual(book[week].problem, .locked(toGo: 8))
        XCTAssertEqual(book[week].state?.since, 8)
        XCTAssertFalse(book[week].writing)
        // Another period on screen: what went wrong here isn't said again.
        book.leave(week)
        XCTAssertNil(book[week].problem)
    }

    func testASummaryThatDoesNotCome() async throws {
        let (backend, input) = try await server(done: 8)
        let (book, offer) = (SummaryBook(), AIOffer())
        await backend.setOffline(true)
        try await book.write(backend, account: "a", input(.week), offer: offer)
        XCTAssertEqual(book[week].problem, .failed(.offline))
        XCTAssertEqual(book.mark(week), .none)
    }

    /// A summary deleted in the history: its period shows none, the count it was written at stays, and every period of the
    /// account counts one fewer (another account's stay as they were).
    func testTheBookForgetsADeletedSummary() async throws {
        let (backend, input) = try await server(done: 32)
        let (book, offer) = (SummaryBook(), AIOffer())
        for account in ["a", "b"] { await book.read(backend, account: account, [(.week, today), (.month, today.startOfMonth)]) }
        try await book.write(backend, account: "a", input(.week), offer: offer)
        let saved = try XCTUnwrap(book[week].state?.current)
        try await backend.deleteSummary(id: saved.id)
        await book.forget(backend, account: "a", saved)
        XCTAssertEqual(book[week].state, SummaryState(current: nil, since: 32, total: 0))
        XCTAssertEqual(book[month].state?.total, 0)
        XCTAssertEqual(book["b:week:2026-12-07"].state, SummaryState(current: nil, since: nil, total: 0))
    }

    /// Of a period's two summaries the later one is deleted: the earlier one is shown again, as the server keeps it.
    func testTheSummaryBeforeADeletedOneIsShownAgain() async throws {
        let (backend, input) = try await server(done: 8)
        let (book, offer) = (SummaryBook(), AIOffer())
        try await book.write(backend, account: "a", input(.week), offer: offer)
        let first = try XCTUnwrap(book[week].state?.current)
        for i in 0..<8 { try await backend.createTask(done("More \(i)"), stepId: nil) }
        try await book.write(backend, account: "a", input(.week), offer: offer)
        let second = try XCTUnwrap(book[week].state?.current)
        XCTAssertNotEqual(first.id, second.id)
        try await backend.deleteSummary(id: second.id)
        await book.forget(backend, account: "a", second)
        XCTAssertEqual(book[week].state, SummaryState(current: first, since: 16, total: 1))
    }

    /// Signing out or deleting the account leaves no summary in memory.
    func testTheBookForgetsEverythingWhenTheAccountGoes() async throws {
        let (backend, _) = try await server(done: 8)
        let book = SummaryBook()
        await book.read(backend, account: "a", [(.week, today)])
        book.reset()
        XCTAssertEqual(book[week], SummaryBook.Known())
    }

    // MARK: The demo's server

    /// The demo answers as the server does: a week's summary waits for 8 tasks done, is kept for the week, and the next one
    /// waits for 8 more.
    func testTheDemoKeepsAWeeksSummaryAndWaitsForMore() async throws {
        let (early, short) = try await server(done: 5)
        do {
            _ = try await early.summarize(short(.week))
            XCTFail("A week with 5 done isn’t ready")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 5, need: 8))
        }

        let (backend, input) = try await server(done: 8)
        let written = try await backend.summarize(input(.week))
        let saved = try XCTUnwrap(written.saved)
        XCTAssertEqual(saved.done, 8)
        XCTAssertEqual([saved.start, saved.end], [today, today.adding(days: 6)])
        do {
            _ = try await backend.summarize(input(.week))
            XCTFail("The next summary waits for 8 more")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 8, need: 16))
        }
        let states = try await backend.summaryStates(["week:2026-12-07", "month:2026-12-01"])
        XCTAssertEqual(states["week:2026-12-07"], SummaryState(current: saved, since: 8, total: 1))
        XCTAssertEqual(states["month:2026-12-01"], SummaryState(current: nil, since: nil, total: 1))
    }

    /// Every summary, newest first; one deleted leaves its period without a summary while its next one still waits, and
    /// deleting it twice is quiet.
    func testTheDemoKeepsTheHistory() async throws {
        let (backend, input) = try await server(done: 32)
        let first = try await backend.summarize(input(.week)).saved
        let second = try await backend.summarize(input(.month)).saved
        let (week, month) = (try XCTUnwrap(first), try XCTUnwrap(second))
        let all = try await backend.summaries()
        XCTAssertEqual(all.map(\.id), [month.id, week.id])

        try await backend.deleteSummary(id: week.id)
        try await backend.deleteSummary(id: week.id)
        let left = try await backend.summaries()
        XCTAssertEqual(left.map(\.id), [month.id])
        let state = try await backend.summaryState(period: .week, start: today)
        XCTAssertEqual(state, SummaryState(current: nil, since: 32, total: 1))
    }
}
