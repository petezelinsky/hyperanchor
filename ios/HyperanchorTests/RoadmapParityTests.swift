import CoreGraphics
import XCTest
@testable import Hyperanchor

/// What the Roadmap knows about every goal and says about it (`buildWorld` in world.ts, snags.ts and words.ts).
final class RoadmapWorldTests: XCTestCase {
    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }
    override func tearDown() { DayKey.weekStart = 1 }

    private struct Stretch: Decodable, Equatable {
        let from: Int
        let to: Int?
    }

    private struct Known: Decodable {
        struct Remedy: Decodable { let `do`: String, n: Int, title: String? }
        struct Hurdle: Decodable {
            let id: String, n: Int, by: String, step: String?, fix: String?, remedy: Remedy?, title: String, why: String, button: String
        }
        struct Goal: Decodable {
            let id: String, due: Int?, eta: Int?, late: Int, count: Int
            let done: [String], ahead: [String], missed: [String]
            let empty: [Stretch], toPlan: Stretch?, asks: Stretch?
            let ideas: [String], hurdles: [Hurdle]
            let date: String, far: String, warn: Bool, forecast: String?, plan: String?, add: String
        }
        struct Reached: Decodable { let id: String, n: Int, late: Int?, count: Int, done: [String], arrival: String? }
        struct Week: Decodable { let first: Int, tasks: [String], steps: Int, said: String }
        let world: String
        let goals: [Goal], reached: [Reached]
        let queue: [String], missed: [String], last: String?, first: Int
        let weeks: [Week]
    }

    private struct File: Decodable { let known: [Known] }

    private func list(_ s: [RoadmapWorld.Stretch]) -> [Stretch] { s.map { Stretch(from: $0.from, to: $0.to) } }
    private func pairs(_ list: [RoadmapWorld.Next]) -> [String] { list.map { "\($0.step.key):\($0.goal.id)" } }

    func testEveryGoalIsKnownAsOnTheWeb() {
        let known = RoadmapFixture.read(File.self).known, now = RoadmapFixture.now
        XCTAssertEqual(known.count, 5)
        for k in known {
            let W = RoadmapFixture.world(k.world)
            XCTAssertEqual(W.now, now)
            XCTAssertEqual(W.goals.map(\.id), k.goals.map(\.id), k.world)
            for (g, want) in zip(W.goals, k.goals) {
                let at = "\(k.world) \(g.id)"
                XCTAssertEqual(g.due, want.due, at)
                XCTAssertEqual(g.eta, want.eta, at)
                XCTAssertEqual(g.late, want.late, at)
                XCTAssertEqual(g.count, want.count, at)
                XCTAssertEqual(g.done.map(\.key), want.done, at)
                XCTAssertEqual(g.ahead.map(\.key), want.ahead, at)
                XCTAssertEqual(g.missed.map(\.key), want.missed, at)
                XCTAssertEqual(list(g.empty), want.empty, at)
                XCTAssertEqual(RoadmapWords.stretchToPlan(g, now: now).map { list([$0])[0] }, want.toPlan, at)
                XCTAssertEqual(RoadmapWorld.daysToPlan(g).map { Stretch(from: $0.from, to: $0.to) }, want.asks, at)
                XCTAssertEqual(g.ideas.map { "\($0.key)@\($0.n)/\($0.minutes!)" }, want.ideas, at)
                check(g.hurdles, want.hurdles, at)
                XCTAssertEqual(RoadmapWords.dateOf(g, now: now), want.date, at)
                XCTAssertEqual(RoadmapWords.farOf(g, now: now).text, want.far, at)
                XCTAssertEqual(RoadmapWords.farOf(g, now: now).warn, want.warn, at)
                XCTAssertEqual(RoadmapWords.forecast(g, now: now), want.forecast, at)
                XCTAssertEqual(RoadmapWords.planWords(g, now: now), want.plan, at)
                XCTAssertEqual(RoadmapWords.addWords(g), want.add, at)
            }
            XCTAssertEqual(W.reached.map(\.id), k.reached.map(\.id), k.world)
            for (r, want) in zip(W.reached, k.reached) {
                XCTAssertEqual(r.n, want.n, r.id)
                XCTAssertEqual(r.late, want.late, r.id)
                XCTAssertEqual(r.count, want.count, r.id)
                XCTAssertEqual(r.done.map(\.key), want.done, r.id)
                XCTAssertEqual(RoadmapWords.arrival(r), want.arrival, r.id)
            }
            XCTAssertEqual(pairs(W.queue), k.queue, k.world)
            XCTAssertEqual(pairs(W.missed), k.missed, k.world)
            XCTAssertEqual(W.last.map { pairs([$0])[0] }, k.last, k.world)
            XCTAssertEqual(W.first, k.first, k.world)
            let weeks = RoadmapCast.weeks(W)
            XCTAssertEqual(weeks.map(\.first), k.weeks.map(\.first), k.world)
            for (w, want) in zip(weeks, k.weeks) {
                XCTAssertEqual(w.tasks.map(\.id), want.tasks, "\(k.world), week \(w.first)")
                XCTAssertEqual(w.steps, want.steps, "\(k.world), week \(w.first)")
                XCTAssertEqual(RoadmapWords.weekWords(w.first, now: now), want.said)
            }
        }
    }

    private func check(_ hurdles: [RoadmapHurdle], _ want: [Known.Hurdle], _ at: String) {
        XCTAssertEqual(hurdles.map(\.id), want.map(\.id), at)
        for (h, w) in zip(hurdles, want) {
            XCTAssertEqual(h.n, w.n, w.id)
            XCTAssertEqual(h.step?.key, w.step, w.id)
            XCTAssertEqual(h.fix?.key, w.fix, w.id)
            let by = switch h.what {
            case .claude: "claude"
            case .full: "full"
            case .past: "past"
            case .pace: "pace"
            case .quiet: "quiet"
            }
            XCTAssertEqual(by, w.by, w.id)
            switch h.remedy {
            case nil: XCTAssertNil(w.remedy, w.id)
            case .add(let title, let n): XCTAssertEqual(["add", title, "\(n)"], [w.remedy?.do, w.remedy?.title, w.remedy.map { "\($0.n)" }], w.id)
            case .move(let task, let n): XCTAssertEqual(["move", task.id, "\(n)"], [w.remedy?.do, w.remedy?.title, w.remedy.map { "\($0.n)" }], w.id)
            case .due(let n): XCTAssertEqual(["due", "\(n)"], [w.remedy?.do, w.remedy.map { "\($0.n)" }], w.id)
            }
            let said = RoadmapWords.snagWords(h, now: RoadmapFixture.now)
            XCTAssertEqual(said.title, w.title, w.id)
            XCTAssertEqual(said.why, w.why, w.id)
            XCTAssertEqual(RoadmapWords.remedyWords(h, now: RoadmapFixture.now), w.button, w.id)
        }
    }

    private struct Said: Decodable {
        struct Day: Decodable { let d: Int, line: String, mid: String, full: String }
        struct Distance: Decodable { let d: Int, off: String, over: String }
        struct Empty: Decodable { let days: [Int], due: Int?, empty: [Stretch] }
        struct Week: Decodable { let first: Int, tasks: [String] }
        let days: [Day], distances: [Distance], stretches: [Empty], week: Week
    }

    private struct SaidFile: Decodable { let said: Said }

    func testDaysAndDistancesAreSaidAsOnTheWeb() {
        let said = RoadmapFixture.read(SaidFile.self).said, now = RoadmapFixture.now
        for d in said.days {
            XCTAssertEqual(RoadmapWords.lineDay(now + d.d, now: now), d.line)
            XCTAssertEqual(RoadmapWords.midDay(now + d.d, now: now), d.mid)
            XCTAssertEqual(RoadmapWords.fullDay(now + d.d, now: now), d.full)
        }
        for d in said.distances {
            XCTAssertEqual(RoadmapWords.distance(d.d), d.off)
            XCTAssertEqual(RoadmapWords.overdue(d.d), d.over)
        }
        for s in said.stretches {
            XCTAssertEqual(list(RoadmapWorld.stretches(s.days, now: now, due: s.due)), s.empty, "\(s.days) \(s.due.map(String.init) ?? "-")")
        }
        XCTAssertEqual(RoadmapCast.week(RoadmapFixture.world("A"), said.week.first).tasks.map(\.id), said.week.tasks)
    }

    /// What is in the way goes when the person says it isn't, and what the plan itself says isn't looked for when they have
    /// turned obstacles off.
    func testTheirOwnObstaclesCanBeWavedAway() {
        let own = RoadmapFixture.world("OWN")
        XCTAssertTrue(own.goals.first { $0.id == "w5" }!.hurdles.isEmpty)
        let day = RoadmapFixture.today
        let step = TaskItem(id: "s", date: day.adding(days: 40), title: "Late step", notes: "", done: false, goalId: "g", createdAt: "2026-12-01T08:00:00.000Z",
                            updatedAt: "2026-12-01T08:00:00.000Z")
        let goal = Goal(id: "g", title: "A goal", due: day.adding(days: 20), dueKind: .day, createdAt: "2026-12-01T08:00:00.000Z")
        func hurdles(own: Bool, hidden: Set<String> = []) -> [String] {
            RoadmapWorld(.init(today: day, tasks: [step], goals: [goal], own: own, hidden: hidden)).goals[0].hurdles.map(\.id)
        }
        let id = "own:past:g:\(day.ordinal + 20)"
        XCTAssertEqual(hurdles(own: true), [id])
        XCTAssertEqual(hurdles(own: true, hidden: [id]), [])
        XCTAssertEqual(hurdles(own: false), [])
    }
}

