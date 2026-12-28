import XCTest
@testable import Hyperanchor

/// What repeats: with no end, once a month, and as it is said in words.
@MainActor
final class RepeatTests: XCTestCase {
    /// A Friday.
    private let today = DayKey("2026-12-25")!

    private func makeStore() async -> TaskStore {
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        await store.learn(today.adding(days: -60)...today.adding(days: 500))
        return store
    }

    private func dates(_ store: TaskStore, _ title: String, done: Bool? = nil) -> [DayKey] {
        store.tasks.values.filter { $0.title == title && (done == nil || $0.done == done) }.map(\.date).sorted()
    }

    // MARK: Its days

    func testADayOfTheMonth() {
        let first = Weekdays.monthly(1), last = Weekdays.monthly(31)
        XCTAssertEqual(first.monthDay, 1)
        XCTAssertNil(Weekdays.every.monthDay)
        XCTAssertFalse(Weekdays.monthly(28).on(2), "its bits are no days of the week")
        XCTAssertEqual(Run.dates(from: today, count: 3, on: first).map(\.description), ["2027-01-01", "2027-02-01", "2027-03-01"])
        XCTAssertEqual(Run.dates(from: today, count: 4, on: last).map(\.description), ["2026-12-31", "2027-01-31", "2027-02-28", "2027-03-31"],
                       "a shorter month has it on its last day")
    }

    func testTheIdSaysItAll() {
        let run = Run.Mark.newRun()
        for days in [Weekdays.every, .working, .day(1), .monthly(15), .monthly(31)] {
            for endless in [true, false] {
                let id = Run.Mark.id(run: run, index: 7, days: days, endless: endless), mark = Run.Mark(id)
                XCTAssertNotNil(UUID(uuidString: id))
                XCTAssertEqual(mark?.run, run)
                XCTAssertEqual(mark?.index, 7)
                XCTAssertEqual(mark?.days, days)
                XCTAssertEqual(mark?.endless, endless)
            }
        }
        XCTAssertNil(Run.Mark(TaskItem.newID()))
    }

    // MARK: With no end

    func testATaskThatRepeatsHasItsNextDaysLaidOut() async {
        let store = await makeStore(), task = store.create(title: "Plants", date: today)
        let notice = store.spread(task.id, count: Run.always, on: .day(5), today: today)
        XCTAssertEqual(dates(store, "Plants").prefix(3).map(\.description), ["2026-12-25", "2027-01-01", "2027-01-08"])
        XCTAssertEqual(dates(store, "Plants").count, Run.ahead(on: .day(5)))
        XCTAssertTrue(Run.places(in: store.tasks.values).isEmpty, "it isn't counted: there is no last one")
        // Undo: the one task is back.
        XCTAssertTrue(store.undo(notice!.undo!))
        XCTAssertEqual(dates(store, "Plants"), [today])
        XCTAssertNil(Run.Mark(store.tasks.values.first { $0.title == "Plants" }!.id))
    }

