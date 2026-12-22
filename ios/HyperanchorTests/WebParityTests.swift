import XCTest
@testable import Hyperanchor

/// The Swift ports of src/lib/dates.ts, tasks.ts and stats.ts, and of Usage's sums and scale (src/components/usage.ts),
/// must agree with the web exactly.
/// Expected values come from running the web code: `node scripts/ios-fixtures.mjs`.
final class WebParityTests: XCTestCase {
    struct Fixtures: Decodable {
        struct Scenario: Decodable {
            struct BoundsJSON: Decodable { let start: String; let end: String; let days: Int }
            struct SummaryJSON: Decodable {
                let completed: Int, planned: Int, rate: Double?, elapsedDays: Int, activeDays: Int, avg: Double
                let best: String?, open: [String], upcoming: Int
            }
            struct WeekdayJSON: Decodable { let index: Int, done: Int, planned: Int, days: Int, avg: Double, rate: Double? }
            struct MonthJSON: Decodable { let month: Int, done: Int, planned: Int, rate: Double?, activeDays: Int, elapsedDays: Int }
            struct Labels: Decodable { let avg: String; let rate: String? }
            let weekStart: Int, today: String, period: String, offset: Int
            let bounds: BoundsJSON
            let range: [String]
            let summary: SummaryJSON
            let weekday: [WeekdayJSON]
            let months: [MonthJSON]?
            let labels: Labels
        }
        struct DateCase: Decodable {
            let key: String, startOfWeek: String, dow: Int, long: String, medium: String, short: String
            let relative: String?, plus40: String, minus400: String
        }
        struct Grid: Decodable { let year: Int, month: Int, start: String, rows: Int, end: String }
        struct RangeCase: Decodable { let start: String, end: String, label: String }
        struct Match: Decodable { let query: String; let ids: [String] }
        struct Numbers: Decodable {
            let niceMax: [[Double]]
            let fmt1: [[Value]]
            let pct: [[Value]]
            let toFixed0: [[Value]]
        }
        enum Value: Decodable {
            case number(Double), string(String)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let d = try? c.decode(Double.self) { self = .number(d) } else { self = .string(try c.decode(String.self)) }
            }
            var number: Double { if case .number(let d) = self { d } else { .nan } }
            var string: String { if case .string(let s) = self { s } else { "" } }
        }
        struct UsageCase: Decodable {
            struct Figures: Decodable { let average: Int, week: Int, busiest: Usage.Day?, active: Int, requests: Int }
            let limit: Int
            let days: [Usage.Day]
            let bars: [Double]
            let line: Double
            let figures: Figures
        }
        let tasks: [TaskItem]
        let scenarios: [Scenario]
        let dates: [DateCase]
        let grids: [Grid]
        let ranges: [RangeCase]
        let sortSample: [TaskItem]
        let sorting: [String: [String]]
        let matching: [Match]
        let numbers: Numbers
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

    func testAnalyticsMatchTheWeb() {
        let byDateMap = Dictionary(grouping: Self.fixtures.tasks.sorted(by: TaskSorting.addedBefore), by: \.date)
        let byDate = { (d: DayKey) in byDateMap[d] ?? [] }
        XCTAssertFalse(Self.fixtures.scenarios.isEmpty)
        XCTAssertEqual(Set(Self.fixtures.scenarios.map(\.weekStart)), [0, 1], "weeks starting on Monday and on Sunday")
        defer { DayKey.weekStart = 1 }
        for s in Self.fixtures.scenarios {
            DayKey.weekStart = s.weekStart
            let name = "\(s.period) \(s.offset) @ \(s.today), weeks from \(s.weekStart == 0 ? "Sunday" : "Monday")"
            let period = Stats.Period(rawValue: s.period)!
            let today = key(s.today)
            let b = Stats.bounds(period, offset: s.offset, today: today)
            XCTAssertEqual(b, Stats.Bounds(start: key(s.bounds.start), end: key(s.bounds.end), days: s.bounds.days), name)
            let range = Stats.range(period, offset: s.offset, today: today)
            XCTAssertEqual([range.lowerBound.description, range.upperBound.description], s.range, name)

            let days = Stats.dayStats(b, today: today, byDate: byDate)
            let sum = Stats.summarize(days)
            XCTAssertEqual(sum.completed, s.summary.completed, name)
            XCTAssertEqual(sum.planned, s.summary.planned, name)
            XCTAssertEqual(sum.rate, s.summary.rate, name)
            XCTAssertEqual(sum.elapsedDays, s.summary.elapsedDays, name)
            XCTAssertEqual(sum.activeDays, s.summary.activeDays, name)
            XCTAssertEqual(sum.avg, s.summary.avg, accuracy: 1e-12, name)
            XCTAssertEqual(sum.best?.key.description, s.summary.best, name)
            XCTAssertEqual(sum.open.map(\.task.id), s.summary.open, name)
            XCTAssertEqual(sum.upcoming, s.summary.upcoming, name)

            for (w, e) in zip(Stats.weekdayStats(days), s.weekday) {
                XCTAssertEqual([w.index, w.done, w.planned, w.days], [e.index, e.done, e.planned, e.days], name)
                XCTAssertEqual(w.avg, e.avg, accuracy: 1e-12, name)
                XCTAssertEqual(w.rate, e.rate, name)
            }
            if let months = s.months {
                for (m, e) in zip(Stats.monthStats(days), months) {
                    XCTAssertEqual([m.month, m.done, m.planned, m.activeDays, m.elapsedDays], [e.month, e.done, e.planned, e.activeDays, e.elapsedDays], name)
                    XCTAssertEqual(m.rate, e.rate, name)
                }
            }
            XCTAssertEqual(Stats.fmt1(sum.avg), s.labels.avg, name)
            XCTAssertEqual(sum.rate.map(Stats.pct), s.labels.rate, name)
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

    func testNumberFormatting() {
        let n = Self.fixtures.numbers
        for pair in n.niceMax { XCTAssertEqual(Stats.niceMax(pair[0]), pair[1], "niceMax \(pair[0])") }
        for pair in n.fmt1 { XCTAssertEqual(Stats.fmt1(pair[0].number), pair[1].string, "fmt1 \(pair[0].number)") }
        for pair in n.pct { XCTAssertEqual(Stats.pct(pair[0].number), pair[1].string, "pct \(pair[0].number)") }
        for pair in n.toFixed0 { XCTAssertEqual(JS.toFixed(pair[0].number, 0), pair[1].string, "toFixed \(pair[0].number)") }
    }
}
