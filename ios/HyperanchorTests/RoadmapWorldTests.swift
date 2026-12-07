import XCTest
@testable import Hyperanchor

// The expected values in the Roadmap tests come from the web's own Roadmap (src/components/roadmap/world.ts, draw.ts,
// engine.ts, words.ts): `node scripts/ios-fixtures.mjs` runs it in node on the data in Fixtures/web-roadmap.json and
// writes what the web makes of that data next to it. Re-run it after changing the web's Roadmap.

/// The data the Roadmap tests share, read from Fixtures/web-roadmap.json: ten weeks of done tasks and two hundred days of
/// planned ones around Monday, December 7, 2026, with six goals (one reached, one overdue, one with no date) (A); a road
/// crowded with eight goals (MANY); a road whose next step is one the AI suggested (STEPS); and the road with no goals
/// at all (NONE). Each test file reads the parts of the file it checks.
enum RoadmapFixture {
    private static let json: Data = {
        guard let url = Bundle(for: RoadmapWorldTests.self).url(forResource: "web-roadmap", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { fatalError("No Fixtures/web-roadmap.json: run node scripts/ios-fixtures.mjs") }
        return data
    }()

    /// The parts of the file a test reads (JSON keys it doesn't name are passed over).
    static func read<Part: Decodable>(_: Part.Type) -> Part {
        do { return try JSONDecoder().decode(Part.self, from: json) } catch {
            fatalError("Fixtures/web-roadmap.json doesn't read as the tests expect (run node scripts/ios-fixtures.mjs): \(error)")
        }
    }

    /// The tasks, goals and steps of a world, as the API sends them.
    private struct Source: Decodable {
        let tasks: [TaskItem]
        let goals: [Goal]
        let steps: [GoalStep]
    }

    private struct Base: Decodable {
        let today: DayKey
        let weekStart: Int
        let worlds: [String: Source]
    }

    private static let base = read(Base.self)
    static let today = base.today
    static let TODAY = today.ordinal
    /// The first day of the week the web's numbers were made with (1: Monday).
    static let weekStart = base.weekStart

    private static let worlds = base.worlds.mapValues { RoadmapWorld(.init(today: today, tasks: $0.tasks, goals: $0.goals, steps: $0.steps)) }

    static func world(_ name: String) -> RoadmapWorld {
        guard let W = worlds[name] else { fatalError("Fixtures/web-roadmap.json has no world \(name)") }
        return W
    }

    static let A = world("A")
    static let MANY = world("MANY")
    static let STEPS = world("STEPS")
    static let NONE = world("NONE")

    /// The web's measure in node: 7.5 points a character, whatever the font.
    static func measure(_ s: String, _ font: RoadmapScene.Font) -> Double { Double(s.count) * 7.5 }

    /// A view as the file writes it: {"z": 144, "cy": -63.2561}.
    struct View: Decodable, Sendable {
        let z: Double
        let cy: Double

        var view: RoadmapView { RoadmapView(z: z, cy: cy) }
    }

    /// A stretch of days as the file writes it: {"kind": "week", "a": 20794, "b": 20801}.
    struct Stretch: Decodable, Sendable {
        let stretch: RoadmapPick.Stretch

        private enum Key: String, CodingKey { case kind, a, b }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            let kind: RoadmapPick.Stretch.Kind = switch try c.decode(String.self, forKey: .kind) {
            case "day": .day
            case "week": .week
            case "month": .month
            case let other: throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "No stretch is a \(other)")
            }
            stretch = .init(kind: kind, a: try c.decode(Int.self, forKey: .a), b: try c.decode(Int.self, forKey: .b))
        }
    }

    /// A goal or a stretch of days as the file writes it: {"kind": "goal", "goal": "g1"}, or a stretch.
    struct Pick: Decodable, Sendable {
        let pick: RoadmapPick

        private enum Key: String, CodingKey { case kind, goal }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            pick = try c.decode(String.self, forKey: .kind) == "goal"
                ? .goal(try c.decode(String.self, forKey: .goal)) : .stretch(try Stretch(from: decoder).stretch)
        }
    }

    /// A rectangle as the file writes it: [x, y, width, height].
    static func rect(_ r: [Double]) -> CGRect {
        r.count == 4 ? CGRect(x: r[0], y: r[1], width: r[2], height: r[3]) : .null
    }

    /// Two lists of numbers, the same to within `accuracy`.
    static func assertClose(_ a: [Double], _ b: [Double], accuracy: Double = 1e-3, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, "count " + message, file: file, line: line)
        for (i, (x, y)) in zip(a, b).enumerated() { XCTAssertEqual(x, y, accuracy: accuracy, "[\(i)] " + message, file: file, line: line) }
    }
}

final class RoadmapWorldTests: XCTestCase {
    private struct Fixture: Decodable {
        let roads: [Road]
        let days: [Day]
        let stretches: [Stretch]
        let goals: [GoalCase]
        let spreads: [Spread]
    }

    private struct Road: Decodable {
        let world: String
        let ends: [Int]
        let nowT: Double
        let goals: [String]
        let tips: [Double]
        let due: [Int?]
        let subs: [String]
        let late: [Bool]
        let reached: [Reached]
        let next: Next?
        let dest: String?
        let zooms: [Double]
        let warp: [Double]

        struct Reached: Decodable {
            let goal: String
            let tip: Double
            let sub: String
        }

        /// A task ({"task", "n", "goal"}) or a step the AI suggested ({"step", "n"}).
        struct Next: Decodable {
            let task: String?
            let step: String?
            let n: Int
            let goal: String?
        }
    }

    private struct Day: Decodable {
        let n: Int
        let counts: [Int]
        let list: [String]
    }

    private struct Stretch: Decodable {
        let a: Int
        let b: Int
        let want: [Int]
    }