    func testMoreOfItFollowsAsItsDaysGoBy() async {
        let store = await makeStore(), task = store.create(title: "Teeth", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        let laid = Run.ahead(on: .every)
        XCTAssertEqual(dates(store, "Teeth").count, laid)
        // Three weeks on, each day ticked.
        let later = today.adding(days: 21)
        for task in store.tasks.values where task.title == "Teeth" && task.date < later { store.setDone(task.id, true) }
        store.settleRuns(today: later)
        let open = dates(store, "Teeth", done: false)
        XCTAssertEqual(open.count, laid, "as many are ahead again")
        XCTAssertEqual(open.first, later)
        XCTAssertEqual(open.last, later.adding(days: laid - 1), "with no day left out or doubled")
        XCTAssertEqual(Set(open).count, open.count)
        // Looked at again, nothing is added twice.
        store.settleRuns(today: later)
        XCTAssertEqual(dates(store, "Teeth", done: false), open)
    }

    func testNothingIsLaidOutWhileTheDaysAheadAreNotKnown() async {
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        let task = store.create(title: "Teeth", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        let later = today.adding(days: 21), before = store.tasks.count
        for task in store.tasks.values where task.date < later { store.setDone(task.id, true) }
        store.settleRuns(today: later)
        XCTAssertEqual(store.tasks.count, before)
    }

    func testOneThatWasGivenUpStaysGone() async {
        let store = await makeStore(), task = store.create(title: "Teeth", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        store.setDone(store.tasks(on: today).first { $0.title == "Teeth" }!.id, true)
        store.giveUp(store.run(of: store.tasks(on: today.adding(days: 1)).first { $0.title == "Teeth" }!)!)
        store.settleRuns(today: today.adding(days: 40))
        XCTAssertEqual(dates(store, "Teeth"), [today])
    }

    // MARK: Missed

    func testADayMissedOfADailyOneIsNoDebt() async {
        let store = await makeStore(), task = store.create(title: "Teeth", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        let later = today.adding(days: 3)
        XCTAssertTrue(store.openBefore(later).isEmpty)
        store.settleRuns(today: later)
        XCTAssertEqual(dates(store, "Teeth", done: false).first, later)
        XCTAssertTrue(store.openBefore(later).isEmpty)
    }

    func testTheRentWaitsUntilTheNextOneIsThere() async {
        let store = await makeStore(), task = store.create(title: "Rent", date: today)
        _ = store.spread(task.id, count: Run.always, on: .monthly(1), today: today)
        let first = DayKey("2027-01-01")!, third = first.adding(days: 2)
        store.settleRuns(today: third)
        XCTAssertEqual(store.openBefore(third).map(\.title), ["Rent"], "missed on the 1st, it waits among the earlier days")
        XCTAssertEqual(store.openBefore(third).first?.date, first)
        let next = DayKey("2027-02-01")!
        store.settleRuns(today: next)
        XCTAssertTrue(store.openBefore(next).isEmpty, "the next one has taken its place")
        XCTAssertEqual(dates(store, "Rent", done: false).first, next)
    }

    // MARK: Changed

    func testAnotherRhythmFromNowOn() async {
        let store = await makeStore(), task = store.create(title: "Gym", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        store.setDone(store.tasks(on: today).first { $0.title == "Gym" }!.id, true)
        func run() -> Run { Run.all(in: store.tasks.values.filter { $0.title == "Gym" }).first! }
        store.change(run(), count: Run.always, on: .day(1), today: today)
        XCTAssertEqual(dates(store, "Gym", done: false).prefix(2).map(\.description), ["2026-12-28", "2027-01-04"])
        XCTAssertTrue(run().endless)
        // And with an end after all.
        store.change(run(), count: 5, on: .day(1), today: today)
        XCTAssertFalse(run().endless)
        XCTAssertEqual(dates(store, "Gym", done: false).count, 5)
        XCTAssertEqual(dates(store, "Gym", done: true), [today], "what is done stays")
    }

    func testNewWordsAreForTheDaysAheadToo() async {
        let store = await makeStore(), task = store.create(title: "Gym", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        store.setDone(store.tasks(on: today).first { $0.title == "Gym" }!.id, true)
        let next = store.tasks(on: today.adding(days: 1)).first { $0.title == "Gym" }!
        store.edit(next.id, TaskPatch(title: "Swim"))
        store.finishedEditing(next.id, before: next)
        XCTAssertEqual(dates(store, "Gym"), [today], "what is done keeps its words")
        XCTAssertEqual(dates(store, "Swim").count, Run.ahead(on: .every) - 1)
        store.setSize(next.id, .l)
        XCTAssertTrue(store.tasks.values.filter { $0.title == "Swim" }.allSatisfy { $0.size == .l })
        // One Undo for each.
        XCTAssertNotNil(store.undoLast())
        XCTAssertTrue(store.tasks.values.filter { $0.title == "Swim" }.allSatisfy { $0.size == nil })
        XCTAssertNotNil(store.undoLast())
        XCTAssertEqual(dates(store, "Gym").count, Run.ahead(on: .every))
    }

    func testItAllGoesAndComesBack() async {
        let store = await makeStore(), task = store.create(title: "Gym", date: today)
        _ = store.spread(task.id, count: Run.always, on: .every, today: today)
        let all = dates(store, "Gym"), notice = store.giveUp(store.run(of: store.tasks(on: today).first { $0.title == "Gym" }!)!)
        XCTAssertTrue(dates(store, "Gym").isEmpty)
        XCTAssertTrue(store.undo(notice.undo!))
        XCTAssertEqual(dates(store, "Gym"), all)
    }

    // MARK: In words

    func testHowOftenIsRead() {
        func read(_ text: String) -> (String, [String], Int?)? {
            Rhythm.read(text).map { ($0.title, Run.dates(from: today, count: 2, on: $0.on(today)).map { String($0.description.dropFirst(5)) }, $0.count) }
        }
        func check(_ text: String, _ title: String, _ days: [String], _ count: Int? = nil, line: UInt = #line) {
            let it = read(text)
            XCTAssertEqual(it?.0, title, text, line: line)
            XCTAssertEqual(it?.1, days, text, line: line)
            XCTAssertEqual(it?.2, count, text, line: line)
        }
        check("Read every day", "Read", ["12-25", "12-26"])
        check("Read every day for 30 days", "Read", ["12-25", "12-26"], 30)
        check("Stand-up on weekdays", "Stand-up", ["12-25", "12-28"])
        check("Take out the trash every Monday", "Take out the trash", ["12-28", "01-04"])
        check("Gym on Mondays and Thursdays", "Gym", ["12-28", "12-31"])
        check("Gym every Mon, Wed and Fri", "Gym", ["12-25", "12-28"])
        check("Gym every Monday for 8 weeks", "Gym", ["12-28", "01-04"], 8)
        check("Pay rent on the 1st of every month", "Pay rent", ["01-01", "02-01"])
        check("Pay rent every month on the 5th", "Pay rent", ["01-05", "02-05"])
        check("Pay rent every month", "Pay rent", ["12-25", "01-25"])
        check("Call Mom every week", "Call Mom", ["12-25", "01-01"])
        check("Читать каждый день", "Читать", ["12-25", "12-26"])
        check("Вынести мусор по понедельникам", "Вынести мусор", ["12-28", "01-04"])
        check("Зал по вторникам и четвергам", "Зал", ["12-29", "12-31"])
        check("Зал каждую среду", "Зал", ["12-30", "01-06"])
        check("Оплатить квартиру каждый месяц 1-го числа", "Оплатить квартиру", ["01-01", "02-01"])
        check("Оплатить квартиру 5-го каждого месяца", "Оплатить квартиру", ["01-05", "02-05"])
        check("Позвонить маме каждую неделю", "Позвонить маме", ["12-25", "01-01"])
        check("Siłownia w poniedziałki i środy", "Siłownia", ["12-28", "12-30"])
        check("Zapłacić czynsz co miesiąc", "Zapłacić czynsz", ["12-25", "01-25"])
        check("Зала па аўторках", "Зала", ["12-29", "01-05"])
        check("Аплаціць кватэру кожны месяц", "Аплаціць кватэру", ["12-25", "01-25"])
        // A date is no rhythm, and neither is a name.
        for plain in ["Call Mom on Monday", "Dentist on Friday at 10:00", "Weekly report", "Monthly review with Ann", "Позвонить в понедельник", "Spotkanie w poniedziałek",
                      "Sun cream", "Buy 2 tickets", "Pack for 3 days", "Сдать отчёт за месяц"] {
            XCTAssertNil(Rhythm.read(plain), plain)
        }
    }

    // MARK: Found

    func testWhatIsFoundComesNearestFirst() {
        func task(_ title: String, _ day: Int, done: Bool = false, id: String = TaskItem.newID()) -> TaskItem {
            TaskItem(id: id, date: today.adding(days: day), title: title, notes: "", done: done, createdAt: TaskItem.timestamp(), updatedAt: TaskItem.timestamp())
        }
        let run = Run.Mark.newRun()
        let repeats = (0..<5).map { task("Walk the dog", $0 * 7 + 1, id: Run.Mark.id(run: run, index: $0, days: .day(6), endless: true)) }
        let found = SearchSheet.order([task("Walk", -9, done: true), task("Walk", 4), task("Walk", -2, done: true), task("Walk", 0)] + repeats.shuffled(), today: today)
        XCTAssertEqual(found.map { $0.date.days(since: today) }, [0, 1, 4, -2, -9], "of what repeats, the nearest alone")
        XCTAssertTrue(SearchSheet.matches(task("Café with Zoë", 0), "cafe"))
        XCTAssertFalse(SearchSheet.matches(task("Walk", 0), "talk"))
    }
}
