import XCTest
@testable import Hyperanchor

/// Frames of the Roadmap as the web's `draw` paints them (src/components/roadmap/draw.ts, run in node on the same data,
/// words 7.5 points a character): what is drawn, in order (the road, the strands, the goals, the ruler and the words),
/// where the goals and the ruler's words stand, and what a touch lands on.
final class RoadmapSceneTests: XCTestCase {
    private typealias Pick = RoadmapFixture.Pick

    private struct Fixture: Decodable {
        let scenes: [Shot]
        let touch: Touch
    }

    /// A frame: the map's size and view, what is pointed at and open, what lies over the map, and what the web makes of it.
    private struct Shot: Decodable {
        let name: String
        let world: String
        let width: Double
        let height: Double
        let view: RoadmapFixture.View
        let hover: Pick?
        let hoverFromRule: Bool
        let selected: Pick?
        let blocks: [[Double]]
        let inset: Double
        let now: Double?
        let grow: Double?
        let lit: Lit?
        let seen: Seen
        let marks: [Mark]
        let rules: [Rule]
        let drawn: [Item]
    }

    private struct Lit: Decodable {
        let goal: String?
        let k: Double
        let strong: Bool
    }

    /// The days in view, where you stand, the trunk's x and the strands' width.
    private struct Seen: Decodable {
        let a: Double
        let b: Double
        let you: [Double]
        let x0: Double
        let sw: Double
    }

    /// A goal: where it stands, where its words are when they show, and its branch (how many points, its ends).
    private struct Mark: Decodable {
        let goal: String
        let x: Double
        let y: Double
        let box: [Double]?
        let hidden: Bool
        let done: Bool
        let points: Int
        let ends: [Double]
    }

    /// A word of the ruler that can be touched: the stretch it names, and where it is.
    private struct Rule: Decodable {
        let stretch: RoadmapPick.Stretch
        let rect: [Double]

        private enum Key: String, CodingKey { case rect }

        init(from decoder: Decoder) throws {
            stretch = try RoadmapFixture.Stretch(from: decoder).stretch
            rect = try decoder.container(keyedBy: Key.self).decode([Double].self, forKey: .rect)
        }
    }

    /// An item of the drawing as the file writes it; what it leaves out is the usual: no ink, solid, no words, no flags.
    private struct Item: Decodable {
        let kind: String
        let nums: [Double]
        let ink: String?
        let alpha: Double?
        let text: String?
        let flags: String?

        var canon: Canon { Canon(kind: kind, nums: nums, ink: ink ?? "", alpha: alpha ?? 1, text: text ?? "", flags: flags ?? "") }
    }

    /// Points on a phone's map in two views, each with what a pointer there lands on.
    private struct Touch: Decodable {
        let world: String
        let width: Double
        let height: Double
        let top: Double
        let blocks: [[Double]]
        let views: [Points]

        struct Points: Decodable {
            let name: String
            let view: RoadmapFixture.View
            let picks: [Point]
        }

        struct Point: Decodable {
            let x: Double
            let y: Double
            let pick: Pick?
        }
    }

    private static let F = RoadmapFixture.read(Fixture.self)

    override func setUp() {
        super.setUp()
        DayKey.weekStart = RoadmapFixture.weekStart
    }

    // MARK: What is drawn, as the web's canvas wrote it down

    /// An item of the drawing in a form both sides can say: what it is, its numbers, its color, how see-through, its words.
    private struct Canon: Equatable, CustomStringConvertible {
        var kind: String, nums: [Double], ink: String, alpha: Double, text: String, flags: String

        var description: String {
            "\(kind) \(nums.map { ($0 * 1000).rounded() / 1000 }) \(ink) \(alpha == 1 ? "" : "α\(alpha) ")\(text.isEmpty ? "" : "\"\(text)\" ")\(flags)"
        }

