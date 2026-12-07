import XCTest
@testable import Hyperanchor

/// The Roadmap's panel for a goal or a stretch of days, as the web's (`panelOf`, `bars` and `shifted` in
/// src/components/roadmap/words.ts on the same data): how far along, every task with what became of it and its size, the
/// days as bars, and the goal or stretch before and after.
final class RoadmapPanelTests: XCTestCase {
    private struct Fixture: Decodable {
        let panels: [Panel]
    }

    /// A panel: its words (over, title, sum, why, empty), link, meter, rows ("#title|count|now" for a day's or a group's
    /// head, "title:state:goal:note:size" for a task), bars ("label/open/done/flags": t done on top, e an empty day, n today)
    /// and their tips, and where the arrows lead.
    private struct Panel: Decodable {
        let name: String
        let pick: RoadmapFixture.Pick
        let head: [String]
        let link: Link?
        let meter: Meter?
        let rows: [String]
        let bars: [String]
        let tips: [String]
        let earlier: RoadmapFixture.Pick?
        let later: RoadmapFixture.Pick?
    }

    /// Where the panel's title leads: {"goal": "g1"} or {"day": "2026-12-07"}.
    private struct Link: Decodable {
        let link: RoadmapPanel.Link

        private enum Key: String, CodingKey { case goal, day }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            if let goal = try c.decodeIfPresent(String.self, forKey: .goal) { link = .goal(goal) } else { link = .day(try c.decode(DayKey.self, forKey: .day)) }
        }
    }

    private struct Meter: Decodable {
        let pct: Double?
        let m0: String
        let m1: String
    }

    private static let F = RoadmapFixture.read(Fixture.self)
    private let W = RoadmapFixture.A

    override func setUp() {
        super.setUp()
        DayKey.weekStart = RoadmapFixture.weekStart
    }

    /// Goals (steps both ways, nearly there, not started, reached, with no date, overdue) and stretches (today, a day with a
    /// task left open, a free day, the road's first and last days, this week, a quiet week before the road, this month and
    /// one ahead).
    func testThePanels() {
        XCTAssertFalse(Self.F.panels.isEmpty)
        for want in Self.F.panels {
            let at = want.name, pick = want.pick.pick
            let p = RoadmapPanel(pick, world: W, today: RoadmapFixture.today)
            XCTAssertEqual([p.over, p.title, p.sum, p.why, p.empty], want.head, at)
            XCTAssertEqual(p.link, want.link?.link, at + " link")
            XCTAssertEqual(p.meter == nil, want.meter == nil, at + " meter")
            if let m = p.meter, let w = want.meter {
                if let pct = m.pct, let wp = w.pct { XCTAssertEqual(pct, wp, accuracy: 1e-3, at + " pct") } else {
                    XCTAssertEqual(m.pct == nil, w.pct == nil, at + " pct")
                }
                XCTAssertEqual([m.m0, m.m1], [w.m0, w.m1], at + " meter")
            }
            let said = p.rows.map { row -> String in
                switch row {
                case .head(_, let title, let count, let now): return "#\(title)|\(count)|\(now)"
                case .task(let t):
                    let state = t.state == .done ? "done" : t.state == .left ? "left" : "todo"
                    return "\(t.title):\(state):\(t.tag):\(t.note):\(t.size.map { String($0.rawValue) } ?? "-")"
                }
            }
            XCTAssertEqual(said, want.rows, at + " rows")
            XCTAssertEqual(p.bars.map { "\($0.label)/\(Int($0.open))/\(Int($0.done))/\($0.doneOnTop ? "t" : "")\($0.empty ? "e" : "")\($0.now ? "n" : "")" },
                           want.bars, at + " bars")
            XCTAssertEqual(p.bars.map(\.tip), want.tips, at + " tips")
            XCTAssertEqual(RoadmapPanel.shifted(pick, by: -1, world: W), want.earlier?.pick, at + " earlier")
            XCTAssertEqual(RoadmapPanel.shifted(pick, by: 1, world: W), want.later?.pick, at + " later")
        }
    }
}
