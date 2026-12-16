import CoreGraphics
import XCTest
@testable import Hyperanchor

/// The goals' lines, their steps, obstacles and Claude's ideas; the lanes; the next steps; what got done, day by day and
/// week by week (`buildWorld` in world.ts).
final class RoadmapWorldTests: XCTestCase {
    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }

    private struct Step: Decodable {
        let key: String, title: String, n: Int, size: Int?, done: Bool, task: String?
    }

    private struct Road: Decodable {
        struct Goal: Decodable {
            struct Hurdle: Decodable { let id: String, n: Int, fix: String? }
            let id: String, made: Int, due: Int?, tip: Double, late: Double, end: Double, eta: Int?
            let done: [String]
            let ahead: [Step]
            let gapFrom: Int?
            let hurdles: [Hurdle]
            let ideas: [Step]
        }
        struct Reached: Decodable { let id: String, made: Int, n: Int, done: [String] }
        struct Lane: Decodable { let id: String, a: Double, b: Double, reached: Bool, slot: Int }
        struct Day: Decodable { let n: Int, ids: [String], effort: Int }
        struct Week: Decodable { let a: Int, effort: Int }
        struct Ref: Decodable { let day: Int, week: Int }
        struct Weekly: Decodable { let id: String, weeks: [[Int]] }
        let world: String
        let NOW: Int, nowT: Double, T0: Int, END: Double
        let goals: [Goal]
        let reached: [Reached]
        let lanes: [Lane]
        let slots: Int
        let queue: [String]
        let doneOn: [Day]
        let weeks: [Week]
        let ref: Ref
        let weekly: [Weekly]
    }

    private struct File: Decodable { let roads: [Road] }

    private func check(_ s: RoadmapWorld.Step, _ w: Step, _ at: String) {
        XCTAssertEqual(s.key, w.key, at)
        XCTAssertEqual(s.title, w.title, at)
        XCTAssertEqual(s.n, w.n, at)
        XCTAssertEqual(s.size?.rawValue, w.size, at)
        XCTAssertEqual(s.done, w.done, at)
        XCTAssertEqual(s.task?.id, w.task, at)
    }

    func testTheWebsWorlds() {
        let roads = RoadmapFixture.read(File.self).roads
        XCTAssertEqual(roads.count, 3)
        for road in roads {
            let W = RoadmapFixture.world(road.world)
            let at = road.world
            XCTAssertEqual(W.NOW, road.NOW, at)
            XCTAssertEqual(W.nowT, road.nowT, at)
            XCTAssertEqual(W.T0, road.T0, at)
            XCTAssertEqual(W.END, road.END, accuracy: 1e-3, at)
            XCTAssertEqual(W.goals.map(\.id), road.goals.map(\.id), at)
            for (g, want) in zip(W.goals, road.goals) {
                let at = "\(road.world) \(g.id)"
                XCTAssertEqual(g.made, want.made, at)
                XCTAssertEqual(g.due, want.due, at)
                XCTAssertEqual(g.tip, want.tip, accuracy: 1e-3, at)
                XCTAssertEqual(Double(g.late), want.late, accuracy: 1e-3, at)
                XCTAssertEqual(g.end, want.end, accuracy: 1e-3, at)
                XCTAssertEqual(g.eta, want.eta, at)
                XCTAssertEqual(g.done.map(\.key), want.done, at)
                XCTAssertEqual(g.ahead.count, want.ahead.count, at)
                for (s, w) in zip(g.ahead, want.ahead) { check(s, w, at) }
                XCTAssertEqual(g.gapFrom, want.gapFrom, at)
                XCTAssertEqual(g.hurdles.map(\.id), want.hurdles.map(\.id), at)
                XCTAssertEqual(g.hurdles.map(\.n), want.hurdles.map(\.n), at)
                XCTAssertEqual(g.hurdles.map { $0.fix?.id }, want.hurdles.map(\.fix), at)
                XCTAssertEqual(g.ideas.count, want.ideas.count, at)
                for (s, w) in zip(g.ideas, want.ideas) { check(s, w, at) }
            }
            XCTAssertEqual(W.reached.map(\.id), road.reached.map(\.id), at)
            for (r, want) in zip(W.reached, road.reached) {
                XCTAssertEqual(r.made, want.made, at)
                XCTAssertEqual(r.n, want.n, at)
                XCTAssertEqual(r.done.map(\.key), want.done, at)
            }
            XCTAssertEqual(W.lanes.map(\.id), road.lanes.map(\.id), at)
            for (l, want) in zip(W.lanes, road.lanes) {
                XCTAssertEqual(l.a, want.a, accuracy: 1e-3, at)
                XCTAssertEqual(l.b, want.b, accuracy: 1e-3, at)
                XCTAssertEqual(l.reached, want.reached, at)
                XCTAssertEqual(l.slot, want.slot, "\(at) \(l.id)")
            }
            XCTAssertEqual(W.slots, road.slots, at)
            XCTAssertEqual(W.queue.map { "\($0.step.key):\($0.goal)" }, road.queue, at)
            for d in road.doneOn {
                XCTAssertEqual(W.doneOn(d.n).map(\.id), d.ids, "\(at) day \(d.n)")
                XCTAssertEqual(W.dayEffort(d.n), d.effort, "\(at) day \(d.n)")
            }
            for w in road.weeks { XCTAssertEqual(W.weekEffort(w.a), w.effort, "\(at) week \(w.a)") }
            XCTAssertEqual(W.ref.day, road.ref.day, at)
            XCTAssertEqual(W.ref.week, road.ref.week, at)
            for w in road.weekly { XCTAssertEqual(W.weekly(w.id).map { [$0.a, $0.c] }, w.weeks, "\(at) \(w.id)") }
        }
    }
}

