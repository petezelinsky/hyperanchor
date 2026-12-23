import XCTest
@testable import Hyperanchor

/// Analytics in the app's address: the period on screen, its arrows and what the bar says of it, as on the web
/// (`stepStats` and the bar's head in TaskApp.tsx).
@MainActor
final class RouterTests: XCTestCase {
    /// A Wednesday.
    let today = DayKey("2026-12-09")!

    private func analytics(_ period: Stats.Period = .week) -> Router {
        let router = Router(today: today, tab: .analytics)
        router.period = period
        return router
    }

    private func bar(_ router: Router, earliest: String? = nil) -> BarModel {
        BarModel(router: router, today: today, earliest: earliest.flatMap(DayKey.init))
    }

    func testTheArrowsGoBackAndNeverPastNow() {
        for period in Stats.Period.allCases {
            let router = analytics(period)
            XCTAssertTrue(router.showsPresent(today))
            router.step(1, today: today, earliest: nil)
            XCTAssertEqual(router.periodOffset(today), 0, "nothing after now")
            router.step(-1, today: today, earliest: nil)
            router.step(-1, today: today, earliest: nil)
            XCTAssertEqual(router.periodOffset(today), -2)
            XCTAssertFalse(router.showsPresent(today))
            router.step(1, today: today, earliest: nil)
            router.step(1, today: today, earliest: nil)
            XCTAssertEqual(router.periodOffset(today), 0)
            XCTAssertNil(router.periodDay, "now stays now, whatever day it is by then")
        }
    }

    /// The first period with something in it is the last one back.
    func testTheArrowsStopAtTheFirstPeriod() {
        let router = analytics()
        for _ in 0..<9 { router.step(-1, today: today, earliest: DayKey("2026-11-26")!) }
        XCTAssertEqual(router.periodOffset(today), -2, "the week of November 26")
        XCTAssertEqual(bar(router, earliest: "2026-11-26").nav?.prevDisabled, true)
        XCTAssertEqual(bar(router, earliest: "2026-11-20").nav?.prevDisabled, false)
        XCTAssertEqual(bar(router).nav?.prevDisabled, false, "any day, until the first one is known")

        // Nothing at all yet: only this week.
        let new = analytics()
        new.step(-1, today: today, earliest: today)
        XCTAssertEqual(new.periodOffset(today), 0)
    }

    /// Week, Month and Year are three looks at one time: another one keeps the day.
    func testAnotherKindOfPeriodKeepsTheDay() {
        let router = analytics()
        for _ in 0..<40 { router.step(-1, today: today, earliest: nil) }
        XCTAssertEqual(router.periodDay, DayKey("2026-03-04"))
        router.period = .month
        XCTAssertEqual(router.periodOffset(today), -9, "March")
        router.period = .year
        XCTAssertEqual(router.periodOffset(today), 0, "this year")
        router.period = .week
        XCTAssertEqual(router.periodOffset(today), -40, "and back to the same week")
        router.goToToday(today)
        XCTAssertEqual(router.periodOffset(today), 0)
    }

    /// From the year: a month gone by, or the one running, has a page here.
    func testAMonthOfTheYearOpens() {
        let router = analytics(.year)
        router.openMonth(DayKey("2026-05-01")!, today: today)
        XCTAssertEqual(router.tab, .analytics)
        XCTAssertEqual(router.period, .month)
        XCTAssertEqual(router.periodOffset(today), -7)

        router.period = .year
        router.openMonth(DayKey("2026-12-01")!, today: today)
        XCTAssertEqual(router.periodOffset(today), 0)
        XCTAssertNil(router.periodDay)
    }

    func testTheBarSaysWhichPeriodItIs() {
        let router = analytics()
        XCTAssertEqual(bar(router).head.title, "Analytics")
        XCTAssertEqual(bar(router).head.soft, "Dec 7 – 13")
        XCTAssertNil(bar(router).head.titleNarrow)
        XCTAssertNil(bar(router).nav?.back)
        XCTAssertEqual(bar(router).nav?.nextDisabled, true)
        router.period = .month
        XCTAssertEqual(bar(router).head.soft, "December 2026")
        XCTAssertEqual(bar(router).head.softShort, "December", "a phone's bar has no room for the year of this month")
        router.period = .week

        router.step(-1, today: today, earliest: nil)
        XCTAssertEqual(bar(router).head.titleNarrow, "Nov 30 – Dec 6", "a phone's bar says the dates alone")
        XCTAssertEqual(bar(router).nav?.back, "Back to this week")
        XCTAssertEqual(bar(router).nav?.nextDisabled, false)

        router.step(-1, today: today, earliest: nil)
        router.period = .month
        XCTAssertEqual(bar(router).head.soft, "November 2026")
        XCTAssertEqual(bar(router).head.titleNarrow, "November")
        router.period = .year
        XCTAssertEqual(bar(router).head.soft, "2026")
        XCTAssertEqual(bar(router).nav?.prev, "Previous year")
    }

