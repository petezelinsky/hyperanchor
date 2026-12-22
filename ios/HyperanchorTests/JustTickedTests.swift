import XCTest
@testable import Hyperanchor

/// Tasks just ticked keep their places while the ticks play, and go down to what's done together (`JustTicked`).
@MainActor
final class JustTickedTests: XCTestCase {
    private let today = DayKey("2026-11-13")!
    private var store: TaskStore!
    private var router: Router!
    private var ticked: JustTicked!

    override func setUp() async throws {
        store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        router = Router(today: today, tab: .day)
        ticked = JustTicked()
    }

    private func tick(_ title: String, editing: Bool = false) -> String {
        let id = store.create(title: title, date: today).id
        ticked.hold(id, in: store, router) { editing }
        store.toggle(id)
        return id
    }

    private func pass(_ fraction: Double) async throws {
        try await Task.sleep(for: JustTicked.pause * fraction)
    }

    func testARunOfTicksGoesTogether() async throws {
        let a = tick("A")
        try await pass(0.6)
        let b = tick("B")
        try await pass(0.6)
        XCTAssertEqual(ticked.ids, [a, b], "the second tick gives the first a little longer")
        try await pass(0.8)
        XCTAssertEqual(ticked.ids, [])
    }

    func testThePickIsLetGoOnlyWithATaskThatIsDone() async throws {
        router.selectedTask = tick("A")
        try await pass(1.4)
        XCTAssertNil(router.selectedTask)

        // Opened again meanwhile, it keeps the pick; so does another task.
        let b = tick("B")
        store.toggle(b)
        router.selectedTask = b
        try await pass(1.4)
        XCTAssertEqual(router.selectedTask, b)
        let other = store.create(title: "Other", date: today).id
        router.selectedTask = other
        _ = tick("C")
        try await pass(1.4)
        XCTAssertEqual(router.selectedTask, other)

        // While words are being written in the list nothing is taken from under them.
        let d = tick("D", editing: true)
        router.selectedTask = d
        try await pass(1.4)
        XCTAssertEqual(router.selectedTask, d)
    }

    func testAnotherDayHasNothingToWaitFor() async throws {
        let a = tick("A")
        router.selectedTask = a
        ticked.clear()
        XCTAssertEqual(ticked.ids, [])
        try await pass(1.4)
        XCTAssertEqual(router.selectedTask, a, "nothing of the day before comes later")
    }
}
