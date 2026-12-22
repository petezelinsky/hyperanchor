import XCTest
@testable import Hyperanchor

/// The Swift ports of src/lib/dates.ts, tasks.ts and stats.ts, and of Usage's sums and scale (src/components/usage.ts),
/// must agree with the web exactly.
/// Expected values come from running the web code: `node scripts/ios-fixtures.mjs`.
final class WebParityTests: XCTestCase {
    struct Fixtures: Decodable {
        struct PeriodCase: Decodable {
            let weekStart: Int, today: DayKey, period: Stats.Period, offset: Int
            let start: DayKey, end: DayKey, shift: DayKey, back: Int
        }
        struct DateCase: Decodable {
            let key: String, startOfWeek: String, dow: Int, long: String, medium: String, short: String
            let relative: String?, plus40: String, minus400: String
        }
        struct Grid: Decodable { let year: Int, month: Int, start: String, rows: Int, end: String }
        struct RangeCase: Decodable { let start: String, end: String, label: String }
        struct Match: Decodable { let query: String; let ids: [String] }
        struct UsageCase: Decodable {
            struct Figures: Decodable { let average: Int, week: Int, busiest: Usage.Day?, active: Int, requests: Int }
            let limit: Int
            let days: [Usage.Day]
            let bars: [Double]
            let line: Double
            let figures: Figures
        }
        let periods: [PeriodCase]
        let dates: [DateCase]
        let grids: [Grid]
        let ranges: [RangeCase]
        let sortSample: [TaskItem]
        let sorting: [String: [String]]
        let matching: [Match]
        let usage: [UsageCase]
    }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: WebParityTests.self).url(forResource: "web-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    private func key(_ s: String) -> DayKey { DayKey(s)! }

    func testDates() {
        let today = key("2026-10-22")
        for c in Self.fixtures.dates {
            let d = key(c.key)
            XCTAssertEqual(d.startOfWeek, key(c.startOfWeek), c.key)
            XCTAssertEqual(d.weekday, c.dow, c.key)
            XCTAssertEqual(Dates.long(d), c.long)
            XCTAssertEqual(Dates.medium(d), c.medium)
            XCTAssertEqual(Dates.short(d), c.short)
            XCTAssertEqual(Dates.relative(d, today: today), c.relative, c.key)
            XCTAssertEqual(d.adding(days: 40), key(c.plus40), c.key)
            XCTAssertEqual(d.adding(days: -400), key(c.minus400), c.key)
        }
        for g in Self.fixtures.grids {
            let grid = Dates.monthGrid(year: g.year, month: g.month)
            XCTAssertEqual(grid.start, key(g.start), "\(g.year)-\(g.month)")
            XCTAssertEqual(grid.rows, g.rows, "\(g.year)-\(g.month)")
            XCTAssertEqual(grid.end, key(g.end), "\(g.year)-\(g.month)")
        }
        for r in Self.fixtures.ranges {
            XCTAssertEqual(Dates.range(key(r.start), key(r.end)), r.label)
        }
    }

    func testOrderAndFilter() {
        let sample = Self.fixtures.sortSample
        // The day's own order (the web's default sort; the app has no other).
        let manual = try? XCTUnwrap(Self.fixtures.sorting["manual"])
        XCTAssertEqual(TaskSorting.inOrder(sample).map(\.id), manual)
        for m in Self.fixtures.matching {
            XCTAssertEqual(sample.filter { TaskSorting.matches($0, query: m.query) }.map(\.id), m.ids, "query “\(m.query)”")
        }
    }

    /// Analytics' periods: the days of one, the day a step leads to, and how far back the one with that day in it is.
    func testPeriods() {
        defer { DayKey.weekStart = 1 }
        XCTAssertEqual(Set(Self.fixtures.periods.map(\.weekStart)), [0, 1], "weeks starting on Monday and on Sunday")
        for c in Self.fixtures.periods {
            DayKey.weekStart = c.weekStart
            let name = "\(c.period) \(c.offset) @ \(c.today), weeks from \(c.weekStart == 0 ? "Sunday" : "Monday")"
            XCTAssertEqual(Stats.bounds(c.period, offset: c.offset, today: c.today), Stats.Bounds(start: c.start, end: c.end), name)
            XCTAssertEqual(Stats.shift(c.today, by: c.offset, c.period), c.shift, name)
            XCTAssertEqual(Stats.offset(of: c.shift, c.period, today: c.today), c.back, name)
        }
    }

    func testUsageMatchesTheWeb() {
        XCTAssertFalse(Self.fixtures.usage.isEmpty)
        for c in Self.fixtures.usage {
            let name = "\(c.limit): \(c.days.map(\.tokens))"
            let scale = UsageScale(days: c.days, limit: c.limit)
            XCTAssertEqual(c.days.map { Double(scale.bar($0.tokens)) }, c.bars, name)
            XCTAssertEqual(Double(scale.line), c.line, name)
            // Nothing leaves the chart, however much a day used.
            XCTAssertTrue(c.days.allSatisfy { scale.bar($0.tokens) <= UsageScale.plot }, name)
            XCTAssertTrue((0...UsageScale.plot).contains(scale.line), name)

            let today = Usage.Today(used: c.days.last?.tokens ?? 0, left: 0, limit: c.limit)
            let sums = UsageSummary(usage: Usage(today: today, features: nil, history: c.days), days: c.days.count)
            XCTAssertEqual(sums.limit, c.limit, name)
            XCTAssertEqual(sums.perDay, c.figures.average, name)
            XCTAssertEqual(sums.week, c.figures.week, name)
            XCTAssertEqual(sums.busiest, c.figures.busiest, name)
            XCTAssertEqual(sums.active, c.figures.active, name)
            XCTAssertEqual(sums.requests, c.figures.requests, name)
        }
    }
}