/// Words set in lines (`wrap` in type.ts).
final class RoadmapTypeTests: XCTestCase {
    private struct Case: Decodable { let text: String, max: Double, most: Int, even: Bool, lines: [String] }
    private struct File: Decodable { let lines: [Case] }

    func testWordsAreSetInTheWebsLines() {
        for c in RoadmapFixture.read(File.self).lines {
            XCTAssertEqual(RoadmapType.wrap(c.text, size: 15, weight: 500, max: c.max, most: c.most, even: c.even, RoadmapFixture.measure), c.lines,
                           "“\(c.text)” in \(c.max), \(c.most) lines\(c.even ? ", even" : "")")
        }
    }
}

/// What stands on the road, where, how much of it shows, and the roads themselves (cast.ts, layout.ts, draw.ts, road.ts).
final class RoadmapLayoutTests: XCTestCase {
    private typealias L = RoadmapLayout

    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }
    override func tearDown() { DayKey.weekStart = 1 }

    private struct Placed: Decodable {
        let key: String, kind: String, goal: String?, days: Int?, real: Int?, title: String, date: String, more: [String], week: Int?
        let lines: [String], small: [String], at: [Double], up: Double, down: [Double]
    }

    private struct Shape: Decodable { let tone: String, o: Double, d: [Double] }

    private struct Draw: Decodable {
        struct Route: Decodable {
            struct Own: Decodable { let days: Int, y: Double }
            struct Empty: Decodable { let from: Int, to: Int? }
            let i: Int, own: [Own], first: Bool, empty: [Empty], later: Double
        }
        let ends: [[Double]], route: Route?
        let gray: [Shape], edge: [Shape], ink: [Shape], behind: [Shape], came: [Shape], weeks: [Double]
    }

    private struct Look: Decodable {
        let z: Double, still: Bool, height: Double, you: Double, back: Double
        let ahead: [Double], behind: [Double], road: [Double], gone: [Double], turn: [Double]
        let seen: [[[Double]]], spots: [Double], draw: Draw?
    }

    private struct Road: Decodable {
        struct Frame: Decodable {
            let W: Double, H: Double, phone: Bool, M: Double, c1: Double, X: Double, step: Double, c2: Double, right: Double, end: Double, ring: Double
        }
        struct Framing: Decodable { let key: String, i: Int, z: Double, down: Double }
        let world: String, only: String?, frame: Frame, lines: [String], last: String?
        let ahead: [Placed], behind: [Placed], next: Int, you: Double
        let over: [Double], under: [Double], back: [Double], past: Double
        let framings: [Framing], looks: [Look]
    }

    private struct File: Decodable { let roads: [Road] }

    /// (All but the empty ones: with nothing on the road yet, the app has a line more to say than the web.)
    private static let roads = RoadmapFixture.read(File.self).roads.filter { !["NONE", "NEW"].contains($0.world) }

    /// The web says facts with dots between them, the app with commas.
    private func said(_ web: String) -> String {
        // (Where the line ends at one, it ends with the comma.)
        web.hasSuffix(" ·") ? said(String(web.dropLast(2))) + "," : Phrase.of(web.components(separatedBy: " · "))
    }

    private func check(_ list: [L.Placed], _ want: [Placed], _ at: String) {
        XCTAssertEqual(list.map(\.key), want.map(\.key), at)
        for (x, w) in zip(list, want) {
            let at = "\(at) \(w.key)"
            XCTAssertEqual(x.kind.rawValue, w.kind, at)
            XCTAssertEqual(x.cast.goal, w.goal, at)
            XCTAssertEqual(x.cast.days, w.days, at)
            XCTAssertEqual(x.cast.real, w.real, at)
            XCTAssertEqual(x.cast.title, w.title, at)
            XCTAssertEqual(x.cast.date, w.date, at)
            XCTAssertEqual(x.cast.more, w.more.map(said), at)
            XCTAssertEqual(x.cast.week, w.week, at)
            XCTAssertEqual(x.name.lines, w.lines, at)
            XCTAssertEqual(x.small, w.small.map(said), at)
            RoadmapFixture.assertClose(x.at.list, w.at, "\(at), where it is")
            RoadmapFixture.assertClose([x.up, x.down.near, x.down.close], [w.up] + w.down, "\(at), its room")
        }
    }

    func testEverythingStandsWhereItDoesOnTheWeb() {
        XCTAssertGreaterThan(Self.roads.count, 10)
        for road in Self.roads {
            let at = "\(road.world) \(road.only ?? "all") \(road.frame.W)"
            let (cast, p) = RoadmapFixture.plan(road.world, only: road.only, road.frame.W, road.frame.H)
            let F = p.F, f = road.frame
            XCTAssertEqual(F.phone, f.phone, at)
            RoadmapFixture.assertClose([F.M, F.c1, F.X, F.step, F.c2, F.right, F.end, F.ring], [f.M, f.c1, f.X, f.step, f.c2, f.right, f.end, f.ring], at)
            XCTAssertEqual(cast.lines.map { "\($0)" }, road.lines, at)
            XCTAssertEqual(cast.last, road.last, at)
            check(p.ahead, road.ahead, at)
            check(p.behind, road.behind, at)
            XCTAssertEqual(p.next, road.next, at)
            RoadmapFixture.assertClose([p.you, p.past] + p.over.list + p.under.list + p.back.list, [road.you, road.past] + road.over + road.under + road.back, at)
            for w in road.framings {
                let f = L.framing(p, w.key, foot: 300)!
                XCTAssertEqual(f.i, w.i, at)
                RoadmapFixture.assertClose([f.z, f.down], [w.z, w.down], "\(at), framing \(w.key)")
            }
        }
    }

    func testItLooksAsOnTheWebFromEveryDistance() {
        for road in Self.roads {
            let (cast, p) = RoadmapFixture.plan(road.world, only: road.only, road.frame.W, road.frame.H)
            for w in road.looks {
                let at = "\(road.world) \(road.only ?? "all") \(road.frame.W) from \(w.z)"
                let v = L.look(p, w.z, still: w.still)
                RoadmapFixture.assertClose([v.height, v.you, v.back], [w.height, w.you, w.back], at)
                RoadmapFixture.assertClose(v.ahead, w.ahead, at)
                RoadmapFixture.assertClose(v.behind, w.behind, at)
                let ys = [40, v.next, v.you - 20, v.you + 60, v.height - 10]
                RoadmapFixture.assertClose(ys.map(v.road), w.road, "\(at), the road")
                RoadmapFixture.assertClose(ys.map(v.gone), w.gone, "\(at), the road behind")
                RoadmapFixture.assertClose(ys.map(v.turn), w.turn, "\(at), the turns")
                RoadmapFixture.assertClose(ys.map { L.height(p, 1.4, of: L.spot(p, w.z, $0)) }, w.spots, by: 0.02, "\(at), the same places")
                let seen = L.seen(p, v, lit: road.only, last: cast.last, still: w.still)
                for (mine, theirs) in [(seen.ahead, w.seen[0]), (seen.behind, w.seen[1])] {
                    RoadmapFixture.assertClose(mine.flatMap { [$0.dot, $0.words, $0.small, $0.some ? 1 : 0] }, theirs.flatMap(\.self), "\(at), what shows")
                }
                if let draw = w.draw { check(draw, v, p, at, reached: road.world == "A" ? road.only : nil) }
            }
        }
    }

    private func check(_ w: Draw, _ v: L.Look, _ p: L.Plan, _ at: String, reached: String?) {
        let ends = w.ends.map { RoadmapRoad.Sign(y: $0[0], planned: $0[1] == 1) }
        let route = w.route.map { r in
            RoadmapRoad.Route(i: r.i, own: r.own.map { .init(days: $0.days, y: $0.y) }, first: r.first,
                              empty: r.empty.map { .init(from: $0.from, to: $0.to) }, later: r.later)
        }
        let to = RoadmapRoad.to(v, ends, route)
        check(RoadmapRoad.ahead(v, ends), w.gray, "\(at), the gray roads")
        check(to.edge, w.edge, "\(at), its edges")
        check(to.ink, w.ink, "\(at), the way in ink")
        let wons = p.behind.indices.filter { p.behind[$0].kind == .won }.map { v.behind[$0] }
        check(RoadmapRoad.behind(v, won: wons), w.behind, "\(at), the road behind")
        if !w.came.isEmpty, let reached, let i = p.behind.firstIndex(where: { $0.key == reached }) {
            let steps = p.behind.indices.filter { p.behind[$0].kind == .done && p.behind[$0].cast.goal == reached }.map { v.behind[$0] }
            check(RoadmapRoad.came(v, y: v.behind[i], steps: steps), w.came, "\(at), the way it came")
        }
        RoadmapFixture.assertClose([0, 2, 3].map { RoadmapRoad.weekY(p, v, ago: $0) }, w.weeks, by: 2e-3, "\(at), the weeks behind")
    }

    /// The outlines, number for number, as the web writes their paths.
    private func check(_ shapes: [RoadmapRoad.Shape], _ want: [Shape], _ at: String) {
        XCTAssertEqual(shapes.map { "\($0.tone)" }, want.map(\.tone), at)
        for (s, w) in zip(shapes, want) {
            XCTAssertEqual(s.o, w.o, accuracy: 2e-3, at)
            RoadmapFixture.assertClose(s.outlines.flatMap(numbers), w.d, by: 0.021, "\(at), \(w.tone)")
        }
    }

    private func numbers(_ outline: RoadmapRoad.Outline) -> [Double] {
        func at(_ p: CGPoint) -> [Double] { [p.x, p.y] }
        func round(_ r: Double, to p: CGPoint) -> [Double] { [r, r, 0, 0, 1] + at(p) }
        switch outline {
        case .ribbon(_, let left, let right, let start, let end):
            return left.flatMap(at) + round(end, to: right.last!) + right.dropLast().reversed().flatMap(at) + round(start, to: left[0])
        case .dot(let p, let r):
            return [p.x - r, p.y, r, r, 0, 1, 0, 2 * r, 0, r, r, 0, 1, 0, -2 * r, 0]
        }
    }

    // MARK: From one plan to the next

    private struct Blend: Decodable {
        struct Moved: Decodable, Equatable {
            let key: String, kind: String, numbers: [Double]

            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                key = try c.decode(String.self)
                kind = try c.decode(String.self)
                var list: [Double] = []
                while !c.isAtEnd { list.append(try c.decode(Double.self)) }
                numbers = list
            }
        }
        let world: String, from: String?, to: String?, t: Double
        let ahead: [Moved], behind: [Moved], over: [Double], past: Double, gone: [Moved], fresh: [String: Double]
    }

    private struct BlendFile: Decodable { let blends: [Blend] }

    func testOnePlanGoesOverIntoTheNextAsOnTheWeb() {
        for b in RoadmapFixture.read(BlendFile.self).blends {
            let at = "\(b.world) \(b.from ?? "all") to \(b.to ?? "all"), \(b.t)"
            let p = L.blend(RoadmapFixture.plan(b.world, only: b.from, 393, 700).plan, RoadmapFixture.plan(b.world, only: b.to, 393, 700).plan, b.t)
            for (list, want) in [(p.ahead, b.ahead), (p.behind, b.behind)] {
                XCTAssertEqual(list.map(\.key), want.map(\.key), at)
                RoadmapFixture.assertClose(list.flatMap(\.at.list), want.flatMap(\.numbers), at)
            }
            RoadmapFixture.assertClose(p.over.list + [p.past], b.over + [b.past], at)
            let gone = p.shift!.gone
            XCTAssertEqual(gone.map(\.x.key), b.gone.map(\.key), "\(at), what goes")
            RoadmapFixture.assertClose(gone.flatMap { $0.up.list + [$0.o] }, b.gone.flatMap(\.numbers), "\(at), what goes")
            XCTAssertEqual(Set(p.shift!.fresh.keys), Set(b.fresh.keys), "\(at), what comes")
            for (key, o) in b.fresh { XCTAssertEqual(p.shift!.fresh[key] ?? -1, o, accuracy: 2e-3, "\(at), \(key)") }
        }
    }

    func testAPlanIsTheSameWayAsItself() {
        let a = RoadmapFixture.plan("A", only: nil, 393, 700).plan
        XCTAssertTrue(L.sameWay(a, a))
        XCTAssertFalse(L.sameWay(a, RoadmapFixture.plan("A", only: "g1", 393, 700).plan))
        XCTAssertEqual(L.blend(a, a, 1), a)
    }
}
