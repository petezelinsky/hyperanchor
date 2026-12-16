import XCTest
@testable import Hyperanchor

// The expected values come from the web's own Goals page (src/components/goals/grid.ts, latestReached in
// src/lib/goals.ts): `node scripts/ios-fixtures.mjs` runs it in node and writes Fixtures/web-goals.json. Re-run it after
// changing either.

final class GoalGridTests: XCTestCase {
    private struct Fixture: Decodable {
        /// [span, cols, w, h, k]
        let grids: [[Double]]
        /// [width, k]
        let rails: [[Double]]
        /// [i, key, cards, tiles, cols, to]
        let steps: [[Step]]
        let reached: [Goal]
        let order: [String]
    }

    private enum Step: Decodable {
        case int(Int), key(String)

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Int.self) { self = .int(n) } else { self = .key(try c.decode(String.self)) }
        }

        var int: Int { if case .int(let n) = self { n } else { -1 } }
        var key: String { if case .key(let k) = self { k } else { "" } }
    }

    private static let fixture: Fixture = {
        guard let url = Bundle(for: GoalGridTests.self).url(forResource: "web-goals", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { fatalError("No Fixtures/web-goals.json: run node scripts/ios-fixtures.mjs") }
        return try! JSONDecoder().decode(Fixture.self, from: data)
    }()

    func testTheGridIsTheWebsAtEveryWidth() {
        XCTAssertGreaterThan(Self.fixture.grids.count, 200)
        for row in Self.fixture.grids {
            let g = GoalGrid.grid(row[0])
            XCTAssertEqual(g.cols, Int(row[1]), "columns across \(row[0])")
            XCTAssertEqual(g.w, row[2], accuracy: 1e-9, "a card's width across \(row[0])")
            XCTAssertEqual(g.h, row[3], accuracy: 1e-9, "a card's height across \(row[0])")
            XCTAssertEqual(g.k, row[4], accuracy: 1e-9, "a card's size across \(row[0])")
        }
    }

    func testTheRowsCardIsTheWebsAtEveryWidth() {
        for row in Self.fixture.rails {
            XCTAssertEqual(GoalGrid.railScale(row[0]), row[1], accuracy: 1e-9, "the row's card at \(row[0])")
        }
    }

    func testTheArrowsGoWhereTheWebsGo() {
        XCTAssertGreaterThan(Self.fixture.steps.count, 1000)
        for s in Self.fixture.steps {
            guard let key = GoalGrid.Arrow(rawValue: s[1].key) else { return XCTFail("key \(s[1].key)") }
            XCTAssertEqual(GoalGrid.step(s[0].int, key, cards: s[2].int, tiles: s[3].int, cols: s[4].int), s[5].int,
                           "\(s[1].key) from \(s[0].int), \(s[2].int) cards, \(s[3].int) tiles, \(s[4].int) columns")
        }
    }

    func testTheShelfPutsTheLatestFirst() {
        XCTAssertEqual(Self.fixture.reached.sorted(by: GoalMath.latestReached).map(\.id), Self.fixture.order)
    }
}
