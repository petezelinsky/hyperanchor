import XCTest
@testable import Hyperanchor

/// What Analytics writes (AnalyticsView.tsx, DoneChart.tsx, Effort.tsx, SummaryBody.tsx), on a few tasks whose numbers
/// are easy to follow by hand, and what its AI summary is written from (on the demo's tasks, as the web's demo has them).
/// The numbers themselves are checked against the web's own code in AnalyticsParityTests.
@MainActor
final class AnalyticsWordsTests: XCTestCase {
    /// Thursday, October 22, 2026; weeks start on Monday.
    private let today = DayKey("2026-10-22")!

    override func tearDown() {
        DayKey.weekStart = 1
        super.tearDown()
    }

    private func task(_ n: Int, _ date: String, done: Bool, size: Int? = nil, by: SizeBy = .me) -> TaskItem {
        TaskItem(id: "t\(n)", date: DayKey(date)!, title: "Task \(n)", notes: "", done: done, createdAt: "2026-10-01T08:00:00.000Z",
                 updatedAt: "2026-10-01T08:00:00.000Z", size: size, sizeBy: size == nil ? nil : by)
    }

    /// Two done the Monday before; this week two done (sized M by you, L by Claude) and one left open on Monday, one done
    /// on Tuesday, one done and one open today, two planned for Saturday.
    private var tasks: [TaskItem] {
        [task(1, "2026-10-12", done: true), task(2, "2026-10-12", done: true),
         task(3, "2026-10-19", done: true, size: 2), task(4, "2026-10-19", done: true, size: 3, by: .ai), task(5, "2026-10-19", done: false),
         task(6, "2026-10-20", done: true),
         task(7, "2026-10-22", done: true), task(8, "2026-10-22", done: false),
         task(9, "2026-10-24", done: false), task(10, "2026-10-24", done: false)]
    }

    private func page(_ view: Stats.Period, _ offset: Int = 0) -> Analytics.Page {
        let byDate = Dictionary(grouping: tasks, by: \.date)
        return Analytics.page(view, offset: offset, today: today, firstDay: byDate.keys.min()) { byDate[$0] ?? [] }
    }

    func testThisWeek() {
        let p = page(.week)
        XCTAssertEqual(AnalyticsWords.name(p, offset: 0, today: today), "This week")
        XCTAssertEqual(AnalyticsWords.label(p, today: today), "Oct 19 – 25")
        XCTAssertEqual(p.total.done, 4)
        let vs = AnalyticsWords.versus(p)
        XCTAssertEqual(vs.text, "2 more than this time last week")
        XCTAssertEqual(vs.direction, .up)
        XCTAssertEqual(AnalyticsWords.stats(p), [
            .init(name: "Per day", value: "1", note: "through yesterday"),
            .init(name: "Active days", value: "3", note: "of 4 so far"),
            .init(name: "Effort", value: "5", note: "2.5 of 5 per task"),
            .init(name: "Left open", value: "1", note: "on days gone by"),
        ])
        XCTAssertEqual(AnalyticsWords.effortLine(p.total, current: p.current), "2 of 4 tasks done have a size")
        XCTAssertEqual(p.total.levels, [0, 0, 1, 1, 0, 0])
        XCTAssertEqual(AnalyticsWords.chartTitle(p.view), "Done per day")
        XCTAssertEqual(AnalyticsWords.chartDescription(p, label: "Oct 19 – 25"), "Tasks done per day, Oct 19 – 25. Average 1.")
    }

    func testTheBarsSayWhatTheyHeld() {
        let p = page(.week)
        let words = p.units.map { AnalyticsWords.bar($0, view: .week, today: today) }
        XCTAssertEqual(words[0].name, "Monday, Oct 19")
        XCTAssertEqual(words[0].lines, ["2 done · 1 left open", "Effort 5 · 2.5 a task"])
        XCTAssertEqual([words[0].wide, words[0].short], ["Mon 19", "Mon"])
        XCTAssertEqual(words[2].lines, ["A day off"])
        XCTAssertEqual(words[3].name, "Today")
        XCTAssertEqual(words[3].lines, ["1 of 2 done"])
        XCTAssertEqual(words[3].wide, "Today")
        XCTAssertEqual(words[5].lines, ["2 tasks planned"])
        XCTAssertEqual(words[6].lines, ["Nothing planned yet"])
        XCTAssertEqual(AnalyticsWords.average(p.avg), "1")
    }

    func testEarlierWeeks() {
        let last = page(.week, -1)
        XCTAssertEqual(AnalyticsWords.name(last, offset: -1, today: today), "Last week")
        XCTAssertEqual(AnalyticsWords.versus(last).text, "The first week here")
        XCTAssertEqual(AnalyticsWords.stats(last)[0], .init(name: "Per day", value: "0.3", note: "on average"))
        XCTAssertEqual(AnalyticsWords.effortLine(last.total, current: false), "None of the 2 tasks done has a size yet")
        let before = page(.week, -2)
        XCTAssertEqual(AnalyticsWords.name(before, offset: -2, today: today), "Oct 5 – 11")
        XCTAssertEqual(AnalyticsWords.versus(before).text, "Before you started")
        XCTAssertEqual(AnalyticsWords.versus(before).direction, .none)
        XCTAssertEqual(AnalyticsWords.stats(before)[2], .init(name: "Effort", value: "0", note: "nothing done"))
        XCTAssertEqual(AnalyticsWords.bar(before.units[0], view: .week, today: today).lines, ["Before you started"])
    }