/// The sizes the map is drawn with, where its lines stand, and the views it moves between (geometry.ts).
final class RoadmapGeometryTests: XCTestCase {
    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }

    struct Geo: Decodable {
        struct Sizes: Decodable {
            let VW, VH, FW, cross, LW, R, EXIT, GAP, SG, TK: Double
            let rulerRight: Bool
            let rulerGap, rulerX, tickX, DOT, BEAD, NEAR, OB, RING, DISC, NAME, LINE: Double
        }
        let w: Double, h: Double, free: Double, phone: Bool
        let geo: Sizes

        var made: RoadmapGeometry.Geo { RoadmapGeometry.geo(width: w, height: h, free: free, phone: phone) }
    }

    private struct LayoutCase: Decodable {
        struct Lane: Decodable { let id: String, reached: Bool, w: Double, ua: Double, ub: Double, wOf: [Double] }
        let world: String, geo: Int
        let view: RoadmapFixture.View
        let uYou: Double, uStart: Double, span: Double, wCol: Double
        let T: [Double]
        let lanes: [Lane]
        let us: [Double]
    }

    private struct ViewCase: Decodable {
        struct Frame: Decodable { let lo: Double, span: Double, phone: Bool }
        struct Hold: Decodable { let view: RoadmapFixture.View, want: RoadmapFixture.View }
        struct Put: Decodable { let t: Double, u: Double, z: Double, want: RoadmapFixture.View }
        struct Fit: Decodable { let view: RoadmapFixture.View, sel: RoadmapFixture.Sel, want: RoadmapFixture.View? }
        let world: String
        let frame: Frame
        let frames: [String: RoadmapFixture.View]
        let holds: [Hold]
        let puts: [Put]
        let fits: [Fit]
    }

    private struct File: Decodable {
        let geos: [Geo]
        let layouts: [LayoutCase]
        let views: [ViewCase]
    }

    private let file = RoadmapFixture.read(File.self)

    private func same(_ v: RoadmapGeometry.Viewport, _ want: RoadmapFixture.View, _ at: String) {
        XCTAssertEqual(v.z, want.z, accuracy: 2e-3, at)
        XCTAssertEqual(v.t0, want.t0, accuracy: 2e-3, at)
    }

    func testSizes() {
        for g in file.geos {
            let m = g.made, w = g.geo, at = "\(g.w)×\(g.h) free \(g.free)"
            let mine = [m.VW, m.VH, m.FW, m.cross, m.LW, m.R, m.EXIT, m.GAP, m.SG, m.TK, m.rulerGap, m.rulerX, m.tickX, m.DOT, m.BEAD, m.NEAR,
                        m.OB, m.RING, m.DISC, m.NAME, m.LINE]
            let web = [w.VW, w.VH, w.FW, w.cross, w.LW, w.R, w.EXIT, w.GAP, w.SG, w.TK, w.rulerGap, w.rulerX, w.tickX, w.DOT, w.BEAD, w.NEAR,
                       w.OB, w.RING, w.DISC, w.NAME, w.LINE]
            XCTAssertEqual(mine, web, at)
            XCTAssertEqual(m.rulerRight, w.rulerRight, at)
        }
    }

    func testLayouts() {
        for c in file.layouts {
            let Lo = RoadmapGeometry.layout(RoadmapFixture.world(c.world), file.geos[c.geo].made, c.view.view)
            let at = "\(c.world) geo \(c.geo) z \(c.view.z)"
            XCTAssertEqual(Lo.uYou, c.uYou, at)
            XCTAssertEqual(Lo.uStart, c.uStart, accuracy: 2e-3, at)
            XCTAssertEqual(Lo.span, c.span, at)
            XCTAssertEqual(Lo.wCol, c.wCol, at)
            XCTAssertEqual(Lo.T(0), c.T[0], accuracy: 2e-3, at)
            XCTAssertEqual(Lo.T(300), c.T[1], accuracy: 2e-3, at)
            XCTAssertEqual(Lo.lanes.map(\.id), c.lanes.map(\.id), at)
            for (l, want) in zip(Lo.lanes, c.lanes) {
                XCTAssertEqual(l.reached, want.reached, at)
                XCTAssertEqual(l.w, want.w, at)
                XCTAssertEqual(l.ua, want.ua, accuracy: 2e-3, "\(at) \(l.id)")
                XCTAssertEqual(l.ub, want.ub, "\(at) \(l.id)")
                for (u, w) in zip(c.us, want.wOf) { XCTAssertEqual(Lo.wOf(l, u), w, accuracy: 2e-3, "\(at) \(l.id) at \(u)") }
            }
        }
    }

    func testViews() {
        XCTAssertFalse(file.views.isEmpty)
        for c in file.views {
            let W = RoadmapFixture.world(c.world)
            let f = RoadmapGeometry.Frame(lo: c.frame.lo, span: c.frame.span, phone: c.frame.phone)
            let at = "\(c.world) \(c.frame.lo)/\(c.frame.span)\(c.frame.phone ? " phone" : "")"
            for s in RoadmapGeometry.Scale.allCases { same(RoadmapGeometry.frame(W, f, s), c.frames[s.rawValue]!, "\(at) \(s)") }
            for h in c.holds { same(RoadmapGeometry.hold(W, f, h.view.view), h.want, "\(at) hold \(h.view)") }
            for p in c.puts { same(RoadmapGeometry.put(W, f, t: p.t, u: p.u, z: p.z), p.want, "\(at) put \(p.t)") }
            for x in c.fits {
                let fit = RoadmapGeometry.fit(W, f, x.view.view, x.sel.sel)
                if let want = x.want, let fit { same(fit, want, "\(at) fit \(x.sel.sel)") } else {
                    XCTAssertEqual(fit == nil, x.want == nil, "\(at) fit \(x.sel.sel)")
                }
            }
        }
    }
}

