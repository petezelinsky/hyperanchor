import XCTest
@testable import Hyperanchor

/// iPhone's bar at the bottom of Week and Month: what its empty field says about the day a task will go to, where a
/// task written there lands, and which row the week's list brings into view while writing.
@MainActor
final class ComposerPlaceTests: XCTestCase {
    private let today = DayKey("2026-11-13")!
    private var week: ClosedRange<DayKey> { today.startOfWeek...today.startOfWeek.adding(days: 6) }

    func testTheFieldNamesTheDayTheTaskGoesTo() {
        // Today, tomorrow and yesterday by those words, wherever they are shown.
        XCTAssertEqual(ComposerPlace.placeholder(for: today, today: today, week: week), "New task · Today")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 1), today: today, week: week), "New task · Tomorrow")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: -1), today: today), "New task · Yesterday")
        // Another day of the week on screen: its name is enough.
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 2), today: today, week: week), "New task · Sunday")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: -4), today: today, week: week), "New task · Monday")
        // The same weekday a week on, with that week on screen.
        let next = week.lowerBound.adding(days: 7)...week.upperBound.adding(days: 7)
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 7), today: today, week: next), "New task · Friday")
        // Without a week to go by (Month), or outside it: the date; the year too when it isn't this one.
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 7), today: today), "New task · Nov 20")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 2), today: today), "New task · Nov 15")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 7), today: today, week: week), "New task · Nov 20")
        XCTAssertEqual(ComposerPlace.placeholder(for: DayKey("2027-01-04")!, today: today), "New task · Jan 4, 2027")
    }

    func testTheDayIsNeverTheWordCutOff() {
        let sunday = today.adding(days: 2)
        // A narrow phone: the weekday is short; the words that have no short form stay.
        XCTAssertEqual(ComposerPlace.Room(width: 375, typeSize: .large), .tight)
        XCTAssertEqual(ComposerPlace.placeholder(for: sunday, today: today, week: week, room: .tight), "New task · Sun")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 1), today: today, week: week, room: .tight), "New task · Tomorrow")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 7), today: today, room: .tight), "New task · Nov 20")
        // Larger text: the day alone, in full.
        XCTAssertEqual(ComposerPlace.Room(width: 440, typeSize: .xLarge), .least)
        XCTAssertEqual(ComposerPlace.Room(width: 375, typeSize: .accessibility2), .least)
        XCTAssertEqual(ComposerPlace.placeholder(for: sunday, today: today, week: week, room: .least), "Sunday")
        XCTAssertEqual(ComposerPlace.placeholder(for: today, today: today, week: week, room: .least), "Today")
        XCTAssertEqual(ComposerPlace.placeholder(for: today.adding(days: 7), today: today, room: .least), "Nov 20")
        // Room enough: everything, as it reads best.
        XCTAssertEqual(ComposerPlace.Room(width: 402, typeSize: .large), .full)
        XCTAssertEqual(ComposerPlace.Room(width: 440, typeSize: .small), .full)
    }

    func testATaskFromTheBarLandsAfterTheLastOpenOneInTheOrderWritten() {
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        let actions = PlannerActions(store: store, toaster: Toaster(), today: today)
        store.create(title: "Old one", date: today)
        store.create(title: "Old two", date: today)
        let done = store.create(title: "Done already", date: today, done: true)
        XCTAssertNotNil(actions.createAtEnd("  A  ", on: today))
        XCTAssertNotNil(actions.createAtEnd("B", on: today))
        XCTAssertEqual(store.openInOrder(on: today).map(\.title), ["Old one", "Old two", "A", "B"])
        XCTAssertTrue(store.task(done.id)?.done == true)
        // Nothing but spaces adds nothing; a long title is cut to what the server takes.
        XCTAssertNil(actions.createAtEnd("   ", on: today))
        let long = actions.createAtEnd(String(repeating: "x", count: TaskItem.titleMax + 20), on: today)
        XCTAssertEqual(long?.title.count, TaskItem.titleMax)
        // An empty day takes it too, and other days are left alone.
        let tomorrow = today.adding(days: 1)
        XCTAssertEqual(actions.createAtEnd("First", on: tomorrow)?.date, tomorrow)
        XCTAssertEqual(store.openInOrder(on: tomorrow).map(\.title), ["First"])
        XCTAssertEqual(store.openInOrder(on: today).count, 5)
    }

    func testTheWeekShowsWhereTheNextTaskWillLand() {
        func task(_ id: String, on day: DayKey, done: Bool = false) -> TaskItem {
            TaskItem(id: id, date: day, title: id, notes: "", done: done, createdAt: "2026-11-01T08:00:00.000Z", updatedAt: "2026-11-01T08:00:00.000Z")
        }
        let monday = week.lowerBound
        let tuesday = monday.adding(days: 1)
        let wednesday = monday.adding(days: 2)
        let days = [
            WeekDay(day: monday, open: [task("a", on: monday), task("b", on: monday)], done: [task("c", on: monday, done: true)]),
            WeekDay(day: tuesday, open: [], done: [task("d", on: tuesday, done: true)]),
            WeekDay(day: wednesday, open: [], done: []),
        ]
        // After the day's last open task, before what's done; under its band when nothing is open there; nowhere when the
        // day isn't on screen.
        func ids(_ landing: DayKey?) -> [String] { WeekListRow.rows(days, composerDay: nil, landing: landing).map(\.id) }
        let (a, b, c) = (WeekListRow.bandID(monday), WeekListRow.bandID(tuesday), WeekListRow.bandID(wednesday))
        XCTAssertEqual(ids(monday), [a, "a", "b", LandingRoom.id, "c", b, "d", c])
        XCTAssertEqual(ids(tuesday), [a, "a", "b", "c", b, LandingRoom.id, "d", c])
        XCTAssertEqual(ids(wednesday), [a, "a", "b", "c", b, "d", c, LandingRoom.id])
        XCTAssertEqual(ids(monday.adding(days: 9)), [a, "a", "b", "c", b, "d", c])
        XCTAssertEqual(ids(nil), ids(monday.adding(days: 9)))
    }

    func testTheMonthShowsWhereTheNextTaskWillLand() {
        func task(_ id: String, at position: Double, done: Bool = false) -> TaskItem {
            TaskItem(id: id, date: today, title: id, notes: "", done: done, position: position,
                     createdAt: "2026-11-01T08:00:00.000Z", updatedAt: "2026-11-01T08:00:00.000Z")
        }
        func ids(_ tasks: [TaskItem]) -> [String] {
            DayEntry.rows(.init(day: today, today: today, stored: tasks, newTaskRow: false, landing: true, inMonth: true)).map(\.id)
        }
        XCTAssertEqual(ids([]), ["cleared", LandingRoom.id])
        // After the last open one, over what's done.
        XCTAssertEqual(ids([task("a", at: 1000), task("b", at: 2000, done: true), task("c", at: 9000, done: true)]),
                       ["a", LandingRoom.id, "fold.done", "b", "c"])
        XCTAssertEqual(ids([task("a", at: 1000, done: true), task("b", at: 2000)]), ["b", LandingRoom.id, "fold.done", "a"])
    }
}
