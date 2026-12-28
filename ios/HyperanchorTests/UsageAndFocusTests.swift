import SwiftUI
import XCTest
@testable import Hyperanchor

/// The focus timer's arithmetic and the bar's rules, and the Usage page's figures and the day it reads
/// (UsageSheet.tsx).
@MainActor
final class UsageAndFocusTests: XCTestCase {
    // MARK: Focus

    /// A long bar where the page is wide, a short one on a phone; never dots.
    func testTheBarIsAsLongAsThereIsRoomFor() {
        XCTAssertEqual(FocusWhere.marks(barWidth: 800), .bar(width: 96))
        XCTAssertEqual(FocusWhere.marks(barWidth: 480), .bar(width: 96))
        XCTAssertEqual(FocusWhere.marks(barWidth: 402), .bar(width: 40))
        XCTAssertEqual(FocusWhere.marks(barWidth: 320), .bar(width: 40))
    }

    func testARoundRunsDownAndCanBeMadeLongerOrShorter() throws {
        let clock = FocusClock()
        XCTAssertFalse(clock.running)
        XCTAssertEqual(clock.left(at: .now), 0)
        clock.start(minutes: 25)
        let start = try XCTUnwrap(clock.started)
        XCTAssertTrue(clock.running)
        XCTAssertEqual(clock.total, 1500)
        XCTAssertEqual(clock.left(at: start), 1500, accuracy: 0.0001)
        XCTAssertEqual(clock.minutesLeft(at: start.addingTimeInterval(60)), 24, accuracy: 0.0001)
        XCTAssertEqual(clock.left(at: start.addingTimeInterval(2000)), 0)
        // Made longer: so many minutes are left from now on, and the round began when it began.
        clock.change(left: 40)
        XCTAssertEqual(clock.started, start)
        XCTAssertEqual(clock.minutesLeft(at: .now), 40, accuracy: 0.05)
        XCTAssertEqual(clock.minutes, 40)
        // Stopping isn't a pause: nothing is left of it, and there is nothing to change.
        clock.stop()
        XCTAssertFalse(clock.running)
        XCTAssertEqual(clock.left(at: .now), 0)
        clock.change(left: 10)
        XCTAssertFalse(clock.running)
    }

    /// Turned by a key, the wheel goes to the next of the usual lengths, from one's own 37 minutes too.
    func testTheNextLength() {
        XCTAssertEqual([25, 37, 60, 180].map { FocusTimer.next($0, up: true) }, [30, 40, 75, 180])
        XCTAssertEqual([25, 37, 75, 5, 3].map { FocusTimer.next($0, up: false) }, [20, 30, 60, 5, 3])
    }

    /// The disc in the bar: full at first, a quarter gone from twelve to three, nothing at the end.
    func testTheDiscGoesClockwise() {
        let box = CGRect(x: 0, y: 0, width: 100, height: 100)
        func has(_ left: Double, _ x: CGFloat, _ y: CGFloat) -> Bool { FocusSign.Slice(left: left).path(in: box).contains(CGPoint(x: x, y: y)) }
        XCTAssertTrue(has(1, 70, 30) && has(1, 70, 70) && has(1, 30, 70) && has(1, 30, 30))
        XCTAssertFalse(has(0.75, 70, 30))
        XCTAssertTrue(has(0.75, 70, 70) && has(0.75, 30, 70) && has(0.75, 30, 30))
        XCTAssertTrue(has(0.25, 30, 30))
        XCTAssertFalse(has(0.25, 70, 70) || has(0.25, 30, 70) || has(0.25, 70, 30))
        XCTAssertTrue(FocusSign.Slice(left: 0).path(in: box).isEmpty)
    }