/// What the Roadmap says (words.ts).
final class RoadmapWordsTests: XCTestCase {
    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }

    private struct File: Decodable {
        struct Words: Decodable {
            struct Rel: Decodable { let days: Int, said: String }
            struct Span: Decodable { let a: Double, b: Double, said: String }
            struct Week: Decodable { let a: Int, said: String }
            struct Fore: Decodable { let goal: String, when: String, fore: String, late: Bool }
            struct Card: Decodable { let mark: RoadmapFixture.Mark, card: RoadmapWords.Card? }
            let relDays: [Rel]
            let spans: [Span]
            let weeks: [Week]
            let fores: [Fore]
            let cards: [Card]
        }
        let words: Words
    }

    private let words = RoadmapFixture.read(File.self).words
    private let NOW = RoadmapFixture.TODAY

    func testDays() {
        for r in words.relDays { XCTAssertEqual(RoadmapWords.relDay(NOW + r.days, now: NOW), r.said, "\(r.days) days") }
        for s in words.spans { XCTAssertEqual(RoadmapWords.spanLabel(s.a, s.b, now: NOW), s.said, "\(s.a)…\(s.b)") }
        for w in words.weeks { XCTAssertEqual(RoadmapWords.weekSpan(w.a, now: NOW), w.said) }
    }

    func testForecasts() {
        let W = RoadmapFixture.A
        XCTAssertEqual(words.fores.map(\.goal), W.goals.map(\.id))
        for f in words.fores {
            let mine = RoadmapWords.fore(W.ahead(f.goal)!, now: NOW, today: RoadmapFixture.today)
            XCTAssertEqual(mine, RoadmapWords.Fore(when: f.when, fore: f.fore, late: f.late), f.goal)
        }
    }

    func testCards() {
        let W = RoadmapFixture.A
        for c in words.cards {
            let mine = RoadmapWords.card(W, c.mark.mark(in: W), today: RoadmapFixture.today)
            XCTAssertEqual(mine, c.card, "\(c.mark)")
        }
    }
}

