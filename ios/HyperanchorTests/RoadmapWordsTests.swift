import XCTest
@testable import Hyperanchor

/// What the Roadmap says, word for word as the web says it (src/components/roadmap/words.ts on the same data).
final class RoadmapWordsTests: XCTestCase {
    private let W = RoadmapFixture.A
    private let T = RoadmapFixture.TODAY

    override func setUp() {
        super.setUp()
        DayKey.weekStart = 1
    }

    func testDaysAreSaidFromToday() {
        XCTAssertEqual([0, 1, -1, 4, -12, 400].map { RoadmapWords.relDay(T + $0, now: T) },
                       ["Today", "Tomorrow", "Yesterday", "In 4 days", "12 days ago", "In 400 days"])
    }

    /// The bar names the days in view: days for a few weeks, months for more, years when they differ.
    func testTheDaysInView() {
        let cases: [(Double, Double, String)] = [
            (20790.8, 20803.7, "Dec 3 – 16"),
            (20750.5, 20790, "Oct 24 – Dec 2"),
            (20694, 20834, "Aug 2026 – Jan 2027"),
            (20774, 21094, "Nov 2026 – Oct 2027"),
            (20804, 20834, "Dec 17 – Jan 15, 2027"),
            (20814, 20814, ""),
            (20800.4, 20830.6, "Dec 13 – Jan 12, 2027"),
            (20812, 20880, "Dec 2026 – Mar 2027"),
        ]
        for (a, b, want) in cases { XCTAssertEqual(RoadmapWords.spanLabel(a, b, now: T), want, "\(a)…\(b)") }
    }

    func testAGoalsDate() {
        XCTAssertEqual(RoadmapWords.dueLine(W, "g1", today: RoadmapFixture.today), "Due Apr 30, 2027 · 144 days left")
        XCTAssertEqual(RoadmapWords.dueLine(W, "g2", today: RoadmapFixture.today), "Due Feb 28, 2027 · 83 days left")
        XCTAssertEqual(RoadmapWords.dueLine(W, "g3", today: RoadmapFixture.today), "Due ~ May · 175 days left")
        XCTAssertEqual(RoadmapWords.dueLine(W, "g4", today: RoadmapFixture.today), "Reached Nov 28")
        XCTAssertEqual(RoadmapWords.dueLine(W, "g5", today: RoadmapFixture.today), "No rush")
        XCTAssertEqual(RoadmapWords.dueLine(W, "g6", today: RoadmapFixture.today), "Due Dec 1 · Overdue")
        XCTAssertEqual(RoadmapWords.dueLine(W, "nope", today: RoadmapFixture.today), "")
    }

    private func card(_ kind: RoadmapPick.Stretch.Kind, _ a: Int, _ b: Int, _ over: String, _ title: String, _ sum: String,
                      file: StaticString = #filePath, line: UInt = #line) {
        let c = RoadmapWords.card(W, RoadmapPick.Stretch(kind: kind, a: a, b: b))
        XCTAssertEqual([c.over, c.title, c.sum], [over, title, sum], file: file, line: line)
    }

    /// The card for a stretch under the pointer: what it is, and what it held in a few words.
    func testAStretchInAFewWords() {
        card(.day, 20794, 20795, "Today", "Monday, December 7", "2 of 6 done · effort 3")
        card(.day, 20793, 20794, "Yesterday", "Sunday, December 6", "4 done · effort 11")
        card(.day, 20798, 20799, "In 4 days", "Friday, December 11", "A free day")
        card(.day, 20799, 20800, "In 5 days", "Saturday, December 12", "A free day")
        card(.day, 20733, 20734, "61 days ago", "Wednesday, October 7", "4 done · effort 9")
        card(.week, 20794, 20801, "Week 50 · this week", "Dec 7 – 13", "2 done · effort 3 · 7 to go")
        card(.week, 20787, 20794, "Week 49", "Nov 30 – Dec 6", "16 done · effort 37 · 1 left open")
        card(.week, 20815, 20822, "Week 53", "Dec 28 – Jan 3, 2027", "2 planned")
        card(.week, 20725, 20732, "Week 40", "Sep 29 – Oct 5", "A quiet week")
        card(.month, 20788, 20819, "2026 · this month", "December", "16 done · effort 36 · 11 to go · 1 left open")
        card(.month, 20819, 20850, "2027", "January", "8 planned")
        card(.month, 20727, 20758, "2026", "October", "52 done · effort 116 · 5 left open")
        card(.month, 21000, 21031, "2027", "July", "A free month")
    }
}
