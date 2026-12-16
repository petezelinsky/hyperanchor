import XCTest
@testable import Hyperanchor

/// The Usage window's sums against the web's usage.ts: the expected values below are what `chartScale` and
/// `usageFigures` give for the same days.
final class UsageChartTests: XCTestCase {
    private static let fortnight: [UsageChart.Day] = [
        ("2026-11-20", 3100, 2), ("2026-11-21", 0, 0), ("2026-11-22", 1200, 1), ("2026-11-23", 6400, 4),
        ("2026-11-24", 3600, 3), ("2026-11-25", 8800, 5), ("2026-11-26", 0, 0), ("2026-11-27", 2500, 2),
        ("2026-11-28", 0, 0), ("2026-11-29", 2700, 2), ("2026-11-30", 14145, 9), ("2026-12-01", 4300, 3),
        ("2026-12-02", 7200, 6), ("2026-12-03", 6840, 6),
    ].map { UsageChart.Day(day: $0.0, tokens: $0.1, requests: $0.2) }

    func testBarsAgainstTheAllowance() {
        let days = Self.fortnight
        let scale = UsageChart.scale(days, limit: 15000)
        XCTAssertEqual(days.map { scale.bar($0.tokens) }, [27, 0, 11, 56, 32, 77, 0, 22, 0, 24, 124, 38, 63, 60])
        XCTAssertEqual(scale.line, 0)
    }

    func testADayPastTheAllowanceSetsTheScale() {
        let days = Array(Self.fortnight.prefix(13)) + [UsageChart.Day(day: "2026-12-03", tokens: 21000, requests: 11)]
        let scale = UsageChart.scale(days, limit: 15000)
        XCTAssertEqual(days.map { scale.bar($0.tokens) }, [19, 0, 8, 40, 23, 55, 0, 16, 0, 17, 89, 27, 45, 132])
        XCTAssertEqual(scale.line, 38)
        let figures = UsageChart.figures(days)
        XCTAssertEqual(figures.average, 5353)
        XCTAssertEqual(figures.week, 51845)
        XCTAssertEqual(figures.busiest?.day, "2026-12-03")
    }

    func testSmallestBarsAndHalves() {
        XCTAssertEqual(UsageChart.scale([], limit: 15000).bar(1), 2)
        XCTAssertEqual(UsageChart.scale([], limit: 264).bar(5), 3)
        XCTAssertEqual(UsageChart.scale([], limit: 15000).line, 0)
    }

    func testFigures() {
        let figures = UsageChart.figures(Self.fortnight)
        XCTAssertEqual(figures.average, 4342)
        XCTAssertEqual(figures.week, 37685)
        XCTAssertEqual(figures.busiest, UsageChart.Day(day: "2026-11-30", tokens: 14145, requests: 9))
        XCTAssertEqual(figures.active, 11)
        XCTAssertEqual(figures.requests, 43)
    }

    func testFiguresOfNothingAndOfEquals() {
        XCTAssertEqual(UsageChart.figures([]), UsageChart.Figures(average: 0, week: 0, busiest: nil, active: 0, requests: 0))
        let equals = [UsageChart.Day(day: "a", tokens: 5, requests: 1), UsageChart.Day(day: "b", tokens: 5, requests: 1)]
        XCTAssertEqual(UsageChart.figures(equals).busiest?.day, "a")
    }

    func testWords() {
        XCTAssertEqual(UsageChart.count(8160), "8,160")
        XCTAssertEqual(UsageChart.tokens(1), "1 token")
        XCTAssertEqual(UsageChart.tokens(14145), "14,145 tokens")
        XCTAssertEqual(UsageChart.requests(43), "43 requests")
        XCTAssertEqual(UsageChart.label("2026-11-20"), "Nov 20")
    }
}