/// The panel for a goal, a goal reached or a week, and the order the arrows go in (panelWords.ts).
final class RoadmapPanelTests: XCTestCase {
    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }

    private struct File: Decodable {
        struct Panel: Decodable {
            struct Words: Decodable {
                struct Fore: Decodable { let t: String, late: Bool }
                struct Strip: Decodable { let from: String, mid: String, to: String, bars: [String] }
                struct Gap: Decodable { let t: String, sub: String, ideas: [String] }
                let head: [String]
                let fore: Fore?
                let strip: Strip?
                let gap: Gap?
                let rows: [String]
            }
            let name: String
            let sel: RoadmapFixture.Sel
            let plan: String
            let words: Words?
        }
        struct Order: Decodable { let world: String, order: [String] }
        let panels: [Panel]
        let orders: [Order]
    }

    private let file = RoadmapFixture.read(File.self)

    private func row(_ r: RoadmapPanel.Row) -> String {
        switch r {
        case .head(let key, let t, let n): "#\(key)|\(t)|\(n)"
        case .task(let i): "\(i.key)|\(i.t)|\(i.meta)|\(i.done ? "d" : "-")|\(i.size.map { String($0.rawValue) } ?? "-")"
        case .obstacle(let key, let h, let when, let fix): "\(key)|\(h.o.title)|\(when)|\(fix)"
        case .more(let key, let t): "\(key)|\(t)"
        }
    }

    private func plan(_ name: String) -> RoadmapPlan? {
        switch name {
        case "think": .think
        case "offer": .offer([])
        case "error": .error("Claude is busy right now. Try again in a moment.")
        default: nil
        }
    }

    func testPanels() {
        let W = RoadmapFixture.A
        XCTAssertEqual(file.panels.count, 13)
        for c in file.panels {
            let p = RoadmapPanel.of(W, c.sel.sel, today: RoadmapFixture.today, plan: plan(c.plan))
            guard let want = c.words else {
                XCTAssertNil(p, c.name)
                continue
            }
            guard let p else { return XCTFail("No panel: \(c.name)") }
            XCTAssertEqual([p.over, p.title, p.sum, p.why, p.empty, p.prev, p.next], want.head, c.name)
            XCTAssertEqual(p.fore?.t, want.fore?.t, c.name)
            XCTAssertEqual(p.fore?.late, want.fore?.late, c.name)
            XCTAssertEqual(p.strip?.from, want.strip?.from, c.name)
            XCTAssertEqual(p.strip?.mid, want.strip?.mid, c.name)
            XCTAssertEqual(p.strip?.to, want.strip?.to, c.name)
            XCTAssertEqual(p.strip?.bars.map { "\($0.a):\($0.d):\($0.p):\($0.now ? "n" : "")\($0.gap ? "g" : "")\($0.ob ? "o" : "")" }, want.strip?.bars, c.name)
            XCTAssertEqual(p.gap?.t, want.gap?.t, c.name)
            XCTAssertEqual(p.gap?.sub, want.gap?.sub, c.name)
            XCTAssertEqual(p.gap?.ideas.map { row(.task($0)) }, want.gap?.ideas, c.name)
            XCTAssertEqual(p.rows.map(row), want.rows, c.name)
        }
    }

    func testOrders() {
        for o in file.orders { XCTAssertEqual(RoadmapPanel.goalOrder(RoadmapFixture.world(o.world)), o.order, o.world) }
    }
}

/// Where the drawing put things, and what a point of it lands on (draw.ts: `draw` and `hit`).
final class RoadmapSceneTests: XCTestCase {
    override func setUp() { DayKey.weekStart = RoadmapFixture.weekStart }

