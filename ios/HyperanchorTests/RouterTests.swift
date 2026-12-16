import XCTest
@testable import Hyperanchor

/// The pages as the web's sidebar lists them, and the ways to them: `-tab` at launch, the sidebar and the account menu.
@MainActor
final class RouterTests: XCTestCase {
    private let today = DayKey(year: 2026, month: 10, day: 22)

    func testThePagesInTheWebsOrder() {
        XCTAssertEqual(Router.Page.allCases.map(\.label), ["Tasks", "Goals", "Roadmap", "Analytics"])
        XCTAssertEqual(Router.Tab.planner.map(\.page), [.tasks, .tasks, .tasks])
    }

    func testTabsAtLaunch() {
        XCTAssertEqual(Router.Tab(argument: "tasks"), .day)
        XCTAssertEqual(Router.Tab(argument: "month"), .month)
        XCTAssertEqual(Router.Tab(argument: "goals"), .goals)
        XCTAssertEqual(Router.Tab(argument: "roadmap"), .roadmap)
        XCTAssertEqual(Router.Tab(argument: "analytics"), .analytics)
        XCTAssertNil(Router.Tab(argument: "agent"))
        XCTAssertNil(Router.Tab(argument: "progress"))
    }

    func testTasksComesBackToTheViewLeft() {
        let router = Router(today: today, tab: .week)
        router.go(to: .roadmap, today: today)
        XCTAssertEqual(router.tab, .roadmap)
        router.go(to: .analytics, today: today)
        XCTAssertEqual(router.page, .analytics)
        router.go(to: .tasks, today: today)
        XCTAssertEqual(router.tab, .week)
    }

    func testTasksFromTasksIsToday() {
        let router = Router(today: today, tab: .month)
        router.select(today.adding(days: 40))
        router.go(to: .tasks, today: today)
        XCTAssertEqual(router.tab, .day)
        XCTAssertEqual(router.selected, today)
    }
}