        func near(_ o: Canon) -> Bool {
            kind == o.kind && ink == o.ink && text == o.text && flags == o.flags && abs(alpha - o.alpha) < 1e-3 && nums.count == o.nums.count
                && zip(nums, o.nums).allSatisfy { abs($0 - $1) < 2e-3 }
        }
    }

    private func C(_ kind: String, _ nums: [Double], _ ink: String = "", _ alpha: Double = 1, _ text: String = "", _ flags: String = "") -> Canon {
        Canon(kind: kind, nums: nums, ink: ink, alpha: alpha, text: text, flags: flags)
    }

    private static func name(_ ink: RoadmapScene.Ink) -> String {
        switch ink {
        case .land: "land"
        case .ink: "ink"
        case .ink2: "ink2"
        case .ink3: "ink3"
        case .past: "past"
        case .pastHov: "pastHov"
        case .pastOn: "pastOn"
        case .dim: "dim"
        case .dimHov: "dimHov"
        case .tick: "tick"
        case .halo: "halo"
        case .sel: "sel"
        }
    }

    private func canon(_ s: RoadmapScene) -> [Canon] {
        let name = Self.name
        return s.items.map { item in
            switch item {
            case .band(let o, let end, let r, let ink, let alpha):
                let n = o.count
                var nums: [Double] = [Double(n)] + [o[0], o[n >> 2], o[n >> 1], o[(3 * n) >> 2], o[n - 1]].flatMap { [Double($0.x), Double($0.y)] }
                if let end { nums += [end.x, end.y, r] }
                return C("band", nums, name(ink), alpha)
            case .tick(let y, let alpha): return C("tick", [y], "", alpha)
            case .pill(let r, let ink, let alpha): return C("pill", [r.minX, r.minY, r.width, r.height], name(ink), alpha)
            case .line(let a, let b, let w, let ink, let clip): return C("line", [a.x, a.y, b.x, b.y, w, clip ?? -1], name(ink))
            case .branch(let a, let b, let c1, let c2, let e, let w, let ink, let clip):
                return C("branch", [a.x, a.y, b.x, b.y, c1.x, c1.y, c2.x, c2.y, e.x, e.y, w, clip ?? -1], name(ink))
            case .fade(let r, let clear, let solid, let clip): return C("fade", [r.minX, r.minY, r.width, r.height, clear, solid, clip ?? -1])
            case .glint(let x, let from, let to, let w, let alpha, let clip): return C("glint", [x, from, to, w, alpha, clip ?? -1])
            case .disc(let c, let r, let ink, let alpha): return C("disc", [c.x, c.y, r], name(ink), alpha)
            case .ring(let c, let r, let w, let ink, let alpha): return C("ring", [c.x, c.y, r, w], name(ink), alpha)
            case .circle(let c, let r, let w, let ink, let alpha): return C("circle", [c.x, c.y, r, w], name(ink), alpha)
            case .label(let l):
                return C("label", [l.x, l.y, l.font.size, Double(l.font.weight)], name(l.ink), l.alpha, l.text, (l.right ? "R" : "") + (l.halo ? "H" : ""))
            }
        }
    }

    /// The drawing, item by item, as the web's.
    private func drawn(_ s: RoadmapScene, _ want: [Canon], _ at: String) {
        let got = canon(s)
        for i in 0..<max(got.count, want.count) {
            let g = i < got.count ? got[i] : nil, w = i < want.count ? want[i] : nil
            if let g, let w, g.near(w) { continue }
            XCTFail("\(at), item \(i): got \(g.map(\.description) ?? "nothing"), want \(w.map(\.description) ?? "nothing")")
            return
        }
    }

    // MARK: Where things stand

    private func seen(_ s: RoadmapScene, _ want: Seen, _ at: String) {
        RoadmapFixture.assertClose([s.a, s.b, s.you.x, s.you.y, s.x0, s.sw], [want.a, want.b] + want.you + [want.x0, want.sw], accuracy: 1e-3, at + " seen")
    }

    /// The goals: where each stands, where its words are when they show, and its branch.
    private func marks(_ s: RoadmapScene, _ want: [Mark], _ at: String) {
        XCTAssertEqual(s.marks.map(\.goal), want.map(\.goal), at + " goals")
        for (m, w) in zip(s.marks, want) {
            let at = "\(at), goal \(w.goal)"
            RoadmapFixture.assertClose([m.center.x, m.center.y], [w.x, w.y], at)
            XCTAssertEqual(m.box == nil, w.box == nil, at + " box")
            if let a = m.box, let b = w.box { RoadmapFixture.assertClose([a.minX, a.minY, a.width, a.height], b, at + " box") }
            XCTAssertEqual([m.hidden, m.done], [w.hidden, w.done], at)
            XCTAssertEqual(m.points.count, w.points, at + " points")
            if let first = m.points.first, let last = m.points.last {
                RoadmapFixture.assertClose([first.x, first.y, last.x, last.y], w.ends, at + " ends")
            }
        }
    }

    /// The ruler's words that can be touched.
    private func rules(_ s: RoadmapScene, _ want: [Rule], _ at: String) {
        XCTAssertEqual(s.rules.map(\.stretch), want.map(\.stretch), at + " rules")
        for (r, w) in zip(s.rules, want) {
            RoadmapFixture.assertClose([r.rect.minX, r.rect.minY, r.rect.width, r.rect.height], w.rect, at + " rule \(w.stretch.a)")
        }
    }

    // MARK: Frames

    /// A phone's year; an iPad with a goal open and another pointed at; a phone's week and month with a day pointed at; the
    /// road growing while a step got done; an iPad with a month open from the ruler; eight goals on a phone; no goals.
    func testTheFramesAsTheWebPaintsThem() {
        XCTAssertFalse(Self.F.scenes.isEmpty)
        for f in Self.F.scenes {
            let s = RoadmapScene(.init(world: RoadmapFixture.world(f.world), width: f.width, height: f.height, view: f.view.view,
                                       hover: f.hover?.pick, hoverFromRule: f.hoverFromRule, selected: f.selected?.pick,
                                       blocks: f.blocks.map(RoadmapFixture.rect), inset: f.inset, now: f.now, grow: f.grow,
                                       lit: f.lit.map { RoadmapScene.Lit(goal: $0.goal, k: $0.k, strong: $0.strong) }, measure: RoadmapFixture.measure))
            seen(s, f.seen, f.name)
            marks(s, f.marks, f.name)
            rules(s, f.rules, f.name)
            drawn(s, f.drawn.map(\.canon), f.name)
        }
    }

    // MARK: A touch

    private static var camera: RoadmapCamera {
        RoadmapCamera(world: RoadmapFixture.world(F.touch.world), vh: F.touch.height, top: F.touch.top)
    }

    private func scene(_ v: RoadmapView) -> RoadmapScene {
        let T = Self.F.touch
        return RoadmapScene(.init(world: RoadmapFixture.world(T.world), width: T.width, height: T.height, view: v, blocks: T.blocks.map(RoadmapFixture.rect),
                                  measure: RoadmapFixture.measure))
    }

    /// What a pointer lands on, as on the web: a goal (its ring, its words, its branch), a stretch of the road behind you
    /// (a week from afar, a day close up), a word of the ruler, or nothing.
    func testWhatAPointerLandsOn() {
        let T = Self.F.touch, camera = Self.camera
        XCTAssertFalse(T.views.isEmpty)
        for points in T.views {
            let v = points.view.view, s = scene(v)
            XCTAssertFalse(points.picks.isEmpty, points.name)
            for p in points.picks {
                XCTAssertEqual(s.pick(CGPoint(x: p.x, y: p.y), camera: camera, view: v, width: T.width), p.pick?.pick, "\(points.name) at (\(p.x), \(p.y))")
            }
        }
    }

    /// A finger reaches further than a pointer: every target at least 44 points across.
    func testAFingerReachesFurther() throws {
        let T = Self.F.touch, camera = Self.camera
        let v = try XCTUnwrap(T.views.first { $0.name == "year" }, "the year's view").view.view
        let s = scene(v)
        let ring = try XCTUnwrap(s.marks.first { !$0.done })
        let off = CGPoint(x: ring.center.x, y: ring.center.y + 20)
        XCTAssertNotEqual(s.pick(off, camera: camera, view: v, width: T.width), .goal(ring.goal))
        XCTAssertEqual(s.pick(off, camera: camera, view: v, width: T.width, reach: .finger), .goal(ring.goal))
        let rule = try XCTUnwrap(s.rules.first)
        let below = CGPoint(x: rule.rect.midX, y: rule.rect.maxY + 6)
        XCTAssertNotEqual(s.pick(below, camera: camera, view: v, width: T.width), .stretch(rule.stretch))
        XCTAssertEqual(s.pick(below, camera: camera, view: v, width: T.width, reach: .finger), .stretch(rule.stretch))
    }

    /// Words too long for the room are cut, with an ellipsis; nothing when not even a letter fits.
    func testWordsCutToTheRoom() {
        let font = RoadmapScene.Font(size: 14, weight: 600)
        XCTAssertEqual(RoadmapScene.fit("Portfolio site", 200, font, RoadmapFixture.measure), "Portfolio site")
        XCTAssertEqual(RoadmapScene.fit("Portfolio site", 60, font, RoadmapFixture.measure), "Portfol…")
        XCTAssertEqual(RoadmapScene.fit("Speak Polish", 50, font, RoadmapFixture.measure), "Speak…")
        XCTAssertEqual(RoadmapScene.fit("Portfolio site", 10, font, RoadmapFixture.measure), "")
    }
}