    private struct File: Decodable {
        struct Scene: Decodable {
            struct Seen: Decodable {
                let x0: Double
                let you: [Double]
                let rings, beads, dots, obst, boxes: [String]
            }
            struct Hit: Decodable { let x: Double, y: Double, mark: RoadmapFixture.Mark? }
            let name: String, world: String, geo: Int
            let view: RoadmapFixture.View
            let hover: RoadmapFixture.Mark?
            let sel: String?
            let week: Int?
            let blocks: [[Double]]
            let seen: Seen
            let hits: [Hit]
        }
        let geos: [RoadmapGeometryTests.Geo]
        let scenes: [Scene]
    }

    private let file = RoadmapFixture.read(File.self)

    private func same(_ mine: [String], _ web: [String], _ at: String) {
        XCTAssertEqual(mine.count, web.count, "\(at): \(mine) vs \(web)")
        for (a, b) in zip(mine, web) where !RoadmapFixture.same(a, b) { XCTFail("\(at): \(a) vs \(b)") }
    }

    func testScenes() {
        XCTAssertEqual(file.scenes.count, 13)
        let r4 = RoadmapFixture.r4
        for c in file.scenes {
            let W = RoadmapFixture.world(c.world)
            let G = file.geos[c.geo].made
            let paint = RoadmapScene.Paint(hover: c.hover?.mark(in: W), sel: c.sel, week: c.week,
                                           blocks: c.blocks.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) })
            let scene = RoadmapScene(W, G, c.view.view, paint, measure: RoadmapFixture.measure)
            let s = scene.seen
            XCTAssertEqual(s.x0, c.seen.x0, accuracy: 2e-3, c.name)
            XCTAssertEqual(s.you.x, c.seen.you[0], accuracy: 2e-3, c.name)
            XCTAssertEqual(s.you.y, c.seen.you[1], accuracy: 2e-3, c.name)
            same(s.rings.map { "\($0.g):\(r4($0.u)):\(r4($0.w)):\($0.reached ? "r" : "-")" }, c.seen.rings, "\(c.name) rings")
            same(s.beads.map { "\($0.g):\($0.s.key):\(r4($0.u)):\(r4($0.w))" }, c.seen.beads, "\(c.name) beads")
            same(s.dots.map { "\($0.g):\($0.s.key):\(r4($0.u)):\(r4($0.w))" }, c.seen.dots, "\(c.name) dots")
            same(s.obst.map { "\($0.g):\($0.h.id):\(r4($0.u)):\(r4($0.w))" }, c.seen.obst, "\(c.name) obstacles")
            same(s.boxes.map { b in
                "\(b.g):\(b.reached ? "reached" : "goal"):\(r4(b.rect.minX)):\(r4(b.rect.minY)):\(r4(b.rect.width)):\(r4(b.rect.height))"
            }, c.seen.boxes, "\(c.name) names")
            for h in c.hits {
                let mine = RoadmapScene.hit(s, G, h.x, h.y)
                if let want = h.mark {
                    XCTAssertTrue(want.matches(mine), "\(c.name) at \(h.x),\(h.y): \(String(describing: mine)) vs \(want)")
                } else {
                    XCTAssertNil(mine, "\(c.name) at \(h.x),\(h.y)")
                }
            }
        }
    }

    /// A finger reaches further than a pointer: a ring is found a little off it.
    func testAFingerReachesFurther() {
        let W = RoadmapFixture.A
        let G = RoadmapGeometry.geo(width: 393, height: 700, free: 393, phone: true)
        let v = RoadmapGeometry.frame(W, .init(lo: 122, span: 690, phone: true), .year)
        let s = RoadmapScene(W, G, v, .init(), measure: RoadmapFixture.measure).seen
        let ring = s.rings[0]
        // Just past a pointer's reach of the ring, straight below it.
        let x = G.cross + ring.w, y = G.VH - ring.u + G.RING + 7 + 3
        let atRing = { (m: RoadmapMark?) -> Bool in
            if case .reached(let g, .ring, _, _)? = m { return g == ring.g }
            if case .goal(let g, .ring, _, _)? = m { return g == ring.g }
            return false
        }
        XCTAssertFalse(atRing(RoadmapScene.hit(s, G, x, y)))
        XCTAssertTrue(atRing(RoadmapScene.hit(s, G, x, y, reach: 8)))
    }
}
