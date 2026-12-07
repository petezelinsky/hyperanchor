import XCTest
@testable import Hyperanchor

/// Analytics' arithmetic, as the redesign's board works it out (RdAnalytics.dc.html): every number and line the page
/// shows, against what the board's own script shows for the same days. The fixture (Fixtures/analytics-board.json) is
/// that script run in Node on the board's year (today Thursday, December 3, 2026) and on a few made-up stretches: weeks
/// from Sunday with a done task on a day ahead, the very first day, equal weeks and a year that crossed into the next.
@MainActor
final class AnalyticsPageTests: XCTestCase {
    override func tearDown() {
        DayKey.weekStart = 1
        super.tearDown()
    }

    // MARK: The fixture

    private struct Fixture: Decodable {
        let sets: [DataSet]
    }

    private struct DataSet: Decodable {
        let name: String
        let today: String
        let joined: String
        let weekStart: Int
        let days: [Day]
        let cases: [Case]
    }

    /// A day: the sizes of its done tasks (0 XS … 5 XXL) and how many it has that aren't done.
    private struct Day: Decodable {
        let date: String
        let done: [Int]
        let left: Int
    }

    private struct Case: Decodable {
        let name: String
        let view: String
        let start: String?
        let expect: Expect
    }

    private struct Expect: Decodable {
        struct Head: Decodable { let k, n, w, vs, dir, aria: String }
        struct Stat: Decodable { let k, v, s: String }
        struct Tick: Decodable { let y: Double; let l: String }
        struct Bar: Decodable {
            let l, name, l1, l2, aria: String
            let now, fut: Bool
            let d, o, p: Double
            let dTop, oTop: Bool
            let tipY: Double
        }
        struct Chart: Decodable {
            let title, aria: String
            let ticks: [Tick]
            let bars: [Bar]
            let hasAvg: Bool
            let avgY: Double
            let avgL: String
            let anyO, anyP: Bool
        }
        struct Mix: Decodable { let lv, name, n: String; let h: Int; let zero: Bool; let aria: String }
        struct Cell: Decodable { let s: String; let now, inp: Bool; let tip: String }
        struct Rhythm: Decodable { let months: [String]; let cells: [Cell] }

        let label: String
        let head: Head
        let stats: [Stat]
        let chart: Chart
        let mix: [Mix]
        let mixSub: String
        let rh: Rhythm
        let ai: String
    }

