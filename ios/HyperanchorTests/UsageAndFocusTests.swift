import XCTest
@testable import Hyperanchor

/// The focus timer's arithmetic and the bar's rules (FocusPanel.tsx), and the Usage window's figures (UsageSheet.tsx).
@MainActor
final class UsageAndFocusTests: XCTestCase {
    // MARK: Focus

    func testTheBarSaysAsMuchAsItsWidthAllows() {
        // A wide bar: dots for up to a dozen tasks, then a long bar.
        XCTAssertEqual(FocusWhere.marks(total: 12, barWidth: 480), .dots)
        XCTAssertEqual(FocusWhere.marks(total: 13, barWidth: 800), .bar(width: 96))
        // A phone's: dots for up to five, then a short bar…
        XCTAssertEqual(FocusWhere.marks(total: 5, barWidth: 402), .dots)
        XCTAssertEqual(FocusWhere.marks(total: 6, barWidth: 402), .bar(width: 40))
        XCTAssertEqual(FocusWhere.marks(total: 6, barWidth: 380), .bar(width: 40))
        // …and none on the narrowest (the SE), where "3 of 7" says it alone.
        XCTAssertEqual(FocusWhere.marks(total: 6, barWidth: 375), .none)
        XCTAssertEqual(FocusWhere.marks(total: 4, barWidth: 320), .dots)
    }

    func testTheLineGoesRoundAsTheTimeGoes() {
        let clock = FocusClock()
        XCTAssertFalse(clock.running)
        XCTAssertEqual(clock.share(at: .now), 0)
        clock.start(minutes: 25)
        let start = try! XCTUnwrap(clock.started)
        XCTAssertTrue(clock.running)
        XCTAssertEqual(clock.total, 1500)
        XCTAssertEqual(clock.share(at: start), 0, accuracy: 0.0001)
        XCTAssertEqual(clock.share(at: start.addingTimeInterval(750)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(clock.share(at: start.addingTimeInterval(2000)), 1)
        XCTAssertEqual(clock.left(at: start.addingTimeInterval(60)), 1440, accuracy: 0.0001)
        // Stopping isn't a pause: the next round starts from the full length.
        clock.stop()
        XCTAssertFalse(clock.running)
        XCTAssertEqual(clock.share(at: .now), 0)
        XCTAssertEqual(clock.left(at: .now), 1500)
    }

    func testTheClockTicksOnTheRoundsWholeSeconds() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let ticks = Array(FocusSeconds(start: start).entries(from: start.addingTimeInterval(2.4), mode: .normal).prefix(3))
        XCTAssertEqual(ticks, [start.addingTimeInterval(2), start.addingTimeInterval(3), start.addingTimeInterval(4)])
        // At rest: one moment, and nothing after it.
        let rest = Array(FocusSeconds(start: nil).entries(from: start, mode: .normal).prefix(3))
        XCTAssertEqual(rest, [start])
    }

    // MARK: Usage

    func testUsageFiguresAsTheWebSumsThem() {
        let days = [0, 3120, 0, 5400, 2210, 8960, 0, 0, 4300, 1250, 6800, 15_000, 2900, 1840].enumerated().map { i, tokens in
            Usage.Day(day: "2026-11-\(String(format: "%02d", 24 + min(i, 6)))", tokens: tokens, requests: tokens == 0 ? 0 : tokens / 1400 + 1)
        }
        let usage = Usage(today: .init(used: 1840, left: 13_160, limit: 15_000), features: nil, history: days)
        let s = UsageSummary(usage: usage, days: 14)
        XCTAssertEqual(s.limit, 15_000)
        XCTAssertEqual(s.share, 1840.0 / 15_000, accuracy: 0.0001)
        // Math.round(51780 / 14) = 3699 (3698.57…)
        XCTAssertEqual(s.perDay, 3699)
        // The last seven: 0 + 4300 + 1250 + 6800 + 15000 + 2900 + 1840
        XCTAssertEqual(s.week, 32_090)
        XCTAssertEqual(s.busiest?.tokens, 15_000)
        XCTAssertEqual(s.active, 10)
        XCTAssertEqual(s.requests, days.reduce(0) { $0 + $1.requests })
        XCTAssertEqual(UsageSummary.count(13_160), "13,160")
        XCTAssertEqual(UsageSummary.dayLabel("2026-11-30"), "Nov 30")
    }

    func testUsageBeforeItLoads() {
        let s = UsageSummary(usage: nil, days: 14)
        XCTAssertEqual(s.limit, 15_000)
        XCTAssertEqual(s.share, 0)
        XCTAssertNil(s.busiest)
        XCTAssertEqual(s.active, 0)
    }

    func testTheDemoKeepsTwoWeeksOfUsageTodayLast() async throws {
        let backend = DemoBackend(today: DayKey("2026-12-07")!, latency: .zero)
        let usage = try await backend.usage(history: 14)
        XCTAssertEqual(usage.history?.count, 14)
        XCTAssertEqual(usage.history?.last?.tokens, usage.today.used)
    }

    @MainActor
    func testTheFocusLengthIsKeptAsTheWebKeepsIt() {
        let defaults = UserDefaults(suiteName: "focus-tests")!
        for (kept, read) in [(1, 1), (90, 90), (180, 180), (0, 25), (181, 25)] {
            defaults.set(kept, forKey: "focusMinutes")
            XCTAssertEqual(Preferences(defaults: defaults).focusMinutes, read, "\(kept) minutes")
        }
        defaults.removePersistentDomain(forName: "focus-tests")
    }
}