    func testTheScreenStaysAwakeOnlyWhileARoundRuns() async throws {
        let minute = FocusClock.minute
        defer { FocusClock.minute = minute }
        let clock = FocusClock()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        clock.start(minutes: 25)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        clock.stop()
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        // A round that ends by itself lets it sleep too.
        FocusClock.minute = 0.1
        clock.start(minutes: 1)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        for _ in 0..<100 where !clock.over { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(clock.over)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        clock.stop()
    }

    /// The cards under the top one take its height, and the page is centered by it: that settles at once, wherever on the
    /// screen the deck comes to lie. (Going round and round, it freezes the app.)
    func testTheDeckSettlesWhereverItLies() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let cards = ["Review the design feedback", "Call Mom"].map {
            TaskItem(id: $0, date: DayKey("2026-10-22")!, title: $0, notes: "", done: false, createdAt: "x", updatedAt: "x")
        }
        for size in [DynamicTypeSize.large, .xxLarge, .accessibility5] {
            for third in 0..<40 {
                let deck = DeckCount(cards: cards)
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
                window.rootViewController = UIHostingController(
                    rootView: DeckPage(deck: deck).padding(.bottom, 200 + CGFloat(third) / 3).dynamicTypeSize(size))
                window.isHidden = false
                window.layoutIfNeeded()
                window.isHidden = true
                XCTAssertLessThan(deck.placed, 20, "\(size), \(third) thirds of a point up")
            }
        }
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
        XCTAssertEqual([UsageSummary.tokens(1), UsageSummary.tokens(5400)], ["1 token", "5,400 tokens"])
        XCTAssertEqual([UsageSummary.requests(1), UsageSummary.requests(4)], ["1 request", "4 requests"])
    }

    func testATappedDayStaysUntilItsTappedAgain() {
        var reading = DayReading()
        XCTAssertNil(reading.day)
        reading.press(3)
        XCTAssertEqual(reading.day, 3)
        reading.press(9)
        XCTAssertEqual(reading.day, 9)
        reading.press(9)
        XCTAssertNil(reading.day)
        // A finger held on the chart takes the reading along, and leaves it where it stopped.
        reading.slide(to: 5)
        reading.slide(to: 6)
        XCTAssertEqual(reading.day, 6)
        reading.press(6)
        XCTAssertNil(reading.day)
    }

    func testThePointerReadsADayAndGivesTheTappedOneBack() {
        var reading = DayReading()
        reading.point(at: 2)
        XCTAssertEqual(reading.day, 2)
        reading.leave()
        XCTAssertNil(reading.day)
        // A click keeps the day; others are read over it, and it comes back.
        reading.point(at: 4)
        reading.press(4)
        reading.point(at: 4)
        XCTAssertEqual(reading.day, 4)
        reading.point(at: 7)
        XCTAssertEqual(reading.day, 7)
        reading.leave()
        XCTAssertEqual(reading.day, 4)
        // Let go with the pointer still on it: it isn't read again until the pointer comes back to it.
        reading.point(at: 4)
        reading.press(4)
        reading.point(at: 4)
        XCTAssertNil(reading.day)
        reading.point(at: 5)
        reading.point(at: 4)
        XCTAssertEqual(reading.day, 4)
    }

    func testUsageBeforeItLoads() {
        let s = UsageSummary(usage: nil, days: 14)
        XCTAssertEqual(s.limit, 20_000)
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

/// The deck on a page of its own, in the middle while it fits, as focus has it. It counts how many times the top card was
/// placed, and takes the cards away when that doesn't end.
@MainActor @Observable
private final class DeckCount {
    var cards: [TaskItem]
    @ObservationIgnored var placed = 0

    init(cards: [TaskItem]) { self.cards = cards }
}

private struct DeckPage: View {
    let deck: DeckCount
    @AccessibilityFocusState private var spoken: String?

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                FocusDeck(cards: deck.cards, finishing: nil, sinking: nil, position: "", spoken: $spoken,
                          tick: { _ in }, later: nil, placed: { _ in
                              deck.placed += 1
                              if deck.placed > 100 { deck.cards = [] }
                          })
                    // (the timer under it)
                    .padding(.bottom, 88)
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
        .padding(.top, 99)
    }
}