    private static let fixture: Fixture = {
        let url = Bundle(for: AnalyticsPageTests.self).url(forResource: "analytics-board", withExtension: "json")!
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()

    /// The set's days as tasks: one done task per size listed (sized as listed), and the rest not done.
    private static func ledger(_ set: DataSet) -> Stats.Ledger {
        var byDate: [DayKey: [TaskItem]] = [:]
        for day in set.days {
            let date = DayKey(day.date)!
            var list = day.done.enumerated().map { i, level in
                TaskItem(id: "\(day.date)#\(i)", date: date, title: "Done \(i)", notes: "", done: true, size: TaskSize(rawValue: level),
                         createdAt: "x", updatedAt: "x")
            }
            list += (0..<day.left).map { i in
                TaskItem(id: "\(day.date)-\(i)", date: date, title: "Open \(i)", notes: "", done: false, size: .m, createdAt: "x", updatedAt: "x")
            }
            byDate[date] = list
        }
        return Stats.Ledger(today: DayKey(set.today)!, joined: DayKey(set.joined)!, tasks: { byDate[$0] ?? [] })
    }

    private static func period(_ view: String) -> Stats.Period {
        switch view {
        case "Month": .month
        case "Year": .year
        default: .week
        }
    }

    private func page(_ set: DataSet, _ c: Case) -> Stats.Page {
        DayKey.weekStart = set.weekStart
        let ledger = Self.ledger(set)
        let period = Self.period(c.view)
        return c.start.map { Stats.Page(period: period, start: DayKey($0)!, ledger: ledger) } ?? Stats.Page(period: period, offset: 0, ledger: ledger)
    }

    private func page(_ setName: String, _ caseName: String) -> Stats.Page {
        let set = Self.fixture.sets.first { $0.name == setName }!
        return page(set, set.cases.first { $0.name == caseName }!)
    }

    // MARK: Everything the page shows, case by case

    func testTheFixtureCoversEveryPeriod() {
        let cases = Self.fixture.sets.flatMap(\.cases)
        XCTAssertEqual(cases.count, 25)
        XCTAssertEqual(Set(cases.map(\.view)), ["Week", "Month", "Year"])
    }

    func testTheResultAndItsFourNumbers() {
        for set in Self.fixture.sets {
            for c in set.cases {
                let p = page(set, c)
                let e = c.expect
                let at = "\(set.name), \(c.name)"
                XCTAssertEqual(p.label, e.label, at)
                XCTAssertEqual(p.heading, e.head.k, at)
                XCTAssertEqual(p.total, e.head.n, at)
                XCTAssertEqual(p.totalWord, e.head.w, at)
                XCTAssertEqual(p.comparison, e.head.vs, at)
                XCTAssertEqual(p.trend == .up ? "up" : p.trend == .down ? "down" : "", e.head.dir, at)
                XCTAssertEqual(p.spokenHead, e.head.aria, at)
                XCTAssertEqual(p.figures.map { [$0.name, $0.value, $0.note] }, e.stats.map { [$0.k, $0.v, $0.s] }, at)
                XCTAssertEqual(p.invitation, e.ai, at)
            }
        }
    }

    func testTheChart() {
        for set in Self.fixture.sets {
            for c in set.cases {
                let chart = page(set, c).chart
                let e = c.expect.chart
                let at = "\(set.name), \(c.name)"
                XCTAssertEqual(chart.title, e.title, at)
                XCTAssertEqual(chart.spoken, e.aria, at)
                XCTAssertEqual(chart.ticks.map(\.label), e.ticks.map(\.l), at)
                XCTAssertEqual(chart.ticks.map(\.position), e.ticks.map(\.y), at)
                XCTAssertEqual(chart.hasAverage, e.hasAvg, at)
                XCTAssertEqual(chart.averagePosition, e.avgY, accuracy: 1e-9, at)
                XCTAssertEqual(chart.averageLabel, e.avgL, at)
                XCTAssertEqual(chart.anyOpen, e.anyO, at)
                XCTAssertEqual(chart.anyPlanned, e.anyP, at)
                XCTAssertEqual(chart.bars.count, e.bars.count, at)
                for (bar, x) in zip(chart.bars, e.bars) {
                    let here = "\(at), bar \(bar.index)"
                    XCTAssertEqual(bar.label, x.l, here)
                    XCTAssertEqual(bar.name, x.name, here)
                    XCTAssertEqual(bar.lines.first ?? "", x.l1, here)
                    XCTAssertEqual(bar.lines.count > 1 ? bar.lines[1] : "", x.l2, here)
                    XCTAssertEqual(bar.spoken, x.aria, here)
                    XCTAssertEqual(bar.now, x.now, here)
                    XCTAssertEqual(bar.future, x.fut, here)
                    XCTAssertEqual([bar.done, bar.open, bar.planned, bar.stack], [x.d, x.o, x.p, x.tipY], here)
                    XCTAssertEqual(bar.top == .done, x.dTop, here)
                    XCTAssertEqual(bar.top == .open, x.oTop, here)
                }
            }
        }
    }

    func testEffortBySize() {
        for set in Self.fixture.sets {
            for c in set.cases {
                let p = page(set, c)
                let at = "\(set.name), \(c.name)"
                XCTAssertEqual(p.effortNote, c.expect.mixSub, at)
                XCTAssertEqual(p.levels.map(\.size.tag), c.expect.mix.map(\.lv), at)
                XCTAssertEqual(p.levels.map(\.size.word), c.expect.mix.map(\.name), at)
                XCTAssertEqual(p.levels.map { Stats.num($0.count) }, c.expect.mix.map(\.n), at)
                XCTAssertEqual(p.levels.map(\.height), c.expect.mix.map(\.h), at)
                XCTAssertEqual(p.levels.map { $0.count == 0 }, c.expect.mix.map(\.zero), at)
                XCTAssertEqual(p.levels.map(\.spoken), c.expect.mix.map(\.aria), at)
            }
        }
    }

    func testRhythm() {
        for set in Self.fixture.sets {
            for c in set.cases {
                let rhythm = page(set, c).rhythm
                let e = c.expect.rh
                let at = "\(set.name), \(c.name)"
                XCTAssertEqual(rhythm.months, e.months, at)
                XCTAssertEqual(rhythm.cells.map { $0.shade.map(String.init) ?? "x" }, e.cells.map(\.s), at)
                XCTAssertEqual(rhythm.cells.map(\.today), e.cells.map(\.now), at)
                XCTAssertEqual(rhythm.cells.map(\.inPeriod), e.cells.map(\.inp), at)
                XCTAssertEqual(rhythm.cells.map(\.tip), e.cells.map(\.tip), at)
            }
        }
    }

    // MARK: The board's week, read off its picture

    func testTheBoardsWeek() {
        let p = page("board", "this week")
        XCTAssertEqual(p.label, "Nov 30 – Dec 6")
        XCTAssertEqual(p.heading, "This week")
        XCTAssertEqual(p.tally.done, 19)
        XCTAssertEqual(p.comparison, "1 fewer than this time last week")
        XCTAssertEqual(p.trend, .down)
        XCTAssertEqual(p.figures.map(\.value), ["5.7", "4", "37", "2"])
        XCTAssertEqual(p.figures.map(\.note), ["through yesterday", "of 4 so far", "1.9 of 5 per task", "on days gone by"])
        // Mon 8, Tue 5, Wed 4 (+2 left open), Thu 2 of 9, Fri 7 planned, Sun 3 planned.
        XCTAssertEqual(p.chart.bars.map(\.tally.done), [8, 5, 4, 2, 0, 0, 0])
        XCTAssertEqual(p.chart.bars.map(\.label), ["Mon 30", "Tue 1", "Wed 2", "Today", "Fri 4", "Sat 5", "Sun 6"])
        XCTAssertEqual(p.chart.bars[3].lines.first, "2 of 9 done")
        XCTAssertEqual(p.chart.bars[4].lines, ["7 tasks planned"])
        XCTAssertEqual(p.chart.ticks.map(\.label), ["0", "5", "10"])
        XCTAssertEqual(p.chart.averageLabel, "avg 5.7")
        XCTAssertEqual(p.levels.map(\.count).reduce(0, +), 19)
    }

    func testOtherPeriodsCompareWholePeriods() {
        XCTAssertEqual(page("board", "last week").heading, "Last week")
        XCTAssertTrue(page("board", "last week").comparison.hasSuffix("the week before"))
        XCTAssertEqual(page("board", "the first week").comparison, "The first week here")
        XCTAssertEqual(page("board", "the first week").trend, .flat)
        XCTAssertEqual(page("even", "the week before").comparison, "The same as the week before")
        XCTAssertEqual(page("board", "this year").figures.first?.name, "Per week")
        XCTAssertEqual(page("board", "this year").chart.title, "Done per month")
        XCTAssertEqual(page("board", "this year").chart.bars.count, 12)
    }

    func testTheVeryFirstDay() {
        let p = page("first day", "this week")
        XCTAssertEqual(p.comparison, "The first week here")
        // Today is still under way: no pace yet.
        XCTAssertEqual(p.figures.first?.value, "–")
        XCTAssertEqual(p.figures[1].note, "of 1 so far")
        // Before the first day, nothing counts and Rhythm leaves the days outlined.
        XCTAssertEqual(p.rhythm.cells.filter { $0.shade != nil }.count, 1)
        XCTAssertTrue(p.rhythm.cells.contains { $0.tip.hasSuffix("before you started") })
    }

    // MARK: The small pieces

    func testNumbersReadLikeTheBoard() {
        XCTAssertEqual([0, 7, 999, 1000, 1159, 1_234_567].map(Stats.num), ["0", "7", "999", "1,000", "1,159", "1,234,567"])
    }

    func testTheScaleHasThreeOrFourLines() {
        // `nice` in the board's script, run in Node.
        let expected: [Int: (Int, Int)] = [
            0: (1, 1), 1: (1, 1), 2: (2, 1), 3: (3, 1), 4: (4, 1), 5: (6, 2), 7: (8, 2), 8: (8, 2), 9: (10, 5), 10: (10, 5),
            11: (15, 5), 17: (20, 5), 19: (20, 5), 20: (20, 5), 21: (30, 10), 40: (40, 10), 41: (60, 20), 99: (100, 25),
            101: (150, 50), 123: (150, 50), 260: (300, 100), 999: (1000, 250), 1001: (1500, 500), 4321: (6000, 2000),
            20001: (20001, 20001),
        ]
        for (most, (top, step)) in expected {
            let s = Stats.nice(most)
            XCTAssertEqual([s.top, s.step], [top, step], "nice(\(most))")
        }
    }

    func testRhythmsGrays() {
        XCTAssertEqual([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 30].map(Stats.shade), [0, 1, 1, 2, 2, 3, 3, 3, 4, 4, 4])
    }

    func testUnsizedTasksCountAsM() {
        let today = DayKey("2026-12-07")!
        let task = TaskItem(id: "a", date: today, title: "Unsized", notes: "", done: true, createdAt: "x", updatedAt: "x")
        let tally = Stats.Ledger(today: today, joined: today, tasks: { $0 == today ? [task] : [] }).day(today)
        XCTAssertEqual(tally.effort, 2)
        XCTAssertEqual(tally.sizes, [0, 0, 1, 0, 0, 0])
    }

    // MARK: The summary

    func testWhenASummaryUnlocks() {
        XCTAssertEqual([SummaryInput.Period.week, .month, .year].map(\.unlock), [8, 32, 128])
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 5, since: nil), 3)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 10, since: nil), 0)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 10, since: 8), 6)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 20, since: 8), 0)
        XCTAssertEqual(SummaryInput.Period.month.toUnlock(done: 0, since: nil), 32)
    }

    /// The same as the web's summary input for the demo's tasks on Friday, November 13, 2026, with the period's days.
    func testWhatTheSummaryIsWrittenFrom() {
        let today = DayKey("2026-11-13")!
        let byDate = Dictionary(grouping: DemoBackend.sample(today: today), by: \.date).mapValues { TaskSorting.sorted($0, by: .manual) }
        let input = Stats.summaryInput(.week, offset: 0, today: today, firstDay: byDate.keys.min()) { byDate[$0] ?? [] }
        XCTAssertEqual(input.period, .week)
        XCTAssertEqual(input.start, DayKey("2026-11-09")!)
        XCTAssertEqual(input.end, DayKey("2026-11-15")!)
        XCTAssertEqual(input.label, "Nov 9 – 15")
        XCTAssertTrue(input.current)
        XCTAssertEqual([input.done, input.planned, input.upcoming, input.activeDays, input.elapsedDays], [10, 17, 3, 5, 5])
        XCTAssertEqual(input.previous, .init(done: 18, planned: 19))
        XCTAssertEqual(input.series.map(\.label), ["Mon Nov 9", "Tue Nov 10", "Wed Nov 11", "Thu Nov 12", "Fri Nov 13 (today)", "Sat Nov 14", "Sun Nov 15"])
        XCTAssertEqual(input.series.map(\.planned), [4, 2, 3, 3, 5, 2, 1])
        XCTAssertEqual(input.weekdays, [])
        XCTAssertEqual(input.doneTitles.count, 10)
        XCTAssertEqual(input.openTitles.first?.title, "30-minute walk")
        XCTAssertEqual(input.openTitles.first?.date, "Nov 13")

        let year = Stats.summaryInput(.year, offset: 0, today: today, firstDay: byDate.keys.min()) { byDate[$0] ?? [] }
        XCTAssertEqual([year.start, year.end], [DayKey("2026-01-01")!, DayKey("2026-12-31")!])
        XCTAssertEqual(year.series.map(\.label), Dates.monthsShort)
        XCTAssertEqual(year.weekdays.map(\.day), ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        XCTAssertNil(year.previous)

        // The request carries the period's days as the server reads them.
        let json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(input)) as! [String: Any]
        XCTAssertEqual(json["start"] as? String, "2026-11-09")
        XCTAssertEqual(json["end"] as? String, "2026-11-15")
    }

    /// The demo answers as the server does: a week's summary waits for 8 tasks done, is kept for the week, and the next
    /// one waits for 8 more.
    func testTheDemoKeepsAWeeksSummaryAndWaitsForMore() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        var tasks: [TaskItem] = []
        func finish(_ n: Int) async throws {
            for _ in 0..<n {
                let t = TaskItem(id: TaskItem.newID(), date: today, title: "Task \(tasks.count + 1)", notes: "", done: true, createdAt: "x", updatedAt: "x")
                try await backend.createTask(t, stepId: nil)
                tasks.append(t)
            }
        }
        func input() -> SummaryInput {
            Stats.summaryInput(.week, offset: 0, today: today, firstDay: today) { day in tasks.filter { $0.date == day } }
        }

        try await finish(5)
        do {
            _ = try await backend.summarize(input())
            XCTFail("A week with 5 done isn't ready")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 5, need: 8))
        }
        let before = try await backend.summaryState(period: .week, start: today)
        XCTAssertNil(before.current)
        XCTAssertNil(before.since)

        try await finish(3)
        let answer = try await backend.summarize(input())
        let saved = try XCTUnwrap(answer.saved)
        XCTAssertEqual(saved.done, 8)
        XCTAssertEqual([saved.start, saved.end], [today, today.adding(days: 6)])
        XCTAssertEqual(saved.label, "Dec 7 – 13")

        let after = try await backend.summaryState(period: .week, start: today)
        XCTAssertEqual(after.current?.id, saved.id)
        XCTAssertEqual(after.since, 8)
        XCTAssertEqual(after.total, 1)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 8, since: after.since), 8)
        do {
            _ = try await backend.summarize(input())
            XCTFail("The next summary waits for 8 more")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 8, need: 16))
        }

        let states = try await backend.summaryStates(["week:2026-12-07", "month:2026-12-01"])
        XCTAssertEqual(states["week:2026-12-07"]?.current?.id, saved.id)
        XCTAssertNil(states["month:2026-12-01"]?.current)
        XCTAssertEqual(states["month:2026-12-01"]?.total, 1)
    }

    func testTheBookKeepsWhatTheServerSays() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let book = SummaryBook()
        await book.preload(backend, account: "a", periods: [(.week, today), (.month, today.startOfMonth)])
        XCTAssertEqual(book.states[SummaryBook.key(account: "a", period: .week, start: today)], SummaryState(current: nil, since: nil, total: 0))
        XCTAssertNotNil(book.states["a:month:2026-12-01"])
        let loaded = await book.load(backend, account: "a", period: .year, start: DayKey("2026-01-01")!)
        XCTAssertTrue(loaded)
        XCTAssertNotNil(book.states["a:year:2026-01-01"])
    }
}