    func testTheYearAndAnEmptyMonth() {
        let year = page(.year)
        XCTAssertEqual(AnalyticsWords.name(year, offset: 0, today: today), "This year")
        // Five done over the ten days from October 12 through yesterday: 3.5 a week, rounded as the web does.
        XCTAssertEqual(AnalyticsWords.stats(year)[0], .init(name: "Per week", value: "4", note: "so far"))
        XCTAssertEqual(AnalyticsWords.chartTitle(.year), "Done per month")
        let october = AnalyticsWords.bar(year.units[9], view: .year, today: today)
        XCTAssertEqual(october.name, "October, so far")
        XCTAssertEqual(october.wide, "Oct")
        XCTAssertEqual(AnalyticsWords.bar(year.units[11], view: .year, today: today).lines, ["Nothing planned yet"])

        let july = page(.month, -3)
        XCTAssertEqual(AnalyticsWords.label(july, today: today), "July 2026")
        XCTAssertEqual(july.total.done + july.total.open + july.total.planned, 0)
        let empty = AnalyticsWords.empty(july, label: "July 2026")
        XCTAssertEqual(empty.sentence, "Nothing was planned in July 2026.")
        XCTAssertEqual(empty.action, "Back to this month")
        XCTAssertEqual(AnalyticsWords.empty(page(.week), label: "").action, "Plan your week")
    }

    func testTheEffortLine() {
        var t = Analytics.Tally()
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: true), "Nothing done yet")
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: false), "Nothing done then")
        t.done = 1
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: true), "The task done has no size yet")
        t.done = 3
        t.sized = 1
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: true), "1 of 3 tasks done has a size")
        t.sized = 3
        t.byAI = 3
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: true), "3 tasks done, sized by Claude")
        t.byAI = 0
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: true), "3 tasks done, sized by you")
        t.byAI = 1
        XCTAssertEqual(AnalyticsWords.effortLine(t, current: true), "3 tasks done, sized by you and Claude")
    }

    func testWhenASummaryWasWritten() {
        let cal = Calendar.current
        let written = cal.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 21, minute: 5))!
        let iso = TaskItem.timestamp(written)
        let time = Dates.time(written)
        XCTAssertEqual(SummaryWhen.written(iso, now: written.addingTimeInterval(600)), "today at \(time)")
        XCTAssertEqual(SummaryWhen.written(iso, now: cal.date(byAdding: .day, value: 5, to: written)!), "Nov 3, \(time)")
        XCTAssertEqual(SummaryWhen.written(iso, now: cal.date(byAdding: .year, value: 1, to: written)!), "Nov 3, 2026, \(time)")
    }

    /// The demo's tasks on Friday, November 13, 2026, as the web's demo shows them.
    func testWhatTheSummaryIsWrittenFrom() {
        let today = DayKey("2026-11-13")!
        let byDate = Dictionary(grouping: DemoBackend.sample(today: today), by: \.date).mapValues { TaskSorting.sorted($0, by: .manual) }
        let input = AnalyticsWords.summaryInput(.week, offset: 0, today: today, firstDay: byDate.keys.min(), label: "Nov 9 – 15") { byDate[$0] ?? [] }
        XCTAssertEqual(input.period, .week)
        XCTAssertEqual(input.label, "Nov 9 – 15")
        XCTAssertTrue(input.current)
        XCTAssertEqual([input.start, input.end], [DayKey("2026-11-09")!, DayKey("2026-11-15")!])
        XCTAssertEqual([input.done, input.planned, input.upcoming, input.activeDays, input.elapsedDays], [10, 17, 3, 5, 5])
        XCTAssertEqual(input.previous, .init(done: 18, planned: 19))
        XCTAssertEqual(input.series.map(\.label), ["Mon Nov 9", "Tue Nov 10", "Wed Nov 11", "Thu Nov 12", "Fri Nov 13 (today)", "Sat Nov 14", "Sun Nov 15"])
        XCTAssertEqual(input.series.map(\.planned), [4, 2, 3, 3, 5, 2, 1])
        XCTAssertEqual(input.weekdays, [])
        XCTAssertEqual(input.doneTitles.count, 10)
        // Today's open tasks are in the summary's list (it lists everything open, today included).
        XCTAssertEqual(input.openTitles.first?.title, "30-minute walk")
        XCTAssertEqual(input.openTitles.first?.date, "Nov 13")

        let year = AnalyticsWords.summaryInput(.year, offset: 0, today: today, firstDay: byDate.keys.min(), label: "2026") { byDate[$0] ?? [] }
        XCTAssertEqual(year.series.map(\.label), Dates.monthsShort)
        XCTAssertEqual(year.weekdays.map(\.day), ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        XCTAssertNil(year.previous)
    }

    func testTheSummaryUnlocksAsTheWebSays() {
        XCTAssertEqual(SummaryPeriod.week.toUnlock(done: 5, since: nil), 3)
        XCTAssertEqual(SummaryPeriod.week.toUnlock(done: 12, since: 8), 4)
        XCTAssertEqual(SummaryPeriod.month.toUnlock(done: 40, since: nil), 0)
    }
}
