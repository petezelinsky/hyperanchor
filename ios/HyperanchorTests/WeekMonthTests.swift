import XCTest
@testable import Hyperanchor

/// Week and Month: how a week is laid out, the list of days' lines, and how long words break.
@MainActor
final class WeekMonthTests: XCTestCase {
    private let monday = DayKey(year: 2026, month: 11, day: 9)
    private var tuesday: DayKey { monday.adding(days: 1) }
    private var wednesday: DayKey { monday.adding(days: 2) }

    private func task(_ id: String, on day: DayKey, done: Bool = false) -> TaskItem {
        TaskItem(id: id, date: day, title: id, notes: "", done: done, createdAt: "2026-11-01T08:00:00.000Z", updatedAt: "2026-11-01T08:00:00.000Z")
    }

    func testAWeekListsWhatIsLeftThenWhatIsDoneAndKeepsATickInPlace() {
        let store = TaskStore(backend: RecordingBackend(), cache: nil)
        let a = store.create(title: "A", date: monday)
        let b = store.create(title: "B", date: monday, done: true)
        let c = store.create(title: "C", date: monday)
        store.create(title: "D", date: wednesday)

        let week = WeekDay.week(from: monday, store: store, settling: [])
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week[0].open.map(\.id), [a.id, c.id])
        XCTAssertEqual(week[0].done.map(\.id), [b.id])
        XCTAssertEqual(week[0].finished, 1)
        XCTAssertEqual(week[0].total, 3)
        XCTAssertEqual(week[2].open.count, 1)
        XCTAssertEqual(week[6].day, monday.adding(days: 6))

        // Just ticked: it stays among the open tasks (counted as done) until its tick has played.
        store.toggle(a.id)
        let settling = WeekDay.week(from: monday, store: store, settling: [a.id])
        XCTAssertEqual(settling[0].open.map(\.id), [a.id, c.id])
        XCTAssertEqual(settling[0].finished, 2)
        let settled = WeekDay.week(from: monday, store: store, settling: [])
        XCTAssertEqual(settled[0].open.map(\.id), [c.id])
        XCTAssertEqual(Set(settled[0].done.map(\.id)), [a.id, b.id])
    }

    func testEachDayHasItsHeadThenItsFieldAndItsTasks() {
        let a = task("a", on: monday), b = task("b", on: monday, done: true), c = task("c", on: wednesday)
        let days = [WeekDay(day: monday, open: [a], done: [b]), WeekDay(day: tuesday, open: [], done: []), WeekDay(day: wednesday, open: [c], done: [])]
        let rows = WeekListRow.rows(days, composerDay: wednesday)
        XCTAssertEqual(rows.map(\.id), [WeekListRow.bandID(monday), "a", "b", WeekListRow.bandID(tuesday),
                                         WeekListRow.bandID(wednesday), WeekListRow.composerID(wednesday), "c"])
        // The first card under a head (not under the field) and the last of each day get a little more room.
        let edges = rows.compactMap { row -> String? in
            guard case .task(let t, let first, let last) = row.kind else { return nil }
            return "\(t.id):\(first ? "first" : "")\(last ? "last" : "")"
        }
        XCTAssertEqual(edges, ["a:first", "b:last", "c:last"])
    }

    func testOnlyLongWordsBreakAndNeverNearTheirEnds() {
        // Short words are never broken ("den-tist").
        XCTAssertEqual(CalmHyphens.apply("Call the dentist"), "Call the dentist")
        XCTAssertEqual(CalmHyphens.apply("Review Q4 roadmap draft"), "Review Q4 roadmap draft")
        // A long word gets soft hyphens, at least four letters from either end; the words read the same.
        let title = "Pay the electricity bill and the subscriptions"
        let broken = CalmHyphens.apply(title)
        XCTAssertEqual(broken.replacingOccurrences(of: "\u{AD}", with: ""), title)
        XCTAssertTrue(broken.contains("\u{AD}"))
        XCTAssertTrue(broken.hasPrefix("Pay the electricity bill"), "a word of eleven letters stays whole")
        for word in broken.split(separator: " ") where word.contains("\u{AD}") {
            let parts = word.split(separator: "\u{AD}")
            XCTAssertGreaterThanOrEqual(parts.first!.count, 4)
            XCTAssertGreaterThanOrEqual(parts.last!.count, 4)
        }
    }

    /// iPad: a day's window keeps the order it opened with, however its tasks are ticked meanwhile; new ones come first.
    func testADaysWindowKeepsTheOrderItOpenedWith() {
        let store = TaskStore(backend: RecordingBackend(), cache: nil)
        let a = store.create(title: "A", date: monday)
        let b = store.create(title: "B", date: monday)
        let c = store.create(title: "C", date: monday, done: true)
        let order = [a.id, b.id, c.id]
        store.toggle(a.id)
        XCTAssertEqual(DayWindow.listed(store.tasks(on: monday), as: order).map(\.id), order)
        let first = store.createAtTop(title: "New", date: monday)
        let second = store.createAtTop(title: "Newer", date: monday, after: first.id)
        XCTAssertEqual(DayWindow.listed(store.tasks(on: monday), as: order).map(\.id), [first.id, second.id] + order)
        // One that goes leaves the others where they are; a day may come with nothing known of it.
        _ = store.delete(b.id)
        XCTAssertEqual(DayWindow.listed(store.tasks(on: monday), as: order).map(\.id), [first.id, second.id, a.id, c.id])
        XCTAssertEqual(DayWindow.listed([], as: order), [])
    }
}
