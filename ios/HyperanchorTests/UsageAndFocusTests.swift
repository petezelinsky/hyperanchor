import AVFoundation
import SwiftUI
import XCTest
@testable import Hyperanchor

/// The focus timer's arithmetic and the bar's rules (FocusPanel.tsx), and the Usage page's figures and the day it reads
/// (UsageSheet.tsx).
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
        XCTAssertEqual(clock.left(at: start.addingTimeInterval(60), picked: 25), 1440, accuracy: 0.0001)
        // A length picked meanwhile is for the next round.
        XCTAssertEqual(clock.left(at: start.addingTimeInterval(60), picked: 45), 1440, accuracy: 0.0001)
        // Stopping isn't a pause: the next round starts from the full length.
        clock.stop()
        XCTAssertFalse(clock.running)
        XCTAssertEqual(clock.share(at: .now), 0)
        XCTAssertEqual(clock.left(at: .now, picked: 25), 1500)
    }

    func testAtRestTheClockShowsTheLengthPicked() {
        let clock = FocusClock()
        // Before the first round…
        XCTAssertEqual(clock.left(at: .now, picked: 45), 2700)
        XCTAssertEqual(clock.left(at: .now, picked: 10), 600)
        // …and after one of another length.
        clock.start(minutes: 25)
        clock.stop()
        XCTAssertEqual(clock.left(at: .now, picked: 37), 2220)
        XCTAssertEqual(clock.left(at: .now, picked: 180), 10_800)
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

    func testTheLineRunsOnTheCardsOwnEdge() throws {
        let size = CGSize(width: 361, height: 148)
        let line = FocusFuse.edge(of: size)
        func place(_ share: CGFloat) throws -> CGPoint { try XCTUnwrap(line.trimmedPath(from: 0, to: share).currentPoint) }
        // It sets off from the middle of the top and goes clockwise: the right side, the middle of the bottom, the left.
        XCTAssertEqual(try place(0.0001).x, 180.5, accuracy: 0.2)
        XCTAssertEqual(try place(0.0001).y, 0.5, accuracy: 0.01)
        XCTAssertEqual(try place(0.25).x, 360.5, accuracy: 0.01)
        XCTAssertEqual(try place(0.5).x, 180.5, accuracy: 0.2)
        XCTAssertEqual(try place(0.5).y, 147.5, accuracy: 0.01)
        XCTAssertEqual(try place(0.75).x, 0.5, accuracy: 0.01)
        // All the way it is on the card's hairline, corners included.
        let hairline = FocusCardFace.shape.inset(by: 0.5).path(in: CGRect(origin: .zero, size: size))
        let along = (1...4000).compactMap { hairline.trimmedPath(from: 0, to: CGFloat($0) / 4000).currentPoint }
        for step in 1...200 {
            let point = try place(CGFloat(step) / 200)
            let gap = along.map { hypot($0.x - point.x, $0.y - point.y) }.min() ?? .infinity
            XCTAssertLessThan(gap, 0.15, "\(point) is off the edge")
        }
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

    func testTheTapeStandsOnWholeMinutes() {
        XCTAssertEqual(TapeView.range, 1...180)
        for width: CGFloat in [260, 353] {
            for minute in [1, 25, 37, 180] {
                XCTAssertEqual(TapeView.minute(at: TapeView.offset(of: minute, width: width), width: width), minute)
            }
            // Between two ticks, the nearer; past an end, the last.
            let place = TapeView.offset(of: 37, width: width)
            XCTAssertEqual(TapeView.minute(at: place + 0.4 * TapeView.gap, width: width), 37)
            XCTAssertEqual(TapeView.minute(at: place + 0.6 * TapeView.gap, width: width), 38)
            XCTAssertEqual(TapeView.minute(at: -10_000, width: width), 1)
            XCTAssertEqual(TapeView.minute(at: 10_000, width: width), 180)
        }
    }

    func testTheTimersWords() {
        // The menu names a length of the person's own; the six on offer are lines of their own.
        XCTAssertEqual(FocusTimer.lengths, [5, 10, 15, 25, 45, 60])
        XCTAssertEqual(FocusTimer.own(25), "Custom…")
        XCTAssertEqual(FocusTimer.own(37), "Custom: 37 min")
        XCTAssertEqual(FocusTimer.own(1), "Custom: 1 min")
        XCTAssertEqual(FocusTimer.up(25), "25 minutes are up")
        XCTAssertEqual(FocusTimer.up(1), "1 minute is up")
    }

    func testTheChimeLeavesTheMusicAlone() async {
        await Chime.shared.make()
        XCTAssertEqual(AVAudioSession.sharedInstance().category, .ambient)
        XCTAssertTrue(AVAudioSession.sharedInstance().categoryOptions.contains(.mixWithOthers))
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
    @State private var clock = FocusClock()
    @AccessibilityFocusState private var spoken: String?

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                FocusDeck(cards: deck.cards, finishing: nil, sinking: nil, clock: clock, position: "", spoken: $spoken,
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