    // MARK: Tasks

    /// Day and Week open on a day of the month that was on screen: the chosen one, else today, else its first.
    func testFromAMonthTheOtherViewsGoToADayOfIt() {
        let router = Router(today: today, tab: .month)
        router.show(.day, today: today)
        XCTAssertEqual(router.selected, today, "the chosen day is in it")

        router.show(.month, today: today)
        XCTAssertEqual(router.month, today.startOfMonth)
        router.month = DayKey("2027-02-01")!
        router.show(.week, today: today)
        XCTAssertEqual(router.selected, DayKey("2027-02-01"))

        // Back in this month, with a day of February chosen: today.
        router.show(.month, today: today)
        router.month = today.startOfMonth
        router.show(.day, today: today)
        XCTAssertEqual(router.selected, today)

        // Month opens at the chosen day's month, and changes nothing about the day.
        router.select(DayKey("2026-11-20")!)
        router.show(.month, today: today)
        XCTAssertEqual(router.month, DayKey("2026-11-01"))
        XCTAssertEqual(router.selected, DayKey("2026-11-20"))
    }

    /// The day a new task or Focus is meant for.
    func testTheDayThatIsMeant() {
        let router = Router(today: today, tab: .day)
        router.select(DayKey("2026-12-11")!)
        XCTAssertEqual(router.dayMeant(today: today), DayKey("2026-12-11"))
        // The week's lanes mark no day: the picked task's, or today if it is there; else the week's own.
        router.show(.week, today: today)
        XCTAssertEqual(router.dayMeant(today: today), today)
        XCTAssertEqual(router.dayMeant(today: today, picked: DayKey("2026-12-10")), DayKey("2026-12-10"))
        XCTAssertEqual(router.dayMeant(today: today, marked: true), DayKey("2026-12-11"))
        router.select(DayKey("2026-12-18")!)
        XCTAssertEqual(router.dayMeant(today: today), DayKey("2026-12-18"))
    }

    /// Midnight: an open Today goes along; another day, and another month being looked at, stay.
    func testAnOpenTodayFollowsMidnight() {
        let last = DayKey("2026-10-31")!, first = DayKey("2026-11-01")!
        let router = Router(today: last, tab: .month)
        router.follow(first, from: last)
        XCTAssertEqual(router.selected, first)
        XCTAssertEqual(router.month, first)

        router.select(last)
        router.month = DayKey("2027-02-01")!
        router.follow(first, from: last)
        XCTAssertEqual(router.selected, first)
        XCTAssertEqual(router.month, DayKey("2027-02-01"))

        let other = DayKey("2026-10-28")!
        router.select(other)
        router.follow(first, from: last)
        XCTAssertEqual(router.selected, other)
        XCTAssertEqual(router.month, DayKey("2026-10-01"))
    }

    func testAnotherPageSaysItselfWhatItLists() {
        let router = Router(today: today, tab: .day)
        router.visibleTaskIDs = ["a", "b"]
        router.show(.month, today: today)
        XCTAssertEqual(router.visibleTaskIDs, [])
    }

    /// A task opened from a day's window: its day, with it picked, and its words to be written there.
    func testATaskOpensOnItsDay() {
        let router = Router(today: today, tab: .month)
        let day = DayKey("2026-12-24")!
        let task = TaskItem(id: "t", date: day, title: "T", notes: "", done: false, createdAt: "2026-12-01T08:00:00.000Z", updatedAt: "2026-12-01T08:00:00.000Z")
        router.open(task)
        XCTAssertEqual(router.tab, .day)
        XCTAssertEqual(router.selected, day)
        XCTAssertEqual(router.selectedTask, "t")
        router.editRequest = TaskRequest(id: "t")
        XCTAssertNil(router.takesEditRequest(.week), "another page's")
        XCTAssertEqual(router.takesEditRequest(.day), "t")
        XCTAssertNil(router.takesEditRequest(.day), "once")
        // Its goal's page has no picked task for the keys to act on unseen.
        router.openGoal("g")
        XCTAssertEqual(router.tab, .goals)
        XCTAssertNil(router.selectedTask)
    }
}