    private struct GoalCase: Decodable {
        let goal: String
        let count: [Int]
        let todo: Capped
        let steps: Capped

        struct Capped: Decodable {
            let cap: Int
            let ids: [String]
        }
    }

    private struct Spread: Decodable {
        let key: Int
        let ref: Double
        let count: Int
        let at: [Int]
        let e: [Double]
    }

    private static let F = RoadmapFixture.read(Fixture.self)
    private let A = RoadmapFixture.A

    override func setUp() {
        super.setUp()
        DayKey.weekStart = RoadmapFixture.weekStart
    }

    /// The road's ends, where you stand, the goals ahead and behind, the next step, and how much room today takes: the
    /// road with six goals, a crowded one, one whose next step the AI suggested, and one with no goals.
    func testTheRoads() {
        XCTAssertFalse(Self.F.roads.isEmpty)
        for r in Self.F.roads {
            let W = RoadmapFixture.world(r.world), at = "road \(r.world)"
            XCTAssertEqual([W.T0, W.NOW, W.last, W.END], r.ends, at + " ends")
            XCTAssertEqual(W.days.count, W.END - W.T0, at)
            XCTAssertEqual(W.nowT, r.nowT, accuracy: 1e-4, at + " nowT")
            XCTAssertEqual(W.strands.map(\.goal), r.goals, at + " goals")
            RoadmapFixture.assertClose(W.strands.map(\.tip), r.tips, accuracy: 1e-4, at + " tips")
            XCTAssertEqual(W.strands.map(\.due), r.due, at + " due")
            XCTAssertEqual(W.strands.map(\.sub), r.subs, at + " subs")
            XCTAssertEqual(W.strands.map(\.late), r.late, at + " late")
            XCTAssertEqual(W.reached.map(\.goal), r.reached.map(\.goal), at + " reached")
            for (got, want) in zip(W.reached, r.reached) {
                XCTAssertEqual(got.tip, want.tip, accuracy: 1e-4, at + " reached \(want.goal)")
                XCTAssertEqual(got.sub, want.sub, at + " reached \(want.goal)")
            }
            switch (W.next, r.next) {
            case (.task(let t)?, let want?) where want.task != nil:
                XCTAssertEqual([t.id, t.goal], [want.task, want.goal], at + " next")
                XCTAssertEqual(t.n, want.n, at + " next")
            case (.step(let s, let n)?, let want?) where want.step != nil:
                XCTAssertEqual(s.id, want.step, at + " next")
                XCTAssertEqual(n, want.n, at + " next")
            case (nil, nil): break
            default: XCTFail("\(at) next: \(String(describing: W.next)), want \(String(describing: r.next))")
            }
            XCTAssertEqual(W.dest?.goal, r.dest, at + " dest")
            RoadmapFixture.assertClose(r.zooms.map { W.warp($0) }, r.warp, accuracy: 1e-4, at + " warp")
        }
    }

    /// A day's tasks in the person's own order (moved ones where they were moved to), each with what became of it, its
    /// goal (none for a goal that is gone) and its effort (an unsized task counts as S).
    func testDays() {
        let kind: (RoadmapWorld.Item.Kind) -> String = { k in
            switch k {
            case .done: "done"
            case .open: "open"
            case .left: "left"
            case .plan: "plan"
            }
        }
        XCTAssertFalse(Self.F.days.isEmpty)
        for want in Self.F.days {
            let d = A.day(want.n)
            XCTAssertEqual([d.done, d.open, d.left, d.plan, d.E], want.counts, "day \(want.n)")
            XCTAssertEqual(d.list.map { "\($0.id):\(kind($0.kind)):\($0.goal ?? "-"):\($0.size.map { String($0.rawValue) } ?? "-"):\($0.e)" }, want.list,
                           "day \(want.n)")
        }
    }

    func testStretchesInNumbers() {
        XCTAssertFalse(Self.F.stretches.isEmpty)
        for want in Self.F.stretches {
            let s = A.stats(want.a, want.b)
            XCTAssertEqual([s.done, s.open, s.left, s.plan, s.eff], want.want, "\(want.a)…\(want.b)")
        }
    }

    /// A goal's steps: what is still to do, nearest first, and what got done, latest first, as many as asked for.
    func testAGoalsSteps() {
        XCTAssertFalse(Self.F.goals.isEmpty)
        for want in Self.F.goals {
            let c = A.count(want.goal)
            XCTAssertEqual([c.done, c.todo], want.count, want.goal)
            XCTAssertEqual(A.todo(want.goal, cap: want.todo.cap).map(\.id), want.todo.ids, "\(want.goal) todo, \(want.todo.cap) at most")
            XCTAssertEqual(A.steps(want.goal, cap: want.steps.cap).map(\.id), want.steps.ids, "\(want.goal) steps, \(want.steps.cap) at most")
        }
    }

    /// The road's width behind you: each day's effort spread over its neighbours, as far as the zoom calls for, and the
    /// effort that fills the road (a hard stretch of this person's own weeks).
    func testTheEffortSpreadAlongTheRoad() {
        XCTAssertFalse(Self.F.spreads.isEmpty)
        for want in Self.F.spreads {
            let zoom = exp(Double(want.key) / 12), at = "spread \(want.key)"
            let s = A.spread(zoom)
            XCTAssertEqual(RoadmapWorld.spreadKey(zoom), want.key, at)
            XCTAssertEqual(s.ref, want.ref, accuracy: 1e-3, at + " ref")
            XCTAssertEqual(s.e.count, want.count, at)
            guard s.e.count == want.count else { continue }
            RoadmapFixture.assertClose(want.at.map { s.e[$0] }, want.e, accuracy: 1e-3, at + " e")
        }
    }
}
