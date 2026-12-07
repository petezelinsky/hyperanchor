import XCTest
@testable import Hyperanchor

/// What the Roadmap says, word for word as the web says it (src/components/roadmap/words.ts on the same data).
final class RoadmapWordsTests: XCTestCase {
    private struct Fixture: Decodable {
        let words: Words
    }

    private struct Words: Decodable {
        let relDays: [RelDay]
        let spans: [Span]
        let dues: [Due]
        let cards: [Card]
    }

    private struct RelDay: Decodable {
        let days: Int
        let said: String
    }

    private struct Span: Decodable {
        let a: Double
        let b: Double
        let said: String
    }

    private struct Due: Decodable {
        let goal: String
        let said: String
    }

    private struct Card: Decodable {
        let stretch: RoadmapPick.Stretch
        let over: String
        let title: String
        let sum: String

        private enum Key: String, CodingKey { case over, title, sum }

        init(from decoder: Decoder) throws {
            stretch = try RoadmapFixture.Stretch(from: decoder).stretch
            let c = try decoder.container(keyedBy: Key.self)
            over = try c.decode(String.self, forKey: .over)
            title = try c.decode(String.self, forKey: .title)
            sum = try c.decode(String.self, forKey: .sum)
        }
    }

    private static let F = RoadmapFixture.read(Fixture.self).words
    private let W = RoadmapFixture.A
    private let T = RoadmapFixture.TODAY

    override func setUp() {
        super.setUp()
        DayKey.weekStart = RoadmapFixture.weekStart
    }

    func testDaysAreSaidFromToday() {
        XCTAssertFalse(Self.F.relDays.isEmpty)
        for want in Self.F.relDays { XCTAssertEqual(RoadmapWords.relDay(T + want.days, now: T), want.said, "today \(want.days > 0 ? "+" : "")\(want.days)") }
    }

    /// The bar names the days in view: days for a few weeks, months for more, years when they differ.
    func testTheDaysInView() {
        XCTAssertFalse(Self.F.spans.isEmpty)
        for want in Self.F.spans { XCTAssertEqual(RoadmapWords.spanLabel(want.a, want.b, now: T), want.said, "\(want.a)…\(want.b)") }
    }

    func testAGoalsDate() {
        XCTAssertFalse(Self.F.dues.isEmpty)
        for want in Self.F.dues { XCTAssertEqual(RoadmapWords.dueLine(W, want.goal, today: RoadmapFixture.today), want.said, want.goal) }
    }

    /// The card for a stretch under the pointer: what it is, and what it held in a few words.
    func testAStretchInAFewWords() {
        XCTAssertFalse(Self.F.cards.isEmpty)
        for want in Self.F.cards {
            let c = RoadmapWords.card(W, want.stretch)
            XCTAssertEqual([c.over, c.title, c.sum], [want.over, want.title, want.sum], "\(want.stretch.kind) \(want.stretch.a)…\(want.stretch.b)")
        }
    }
}
