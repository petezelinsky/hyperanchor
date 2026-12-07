import XCTest
@testable import Hyperanchor

/// A task dropped into a list sorted for show (`dropTask` on the web): what was on screen becomes the day's own order,
/// with the task where it was dropped.
@MainActor
final class TaskOrderTests: XCTestCase {
    private let today = DayKey("2026-12-07")!

    private func makeStore() -> TaskStore {
        TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
    }

    func testADropIntoASortedListMakesWhatWasShownTheDaysOwnOrder() {
        let store = makeStore()
        let cherry = store.create(title: "Cherry", date: today, position: 1)
        store.create(title: "Apple", date: today, position: 2)
        store.create(title: "Banana", date: today, position: 3)
        let done = store.create(title: "Avocado", date: today, done: true, position: 4)
        // Shown A–Z (Apple, Banana, Cherry), Cherry is dropped between Apple and Banana.
        XCTAssertNil(store.dropIntoSorted(cherry.id, on: today, by: .nameAscending, at: 1, today: today))
        XCTAssertEqual(store.openInOrder(on: today).map(\.title), ["Apple", "Cherry", "Banana"])
        // Undo puts it back where it was on screen; the others keep the order they were shown in.
        XCTAssertEqual(store.undoLast(), "Order restored")
        XCTAssertEqual(store.openInOrder(on: today).map(\.title), ["Apple", "Banana", "Cherry"])
        // A done task takes no place among what's left.
        XCTAssertNil(store.dropIntoSorted(done.id, on: today, by: .nameAscending, at: 0, today: today))
        XCTAssertEqual(store.task(done.id)?.position, 4)
    }

    func testATaskFromAnotherDayJoinsTheSortedDayWhereItWasDropped() {
        let store = makeStore()
        let tomorrow = today.adding(days: 1)
        store.create(title: "Bake", date: tomorrow, position: 1)
        store.create(title: "Ask", date: tomorrow, position: 2)
        let zebra = store.create(title: "Zebra", date: today)
        let notice = store.dropIntoSorted(zebra.id, on: tomorrow, by: .nameAscending, at: 1, today: today)
        XCTAssertEqual(notice?.message, "Moved to tomorrow")
        XCTAssertEqual(store.openInOrder(on: tomorrow).map(\.title), ["Ask", "Zebra", "Bake"])
    }

    func testTheOrderIsOfferedWhereTheDayHasMoreThanOneTask() {
        XCTAssertFalse(DaySortButton.shows(tasks: 0))
        XCTAssertFalse(DaySortButton.shows(tasks: 1))
        XCTAssertTrue(DaySortButton.shows(tasks: 2))
    }
}
