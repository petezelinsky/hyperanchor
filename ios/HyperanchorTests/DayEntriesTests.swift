import XCTest
@testable import Hyperanchor

/// The Day list's rows, as the web's DayView lays them out: what shows, in what order, with which words.
@MainActor
final class DayEntriesTests: XCTestCase {
    let today = DayKey("2026-11-13")!

    private func task(_ title: String, _ date: DayKey, done: Bool = false, minute: Int = 0, position: Double? = nil) -> TaskItem {
        let stamp = TaskItem.timestamp(date.date().addingTimeInterval(Double(8 * 3600 + minute * 60)))
        return TaskItem(id: title, date: date, title: title, notes: "", done: done, position: position, createdAt: stamp, updatedAt: stamp)
    }

    private func ids(_ rows: [DayEntry]) -> [String] { rows.map(\.id) }

    private func words(_ rows: [DayEntry]) -> String? {
        for row in rows { if case .cleared(let words) = row.kind { return words } }
        return nil
    }

    func testTodayListsWhatsLeftThenEarlierDaysThenDone() {
        let stored = [task("a", today, minute: 1), task("b", today, done: true, minute: 2), task("c", today, minute: 3)]
        let earlier = [task("old", today.adding(days: -2))]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored, carried: earlier))
        XCTAssertEqual(ids(rows), ["new", "a", "c", "fold.earlier", "fold.done", "b"])
    }

    func testAFoldedDoneHidesItsTasksAndOpenEarlierDaysShowTheirs() {
        let stored = [task("a", today, done: true)]
        let earlier = (1...3).map { task("old\($0)", today.adding(days: -$0)) }
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored, carried: earlier, earlierOpen: true, doneOpen: false))
        XCTAssertEqual(ids(rows), ["new", "cleared", "fold.earlier", "old1", "old2", "old3", "fold.done"])
        XCTAssertEqual(words(rows), "All done for today.")
    }

    func testEarlierDaysShowADozenThenOfferMore() {
        let earlier = (1...15).map { task("old\($0)", today.adding(days: -$0)) }
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [], carried: earlier, earlierOpen: true))
        let lines = rows.filter { $0.from != nil }
        XCTAssertEqual(lines.count, 12)
        guard case .more(let n) = rows.last?.kind else { return XCTFail("no Show more") }
        XCTAssertEqual(n, 3)
        // The fold's space goes under "Show more", not the last card; with nothing more, under the last card.
        XCTAssertFalse(lines.last!.foot)
        let few = DayEntry.rows(.init(day: today, today: today, stored: [], carried: Array(earlier.prefix(3)), earlierOpen: true))
        XCTAssertEqual(few.filter(\.foot).map(\.id), ["old3"])
    }

    func testEarlierDaysAreMostRecentFirstAndInTheOrderAddedWithinADay() {
        let d1 = today.adding(days: -1), d3 = today.adding(days: -3)
        let open = [task("x3", d3, minute: 5), task("y1", d1, minute: 9), task("z1", d1, minute: 2)]
        let ticked = [task("t3", d3, done: true, minute: 1)]
        XCTAssertEqual(DayEntry.earlier(open: open, going: ticked).map(\.id), ["z1", "y1", "t3", "x3"])
        // One ticked and opened again while it was still there stands there once.
        XCTAssertEqual(DayEntry.earlier(open: open, going: [open[1]]).map(\.id), ["z1", "y1", "x3"])
    }

    func testATaskFromAnEarlierDaySaysWhichOneAndStaysWhereItIs() {
        let earlier = [task("a", today.adding(days: -1)), task("b", today.adding(days: -2)), task("c", DayKey("2025-10-20")!)]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [task("own", today)], carried: earlier, earlierOpen: true))
        XCTAssertEqual(rows.compactMap(\.from), ["Yesterday", "Wed, Nov 11", "Mon, Oct 20, 2025"])
        // It is among the tasks the arrows go through, and has no place to trade among today's.
        XCTAssertEqual(rows.compactMap(\.visibleTaskID), ["own", "a", "b", "c"])
        XCTAssertFalse(rows.contains(where: \.moves))
    }

    func testOnlyTodayShowsEarlierDays() {
        let earlier = [task("old", today.adding(days: -2))]
        let tomorrow = DayEntry.rows(.init(day: today.adding(days: 1), today: today, stored: [], carried: earlier))
        XCTAssertFalse(ids(tomorrow).contains("fold.earlier"))
    }

    func testAPastDaySaysWhatWasLeftOpen() {
        let yesterday = today.adding(days: -1)
        let stored = [task("a", yesterday), task("b", yesterday, done: true)]
        let rows = DayEntry.rows(.init(day: yesterday, today: today, stored: stored))
        guard case .leftOpen(let open) = rows.first?.kind else { return XCTFail("no notice") }
        XCTAssertEqual(open.map(\.id), ["a"])
        // They are brought along in the day's own order, without those already on their way.
        let ordered = [task("x", yesterday, position: 3), task("y", yesterday, position: 1), task("z", yesterday, position: 2)]
        let again = DayEntry.rows(.init(day: yesterday, today: today, stored: ordered, leaving: [task("gone", yesterday, position: 0)]))
        guard case .leftOpen(let inOrder) = again.first?.kind else { return XCTFail("no notice") }
        XCTAssertEqual(inOrder.map(\.id), ["y", "z", "x"])
    }

    func testOneQuietSentenceWhereNothingIsLeft() {
        let monday = DayKey("2026-11-16")!
        XCTAssertEqual(words(DayEntry.rows(.init(day: today, today: today, stored: []))), "Nothing planned for today.")
        // With tasks from earlier days under it, today isn't empty: only its own list is.
        let old = [task("old", today.adding(days: -2))]
        XCTAssertEqual(words(DayEntry.rows(.init(day: today, today: today, stored: [], carried: old))), "Nothing planned yet.")
        XCTAssertEqual(words(DayEntry.rows(.init(day: today.adding(days: 1), today: today, stored: []))), "Nothing planned for tomorrow yet.")
        XCTAssertEqual(words(DayEntry.rows(.init(day: monday, today: today, stored: []))), "Nothing planned for Monday yet.")
        XCTAssertEqual(words(DayEntry.rows(.init(day: today.adding(days: -1), today: today, stored: []))), "Nothing was planned on this day.")
        let done = [task("a", monday, done: true)]
        XCTAssertEqual(words(DayEntry.rows(.init(day: monday, today: today, stored: done))), "Everything on this day is done.")
        // While a new task is being written, the sentence steps aside.
        XCTAssertNil(words(DayEntry.rows(.init(day: today, today: today, stored: [], composing: true))))
    }

    /// Only a day that has been read is called empty, or done: one on its way says nothing, and without a connection why.
    func testADayNotReadYetIsNotCalledEmpty() {
        XCTAssertNil(words(DayEntry.rows(.init(day: today, today: today, stored: [], read: false))))
        XCTAssertNil(words(DayEntry.rows(.init(day: today, today: today, stored: [task("a", today, done: true)], read: false))))
        XCTAssertEqual(words(DayEntry.rows(.init(day: today, today: today, stored: [], read: false, offline: true))),
                       "You’re offline. Your tasks will show up when you’re back.")
        XCTAssertEqual(words(DayEntry.rows(.init(day: today, today: today, stored: [], offline: true))), "Nothing planned for today.")
    }

    func testATickedTaskStaysWithWhatsLeftWhileItsTickPlays() {
        let stored = [task("a", today, done: true, minute: 1), task("b", today, minute: 2)]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored, settling: ["a"]))
        XCTAssertEqual(ids(rows), ["new", "a", "b"])
        // It can't be moved up or down meanwhile; the others can.
        guard case .task(_, let order) = rows[1].kind, case .task(_, let other) = rows[2].kind else { return XCTFail("rows") }
        XCTAssertNil(order)
        XCTAssertEqual(other?.up, false)
        XCTAssertEqual(other?.down, false)
    }

    func testMoveUpAndDownFollowTheDaysOrder() {
        let stored = [task("a", today, position: 1), task("b", today, position: 2), task("c", today, position: 3)]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored))
        let orders = rows.compactMap { row -> DayEntry.Order? in if case .task(_, let o) = row.kind { o } else { nil } }
        XCTAssertEqual(orders.map(\.up), [false, true, true])
        XCTAssertEqual(orders.map(\.down), [true, true, false])
    }

    // MARK: Just said (Speak)

    func testWhatWasJustSaidLeadsInTheOrderItWasSaid() {
        let stored = [task("said", today, position: 1), task("again", today, position: 2), task("old", today, position: 3)]
        let guest = task("later", today.adding(days: 3))
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored, said: ["said", "later", "again"], guests: [guest], newTaskRow: false))
        XCTAssertEqual(ids(rows), ["said", "later", "again", "old"])
        // The day's own order is what Move up and Move down go by.
        let orders = rows.compactMap { row -> DayEntry.Order? in if case .task(_, let o) = row.kind { o } else { nil } }
        XCTAssertEqual(orders.map(\.up), [false, true, true])
        // While more of it is coming, nobody is told that nothing is planned.
        XCTAssertEqual(ids(DayEntry.rows(.init(day: today, today: today, stored: [], talking: true, newTaskRow: false))), [])
        XCTAssertEqual(ids(DayEntry.rows(.init(day: today, today: today, stored: [], newTaskRow: false))), ["cleared"])
    }

    func testWhatIsMovedByHandMeanwhileStandsWhereItWasPut() {
        let guest = task("later", today.adding(days: 1))
        let order = { (stored: [TaskItem], ids: [String]) in
            DayEntry.said(ids, own: TaskSorting.inOrder(stored), guests: [guest]).map(\.id)
        }
        let old = task("old", today, position: 3)
        // Two of them changed places: the one for another day keeps its own.
        XCTAssertEqual(order([task("a", today, position: 2), task("b", today, position: 1), old], ["a", "later", "b"]), ["b", "later", "a"])
        // One put under a task that wasn't said stays there.
        XCTAssertEqual(order([task("a", today, position: 1), task("b", today, position: 4), old], ["a", "later", "b"]), ["a", "later"])
        // Ticked or gone, it leaves its place to the others.
        XCTAssertEqual(order([task("b", today, position: 2), old], ["a", "later", "b"]), ["later", "b"])
    }

    func testAGuestThatIsTickedStandsAmongWhatIsDone() {
        let guest = task("later", today.adding(days: 1), done: true)
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [task("a", today)], said: ["later"], guests: [guest], newTaskRow: false))
        XCTAssertEqual(ids(rows), ["a", "fold.done", "later"])
    }

    func testAGuestCanBePutAmongTheDaysOwnTasks() {
        let tomorrow = today.adding(days: 1)
        let guests = [task("later", tomorrow), task("ticked", tomorrow, done: true)]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [task("a", today)], said: ["later", "ticked"], guests: guests, newTaskRow: false))
        // The day's only task has nothing to trade places with. One for another day can be held and put beside it, until
        // it is ticked.
        XCTAssertEqual(rows.filter(\.moves).map(\.id), ["later"])
    }

    func testAGuestsDayIsSaidAsShortAsItCanBe() {
        XCTAssertEqual(DayEntry.words(for: today.adding(days: 1), today: today), "Tomorrow")
        XCTAssertEqual(DayEntry.words(for: today.adding(days: -1), today: today), "Yesterday")
        XCTAssertEqual(DayEntry.words(for: today.adding(days: 3), today: today), "Monday")
        XCTAssertEqual(DayEntry.words(for: today.adding(days: 7), today: today), "Nov 20")
    }

    // MARK: Suggested

    private func step(_ id: String, goal: String, _ day: DayKey, minutes: Int = 30) -> GoalStep {
        GoalStep(id: id, goalId: goal, title: "Step \(id)", day: day, minutes: minutes, state: .new)
    }

    func testWhatIsSuggestedComesBetweenWhatsLeftAndTheEarlierDays() {
        let stored = [task("a", today, minute: 1), task("b", today, done: true, minute: 2)]
        let earlier = [task("old", today.adding(days: -2))]
        let offers: [DayOffer] = [.step(step("s1", goal: "g", today)), .habit(Habit(key: "run", title: "Run")), .habit(Habit(key: "read", title: "Read"))]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored, offers: offers, carried: earlier))
        XCTAssertEqual(ids(rows), ["new", "a", "fold.suggested", "offer.s1", "offer.habit:run", "offer.habit:read", "fold.earlier", "fold.done", "b"])
        guard case .fold(.suggested(let label), let count, true) = rows[2].kind else { return XCTFail("no fold") }
        XCTAssertEqual(label, "Suggested for today")
        XCTAssertEqual(count, 3)
        // The lines share one outline: each knows whether it is the first and the last of it.
        let places = rows.compactMap { row -> GroupOutline.Place? in if case .offer(_, let place) = row.kind { place } else { nil } }
        XCTAssertEqual(places.map(\.first), [true, false, false])
        XCTAssertEqual(places.map(\.last), [false, false, true])
        // Folded, only its line shows (with how many there are); with nothing to offer there is no fold at all.
        let folded = DayEntry.rows(.init(day: today, today: today, stored: stored, offers: offers, offersOpen: false, carried: earlier))
        XCTAssertEqual(ids(folded), ["new", "a", "fold.suggested", "fold.earlier", "fold.done", "b"])
        XCTAssertFalse(ids(DayEntry.rows(.init(day: today, today: today, stored: stored))).contains("fold.suggested"))
    }

    func testTheSuggestionsNameTheDayAndFollowTheSentenceWhereNothingIsLeft() {
        func label(_ day: DayKey) -> String? {
            let rows = DayEntry.rows(.init(day: day, today: today, stored: [], newTaskRow: false, offers: [.habit(Habit(key: "run", title: "Run"))]))
            XCTAssertEqual(ids(rows), ["cleared", "fold.suggested", "offer.habit:run"])
            guard case .fold(let fold, _, _) = rows[1].kind else { return nil }
            return fold.label
        }
        XCTAssertEqual(label(today.adding(days: 1)), "Suggested for tomorrow")
        XCTAssertEqual(label(today.adding(days: 3)), "Suggested for this day")
    }

    func testTodayOffersOneStepAGoalAndAnotherDayItsOwn() {
        let planned = Goal(id: "g", title: "Half-marathon in April", ai: true)
        let manual = Goal(id: "m", title: "Portfolio site", ai: false)
        let reached = Goal(id: "r", title: "Read 12 books", ai: true, reachedAt: "2026-11-01T10:00:00.000Z")
        let tomorrow = today.adding(days: 1)
        let all = [step("past", goal: "g", today.adding(days: -1)), step("now", goal: "g", today), step("next", goal: "g", tomorrow),
                   step("mine", goal: "m", today), step("done", goal: "r", today), step("gone", goal: "x", today)]
        let goals = [planned, manual, reached]
        // Today: one step for each open goal with "Plan with AI" on, today's own first.
        XCTAssertEqual(DayEntry.steps(all, of: goals, on: today, today: today, offered: true).map(\.id), ["now"])
        // With none for today, the latest from the days gone by (it's today's now); with none of those, the nearest ahead.
        let older = [step("p2", goal: "g", today.adding(days: -2)), step("p1", goal: "g", today.adding(days: -1)), step("n", goal: "g", tomorrow)]
        XCTAssertEqual(DayEntry.steps(older, of: goals, on: today, today: today, offered: true).map(\.id), ["p1"])
        let ahead = [step("n2", goal: "g", today.adding(days: 2)), step("n1", goal: "g", tomorrow)]
        XCTAssertEqual(DayEntry.steps(ahead, of: goals, on: today, today: today, offered: true).map(\.id), ["n1"])
        // A goal whose step was added or waved away today rests until tomorrow.
        XCTAssertEqual(DayEntry.steps(all, of: goals, on: today, today: today, offered: true, rested: ["g"]).map(\.id), [])
        // Another day: its own; a day gone by, none.
        XCTAssertEqual(DayEntry.steps(all, of: goals, on: tomorrow, today: today, offered: true, rested: ["g"]).map(\.id), ["next"])
        XCTAssertEqual(DayEntry.steps(all, of: goals, on: today.adding(days: -1), today: today, offered: true).map(\.id), [])
        // Where the server doesn't offer the AI, nothing.
        XCTAssertEqual(DayEntry.steps(all, of: goals, on: today, today: today, offered: false).map(\.id), [])
    }

    func testOnIPhoneNewTasksAreWrittenAtTheBottomSoTheListHasNoNewTaskRow() {
        let rows = DayEntry.rows(.init(day: today, today: today, stored: [task("a", today)], newTaskRow: false))
        XCTAssertEqual(ids(rows), ["a"])
        XCTAssertEqual(words(DayEntry.rows(.init(day: today, today: today, stored: [], newTaskRow: false))), "Nothing planned for today.")
    }

    // MARK: Under Month's numbers

    func testUnderTheMonthADayHasOnlyItsOwnTasks() {
        let yesterday = today.adding(days: -1)
        let stored = [task("a", yesterday, minute: 1), task("b", yesterday, done: true, minute: 2)]
        let rows = { (day: DayKey, stored: [TaskItem]) in
            DayEntry.rows(.init(day: day, today: self.today, stored: stored, newTaskRow: false, landing: false, inMonth: true))
        }
        // No line about what was left open: the day's own page has it.
        XCTAssertEqual(ids(rows(yesterday, stored)), ["a", LandingRoom.id, "fold.done", "b"])
        for day in [yesterday, today, today.adding(days: 1)] { XCTAssertEqual(words(rows(day, [])), "Nothing planned.") }
        XCTAssertEqual(words(rows(today, [task("b", today, done: true)])), "All done for today.")
    }

    // MARK: Dragging

    private func dragging(_ titles: [String]) -> (store: TaskStore, actions: TaskActions, rows: () -> [DayEntry]) {
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        for title in titles { store.create(title: title, date: today) }
        let day = today
        return (store, TaskActions(store: store, toaster: Toaster(), today: day), {
            DayEntry.rows(.init(day: day, today: day, stored: store.tasks(on: day), newTaskRow: false))
        })
    }

    func testATaskLetGoAmongTheOpenOnesTakesThatPlace() {
        let (store, actions, rows) = dragging(["A", "B", "C"])
        let drag = DayDrag()
        drag.place(0, before: 2, in: rows(), on: today, actions, now: rows)
        XCTAssertEqual(store.openInOrder(on: today).map(\.title), ["B", "A", "C"])
        XCTAssertEqual(ids(drag.shown(rows())), ids(rows()), "the row lies where the list set it down")
        XCTAssertEqual(store.undoCount, 1)
        // Let go where it was picked up, nothing has happened.
        drag.place(1, before: 1, in: rows(), on: today, actions, now: rows)
        drag.place(1, before: 2, in: rows(), on: today, actions, now: rows)
        XCTAssertEqual(store.undoCount, 1)
    }

    func testATaskLetGoBelowTheOpenOnesGoesToTheirEnd() {
        let (store, actions, rows) = dragging(["A", "B", "Ticked"])
        store.toggle(store.openInOrder(on: today)[2].id)
        let a = store.openInOrder(on: today)[0].id
        XCTAssertEqual(rows().count, 4)
        let drag = DayDrag()
        drag.place(0, before: 4, in: rows(), on: today, actions, now: rows)
        XCTAssertEqual(store.openInOrder(on: today).map(\.title), ["B", "A"])
        // The list set its row down under "Done": it lies there a moment, then goes to its place.
        XCTAssertEqual(drag.shown(rows()).last?.id, a)
        XCTAssertEqual(rows()[1].id, a)
    }

    func testOnIPhoneAPlaceIsKeptForTheNextTaskAfterTheOpenOnes() {
        let stored = [task("a", today), task("b", today, done: true)]
        XCTAssertEqual(ids(DayEntry.rows(.init(day: today, today: today, stored: stored, newTaskRow: false, landing: false))),
                       ["a", LandingRoom.id, "fold.done", "b"])
        XCTAssertEqual(ids(DayEntry.rows(.init(day: today, today: today, stored: [], newTaskRow: false, landing: true))),
                       ["cleared", LandingRoom.id])
    }

    func testATaskOnItsWayElsewhereStaysWhereItWasForAMoment() {
        let stored = [task("a", today, position: 1), task("c", today, position: 3)]
        let leaving = [task("b", today, position: 2)]
        let rows = DayEntry.rows(.init(day: today, today: today, stored: stored, leaving: leaving))
        XCTAssertEqual(ids(rows), ["new", "a", "b", "c"])
    }
}
