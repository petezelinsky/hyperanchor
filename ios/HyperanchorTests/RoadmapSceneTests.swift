import XCTest
@testable import Hyperanchor

/// Frames of the Roadmap as the web's `draw` paints them (src/components/roadmap/draw.ts, run in node on RoadmapFixture,
/// words 7.5 points a character): what is drawn, in order (the road, the strands, the goals, the ruler and the words),
/// where the goals and the ruler's words stand, and what a touch lands on.
final class RoadmapSceneTests: XCTestCase {
    override func setUp() {
        super.setUp()
        DayKey.weekStart = 1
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
    private func drawn(_ s: RoadmapScene, _ want: [Canon], file: StaticString = #filePath, line: UInt = #line) {
        let got = canon(s)
        for i in 0..<max(got.count, want.count) {
            let g = i < got.count ? got[i] : nil, w = i < want.count ? want[i] : nil
            if let g, let w, g.near(w) { continue }
            XCTFail("item \(i): got \(g.map(\.description) ?? "nothing"), want \(w.map(\.description) ?? "nothing")", file: file, line: line)
            return
        }
    }

    // MARK: Where things stand

    private func seen(_ s: RoadmapScene, a: Double, b: Double, you: [Double], x0: Double, sw: Double, file: StaticString = #filePath, line: UInt = #line) {
        RoadmapFixture.assertClose([s.a, s.b, s.you.x, s.you.y, s.x0, s.sw], [a, b] + you + [x0, sw], accuracy: 1e-3, "seen", file: file, line: line)
    }

    private struct Hit {
        var goal: String, x: Double, y: Double, box: CGRect?, hidden: Bool, done: Bool, points: Int, ends: [Double]
    }

    private func H(_ goal: String, _ x: Double, _ y: Double, box: CGRect?, hidden: Bool, done: Bool, points: Int, ends: [Double]) -> Hit {
        Hit(goal: goal, x: x, y: y, box: box, hidden: hidden, done: done, points: points, ends: ends)
    }

    /// The goals: where each stands, where its words are when they show, and its branch.
    private func marks(_ s: RoadmapScene, _ want: [Hit], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(s.marks.map(\.goal), want.map(\.goal), file: file, line: line)
        for (m, w) in zip(s.marks, want) {
            let at = "goal \(w.goal)"
            RoadmapFixture.assertClose([m.center.x, m.center.y], [w.x, w.y], at, file: file, line: line)
            XCTAssertEqual(m.box == nil, w.box == nil, at + " box", file: file, line: line)
            if let a = m.box, let b = w.box {
                RoadmapFixture.assertClose([a.minX, a.minY, a.width, a.height], [b.minX, b.minY, b.width, b.height], at + " box", file: file, line: line)
            }
            XCTAssertEqual([m.hidden, m.done], [w.hidden, w.done], at, file: file, line: line)
            XCTAssertEqual(m.points.count, w.points, at + " points", file: file, line: line)
            if let first = m.points.first, let last = m.points.last {
                RoadmapFixture.assertClose([first.x, first.y, last.x, last.y], w.ends, at + " ends", file: file, line: line)
            }
        }
    }

    private struct Word {
        var stretch: RoadmapPick.Stretch, rect: CGRect
    }

    private func R(_ kind: RoadmapPick.Stretch.Kind, _ a: Int, _ b: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Word {
        Word(stretch: .init(kind: kind, a: a, b: b), rect: CGRect(x: x, y: y, width: w, height: h))
    }

    /// The ruler's words that can be touched.
    private func rules(_ s: RoadmapScene, _ want: [Word], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(s.rules.map(\.stretch), want.map(\.stretch), file: file, line: line)
        for (r, w) in zip(s.rules, want) {
            RoadmapFixture.assertClose([r.rect.minX, r.rect.minY, r.rect.width, r.rect.height], [w.rect.minX, w.rect.minY, w.rect.width, w.rect.height],
                                       "rule \(w.stretch.a)", file: file, line: line)
        }
    }

    // MARK: Frames

    /// A phone's first look: the year, every goal ahead, the road behind you as wide as it was hard.
    func testAPhonesYear() {
        let s = RoadmapScene(.init(world: RoadmapFixture.A, width: 393, height: 700, view: RoadmapView(z: 1.7404533698463385, cy: -142.8330419580418),
                                   blocks: [CGRect(x: -2, y: 0, width: 388, height: 142)], measure: RoadmapFixture.measure))
        seen(s, a: 20682.929, b: 21066.7371, you: [191, 490], x0: 191, sw: 5.6)
        marks(s, [
            H("g6", 243.2136, 486.5191, box: CGRect(x: 251.7136, y: 473.5191, width: 93, height: 26), hidden: false, done: false, points: 15, ends: [202.2, 486.5191, 236.7136, 486.5191]),
            H("g2", 138.7864, 344.4881, box: CGRect(x: 7.2864, y: 331.4881, width: 123, height: 26), hidden: false, done: false, points: 15, ends: [179.8, 463.1553, 145.2864, 344.4881]),
            H("g1", 243.2136, 238.3204, box: CGRect(x: 251.7136, y: 225.3204, width: 123, height: 26), hidden: false, done: false, points: 15, ends: [196.6, 356.9877, 236.7136, 238.3204]),
            H("g3", 138.7864, 184.3663, box: CGRect(x: 14.7864, y: 171.3663, width: 116, height: 26), hidden: false, done: false, points: 15, ends: [185.4, 303.0336, 145.2864, 184.3663]),
            H("g5", 191, 160, box: CGRect(x: 200.5, y: 147, width: 101, height: 26), hidden: false, done: false, points: 21, ends: [191, 303.0336, 191, 163.0336]),
            H("g4", 191, 516, box: CGRect(x: 206.5796, y: 503, width: 176, height: 26), hidden: false, done: true, points: 0, ends: []),
        ])
        rules(s, [
            R(.month, 20697, 20727, 6, 618.4033, 88, 30),
            R(.month, 20727, 20758, 6, 565.3195, 50.5, 30),
            R(.month, 20758, 20788, 6, 512.2357, 50.5, 30),
            R(.month, 20788, 20819, 6, 459.1518, 50.5, 30),
            R(.month, 20819, 20850, 6, 405.1978, 88, 30),
            R(.month, 20850, 20878, 6, 353.8544, 50.5, 30),
            R(.month, 20878, 20909, 6, 302.511, 50.5, 30),
            R(.month, 20909, 20939, 6, 249.4272, 50.5, 30),
            R(.month, 20939, 20970, 6, 196.3434, 50.5, 30),
            R(.month, 20970, 21000, 6, 143.2595, 50.5, 30),
        ])
        drawn(s, [
            C("tick", [660.5]),
            C("label", [20, 633.9033, 12, 500], "ink3", 1, "Sep 2026", ""),
            C("tick", [607.5]),
            C("label", [20, 580.8195, 12, 500], "ink3", 1, "Oct", ""),
            C("tick", [553.5]),
            C("label", [20, 527.7357, 12, 500], "ink3", 1, "Nov", ""),
            C("tick", [501.5]),
            C("label", [20, 474.6518, 12, 600], "ink", 1, "Dec", ""),
            C("tick", [447.5]),
            C("label", [20, 420.6978, 12, 500], "ink3", 1, "Jan 2027", ""),
            C("tick", [393.5]),
            C("label", [20, 369.3544, 12, 500], "ink3", 1, "Feb", ""),
            C("tick", [344.5]),
            C("label", [20, 318.011, 12, 500], "ink3", 1, "Mar", ""),
            C("tick", [291.5]),
            C("label", [20, 264.9272, 12, 500], "ink3", 1, "Apr", ""),
            C("tick", [238.5]),
            C("label", [20, 211.8434, 12, 500], "ink3", 1, "May", ""),
            C("tick", [184.5]),
            C("label", [20, 158.7595, 12, 500], "ink3", 1, "Jun", ""),
            C("band", [112, 177.1277, 490, 177.2511, 546, 205, 598.5942, 204.6927, 544, 204.8723, 490, 191, 598.5942, 14], "past"),
            C("branch", [202.2, 490, 202.2, 486.5191, 202.2, 486.5191, 216.8198, 486.5191, 236.7136, 486.5191, 6.2, -1], "ink"),
            C("branch", [179.8, 490, 179.8, 463.1553, 179.8, 389.5816, 165.1802, 344.4881, 145.2864, 344.4881, 6.2, -1], "ink"),
            C("branch", [196.6, 490, 196.6, 356.9877, 196.6, 283.414, 211.2198, 238.3204, 236.7136, 238.3204, 6.2, -1], "ink"),
            C("branch", [185.4, 490, 185.4, 303.0336, 185.4, 229.4599, 170.7802, 184.3663, 145.2864, 184.3663, 6.2, -1], "ink"),
            C("line", [191, 490, 191, 165.5, 6.2, -1], "ink"),
            C("ring", [243.2136, 486.5191, 6.1, 2.4], "ink"),
            C("ring", [138.7864, 344.4881, 6.1, 2.4], "ink"),
            C("ring", [243.2136, 238.3204, 6.1, 2.4], "ink"),
            C("ring", [138.7864, 184.3663, 6.1, 2.4], "ink"),
            C("ring", [191, 160, 6.1, 2.4], "ink"),
            C("disc", [191, 516, 9], "land"),
            C("disc", [191, 516, 6.5], "ink"),
            C("label", [260.7136, 487.0191, 13.5, 600], "ink", 1, "Tax return", "H"),
            C("label", [121.2864, 344.9881, 13.5, 600], "ink", 1, "Portfolio site", "RH"),
            C("label", [260.7136, 238.8204, 13.5, 600], "ink", 1, "Half-marathon…", "H"),
            C("label", [121.2864, 184.8663, 13.5, 600], "ink", 1, "Speak Polish…", "RH"),
            C("label", [209.5, 160.5, 13.5, 600], "ink", 1, "Sleep by 11", "H"),
            C("label", [215.5796, 516.5, 13.5, 600], "ink2", 1, "Read 12 books this y…", "H"),
            C("label", [217, 599.0942, 12.5, 500], "ink3", 1, "Start · Oct 6", "H"),
        ])
    }

    /// An iPad with a goal open in the panel and another under the pointer: the open one's way stays dark, the rest step back.
    func testAnIPadWithAGoalOpenAndAnotherPointedAt() {
        let s = RoadmapScene(.init(world: RoadmapFixture.A, width: 820, height: 1100, view: RoadmapView(z: 3.512551346417156, cy: -147.80223492723476),
                                   hover: .goal("g2"), selected: .goal("g1"),
                                   blocks: [CGRect(x: 164, y: 0, width: 468, height: 166), CGRect(x: 464, y: 0, width: 356, height: 1100)],
                                   inset: 352, measure: RoadmapFixture.measure))
        seen(s, a: 20727.776, b: 21031.8285, you: [398, 850], x0: 398, sw: 5.6)
        marks(s, [
            H("g6", 508, 842.9749, box: nil, hidden: true, done: false, points: 15, ends: [409.2, 842.9749, 501.5, 842.9749]),
            H("g2", 288, 556.3304, box: CGRect(x: 156.5, y: 543.3304, width: 123, height: 26), hidden: false, done: false, points: 15, ends: [386.8, 706.3304, 294.5, 556.3304]),
            H("g1", 508, 342.0648, box: nil, hidden: true, done: false, points: 15, ends: [403.6, 492.0648, 501.5, 342.0648]),
            H("g3", 288, 233.1757, box: CGRect(x: 66.5, y: 220.1757, width: 213, height: 26), hidden: false, done: false, points: 15, ends: [392.4, 383.1757, 294.5, 233.1757]),
            H("g5", 398, 184, box: nil, hidden: true, done: false, points: 29, ends: [398, 383.1757, 398, 187.1757]),
            H("g4", 398, 879.4852, box: nil, hidden: true, done: true, points: 0, ends: []),
        ])
        rules(s, [
            R(.month, 20727, 20758, 6, 1017.2812, 118, 30),
            R(.month, 20758, 20788, 6, 910.1483, 88, 30),
            R(.month, 20788, 20819, 6, 803.0155, 88, 30),
            R(.month, 20819, 20850, 6, 694.1264, 118, 30),
            R(.month, 20850, 20878, 6, 590.5062, 88, 30),
            R(.month, 20878, 20909, 6, 486.8859, 65.5, 30),
            R(.month, 20909, 20939, 6, 379.7531, 65.5, 30),
            R(.month, 20939, 20970, 6, 272.6203, 50.5, 30),
            R(.month, 20970, 21000, 6, 165.4874, 58, 30),
            R(.month, 21000, 21031, 6, 58.3546, 58, 30),
        ])
        drawn(s, [
            C("tick", [1087.5]),
            C("label", [20, 1032.7812, 12, 500], "ink3", 1, "October 2026", ""),
            C("tick", [978.5]),
            C("label", [20, 925.6483, 12, 500], "ink3", 1, "November", ""),
            C("tick", [872.5]),
            C("label", [20, 818.5155, 12, 600], "ink", 1, "December", ""),
            C("tick", [764.5]),
            C("label", [20, 709.6264, 12, 500], "ink3", 1, "January 2027", ""),
            C("tick", [655.5]),
            C("label", [20, 606.0062, 12, 500], "ink3", 1, "February", ""),
            C("tick", [556.5]),
            C("label", [20, 502.3859, 12, 500], "ink3", 1, "March", ""),
            C("tick", [447.5]),
            C("label", [20, 395.2531, 12, 500], "ink3", 1, "April", ""),
            C("tick", [342.5]),
            C("label", [20, 288.1203, 12, 500], "ink3", 1, "May", ""),
            C("tick", [233.5]),
            C("label", [20, 180.9874, 12, 500], "ink3", 1, "June", ""),
            C("tick", [128.5]),
            C("label", [20, 73.8546, 12, 500], "ink3", 1, "July", ""),
            C("tick", [19.5]),
            C("band", [222, 384, 850, 384.9462, 960, 411.0519, 1069.1629, 411.0538, 960, 412, 850, 398, 1069.1629, 13.0519], "past"),
            C("branch", [409.2, 850, 409.2, 842.9749, 409.2, 842.9749, 440, 842.9749, 501.5, 842.9749, 6.2, -1], "dim"),
            C("branch", [386.8, 850, 386.8, 706.3304, 386.8, 613.3304, 356, 556.3304, 294.5, 556.3304, 6.2, -1], "dimHov"),
            C("branch", [392.4, 850, 392.4, 383.1757, 392.4, 290.1757, 361.6, 233.1757, 294.5, 233.1757, 6.2, -1], "dim"),
            C("line", [398, 850, 398, 189.5, 6.2, -1], "dim"),
            C("branch", [403.6, 850, 403.6, 492.0648, 403.6, 399.0648, 434.4, 342.0648, 501.5, 342.0648, 6.2, -1], "ink"),
            C("ring", [508, 842.9749, 6.1, 2.4], "tick"),
            C("disc", [288, 556.3304, 15.5], "halo"),
            C("ring", [288, 556.3304, 6.1, 3], "dimHov"),
            C("disc", [508, 342.0648, 15.5], "sel"),
            C("ring", [508, 342.0648, 6.1, 3], "ink"),
            C("ring", [288, 233.1757, 6.1, 2.4], "tick"),
            C("ring", [398, 184, 6.1, 2.4], "tick"),
            C("disc", [398, 879.4852, 9], "land"),
            C("disc", [398, 879.4852, 6.5], "tick"),
            C("label", [270.5, 233.6757, 14.5, 600], "ink3", 1, "Speak Polish at the market", "RH"),
            C("label", [270.5, 556.8304, 14.5, 600], "ink", 1, "Portfolio site", "RH"),
            C("label", [270.5, 574.8304, 12.5, 400], "ink3", 1, "Feb 28, 2027 · 83 days", "RH"),
        ])
    }

    /// A phone's week: a day open, another pointed at on the ruler.
    func testAPhonesWeekWithADayOpenAndAnotherPointedAtOnTheRuler() {
        let s = RoadmapScene(.init(world: RoadmapFixture.A, width: 393, height: 700, view: RoadmapView(z: 144, cy: -63.25613102175743),
                                   hover: .stretch(.init(kind: .day, a: 20792, b: 20793)), hoverFromRule: true,
                                   selected: .stretch(.init(kind: .day, a: 20793, b: 20794)),
                                   blocks: [CGRect(x: -2, y: 0, width: 388, height: 142)], measure: RoadmapFixture.measure))
        seen(s, a: 20792.9367, b: 20797.3622, you: [191, 462], x0: 191, sw: 5.6)
        marks(s, [
            H("g6", 257, 155.3864, box: CGRect(x: 265.5, y: 142.3864, width: 93, height: 26), hidden: false, done: false, points: 15, ends: [202.2, 305.3864, 250.5, 155.3864]),
            H("g2", 125, -11595.8444, box: nil, hidden: false, done: false, points: 15, ends: [179.8, -11445.8444, 131.5, -11595.8444]),
            H("g1", 257, -20379.8444, box: nil, hidden: false, done: false, points: 15, ends: [196.6, -20229.8444, 250.5, -20379.8444]),
            H("g3", 125, -24843.8444, box: nil, hidden: false, done: false, points: 15, ends: [185.4, -24693.8444, 131.5, -24843.8444]),
            H("g5", 191, -26859.8444, box: nil, hidden: false, done: false, points: 310, ends: [191, -24693.8444, 191, -26856.8444]),
            H("g4", 191, 1682.8829, box: nil, hidden: false, done: true, points: 0, ends: []),
        ])
        rules(s, [
            R(.day, 20793, 20794, 6, 587.8829, 65.5, 30),
            R(.day, 20794, 20795, 6, 428.5192, 65.5, 30),
            R(.day, 20795, 20796, 6, 269.1556, 65.5, 30),
        ])
        drawn(s, [
            C("tick", [675.5]),
            C("pill", [10, 589.8829, 57.5, 26], "sel"),
            C("label", [20, 603.3829, 12, 600], "ink", 1, "Sun 6", ""),
            C("tick", [531.5]),
            C("label", [20, 444.0192, 12, 600], "ink", 1, "Today", ""),
            C("tick", [356.5]),
            C("label", [20, 284.6556, 12, 500], "ink3", 1, "Tue 8", ""),
            C("tick", [212.5]),
            C("band", [248, 182.371, 462, 177.7042, 586, 202.4844, 708, 204.2124, 584, 199.629, 462], "past"),
            C("band", [36, 178.7231, 674.8829, 179.1539, 692.8829, 202.4844, 708, 202.894, 690.8829, 203.2769, 674.8829], "pastHov"),
            C("band", [146, 180.0032, 530.8829, 177, 602.8829, 203.2769, 674.8829, 205, 602.8829, 201.9968, 530.8829], "pastOn"),
            C("branch", [202.2, 462, 202.2, 305.3864, 202.2, 212.3864, 220.68, 155.3864, 250.5, 155.3864, 6.2, -1], "ink"),
            C("branch", [179.8, 462, 179.8, -11445.8444, 179.8, -11538.8444, 161.32, -11595.8444, 131.5, -11595.8444, 6.2, -1], "ink"),
            C("branch", [196.6, 462, 196.6, -20229.8444, 196.6, -20322.8444, 215.08, -20379.8444, 250.5, -20379.8444, 6.2, -1], "ink"),
            C("branch", [185.4, 462, 185.4, -24693.8444, 185.4, -24786.8444, 166.92, -24843.8444, 131.5, -24843.8444, 6.2, -1], "ink"),
            C("line", [191, 462, 191, -26854.3444, 6.2, -1], "ink"),
            C("ring", [257, 155.3864, 6.1, 2.4], "ink"),
            C("label", [274.5, 155.8864, 13.5, 600], "ink", 1, "Tax return", "H"),
        ])
    }

    /// A phone's month with a day pointed at on the road.
    func testAPhonesMonthWithADayPointedAtOnTheRoad() {
        let s = RoadmapScene(.init(world: RoadmapFixture.A, width: 393, height: 700, view: RoadmapView(z: 26, cy: -66.7019230769228),
                                   hover: .stretch(.init(kind: .day, a: 20789, b: 20790)),
                                   blocks: [CGRect(x: -2, y: 0, width: 388, height: 142)], measure: RoadmapFixture.measure))
        seen(s, a: 20785.8558, b: 20811.5481, you: [191, 462], x0: 191, sw: 5.6)
        marks(s, [
            H("g6", 257, 410, box: CGRect(x: 265.5, y: 397, width: 93, height: 26), hidden: false, done: false, points: 15, ends: [202.2, 448, 250.5, 410]),
            H("g2", 125, -1711.75, box: nil, hidden: false, done: false, points: 15, ends: [179.8, -1561.75, 131.5, -1711.75]),
            H("g1", 257, -3297.75, box: nil, hidden: false, done: false, points: 15, ends: [196.6, -3147.75, 250.5, -3297.75]),
            H("g3", 125, -4103.75, box: nil, hidden: false, done: false, points: 15, ends: [185.4, -3953.75, 131.5, -4103.75]),
            H("g5", 191, -4467.75, box: nil, hidden: false, done: false, points: 74, ends: [191, -3953.75, 191, -4464.75]),
            H("g4", 191, 680.25, box: CGRect(x: 202.8261, y: 667.25, width: 183, height: 26), hidden: false, done: true, points: 0, ends: []),
        ])
        rules(s, [
            R(.week, 20787, 20794, 6, 548.25, 133, 30),
            R(.week, 20794, 20801, 6, 366.25, 103, 30),
            R(.week, 20801, 20808, 6, 184.25, 110.5, 30),
        ])
        drawn(s, [
            C("tick", [654.5]),
            C("label", [20, 563.75, 12, 500], "ink3", 1, "Nov 30 – Dec 6", ""),
            C("tick", [472.5]),
            C("label", [20, 381.75, 12, 600], "ink", 1, "Dec 7 – 13", ""),
            C("tick", [290.5]),
            C("label", [20, 199.75, 12, 500], "ink3", 1, "Dec 14 – 20", ""),
            C("band", [248, 177, 462, 181.078, 586, 200.5848, 708, 200.8656, 584, 205, 462], "past"),
            C("band", [28, 181.3531, 576.25, 180.9522, 590.25, 201.4565, 602.25, 200.9855, 588.25, 200.6469, 576.25], "pastHov"),
            C("branch", [202.2, 462, 202.2, 448, 202.2, 424.44, 220.68, 410, 250.5, 410, 6.2, -1], "ink"),
            C("branch", [179.8, 462, 179.8, -1561.75, 179.8, -1654.75, 161.32, -1711.75, 131.5, -1711.75, 6.2, -1], "ink"),
            C("branch", [196.6, 462, 196.6, -3147.75, 196.6, -3240.75, 215.08, -3297.75, 250.5, -3297.75, 6.2, -1], "ink"),
            C("branch", [185.4, 462, 185.4, -3953.75, 185.4, -4046.75, 166.92, -4103.75, 131.5, -4103.75, 6.2, -1], "ink"),
            C("line", [191, 462, 191, -4462.25, 6.2, -1], "ink"),
            C("ring", [257, 410, 6.1, 2.4], "ink"),
            C("disc", [191, 680.25, 9], "land"),
            C("disc", [191, 680.25, 6.5], "ink"),
            C("label", [274.5, 410.5, 13.5, 600], "ink", 1, "Tax return", "H"),
            C("label", [211.8261, 680.75, 13.5, 600], "ink2", 1, "Read 12 books this ye…", "H"),
        ])
    }

    /// Arriving, the road half grown, while a step just got done: you a little back, the light running strong to its goal.
    func testTheRoadGrowingWhileAStepGotDone() {
        let s = RoadmapScene(.init(world: RoadmapFixture.A, width: 393, height: 700, view: RoadmapView(z: 1.7404533698463385, cy: -142.8330419580418),
                                   blocks: [CGRect(x: -2, y: 0, width: 388, height: 142)], now: 20794.24423076923, grow: 0.5,
                                   lit: .init(goal: "g2", k: 0.7, strong: true), measure: RoadmapFixture.measure))
        seen(s, a: 20682.929, b: 21066.7371, you: [191, 490.2611], x0: 191, sw: 5.6)
        marks(s, [
            H("g6", 243.2136, 486.5191, box: CGRect(x: 251.7136, y: 473.5191, width: 93, height: 26), hidden: false, done: false, points: 15, ends: [202.2, 486.5191, 236.7136, 486.5191]),
            H("g2", 138.7864, 344.4881, box: CGRect(x: 7.2864, y: 331.4881, width: 123, height: 26), hidden: false, done: false, points: 15, ends: [179.8, 463.1553, 145.2864, 344.4881]),
            H("g1", 243.2136, 238.3204, box: CGRect(x: 251.7136, y: 225.3204, width: 123, height: 26), hidden: false, done: false, points: 15, ends: [196.6, 356.9877, 236.7136, 238.3204]),
            H("g3", 138.7864, 184.3663, box: nil, hidden: false, done: false, points: 15, ends: [185.4, 303.0336, 145.2864, 184.3663]),
            H("g5", 191, 160, box: nil, hidden: false, done: false, points: 21, ends: [191, 303.0336, 191, 163.0336]),
            H("g4", 191, 516.2611, box: CGRect(x: 206.587, y: 503.2611, width: 176, height: 26), hidden: false, done: true, points: 0, ends: []),
        ])
        rules(s, [
            R(.month, 20697, 20727, 6, 618.4033, 88, 30),
            R(.month, 20727, 20758, 6, 565.3195, 50.5, 30),
            R(.month, 20758, 20788, 6, 512.2357, 50.5, 30),
            R(.month, 20788, 20819, 6, 459.1518, 50.5, 30),
            R(.month, 20819, 20850, 6, 405.1978, 88, 30),
            R(.month, 20850, 20878, 6, 353.8544, 50.5, 30),
            R(.month, 20878, 20909, 6, 302.511, 50.5, 30),
            R(.month, 20909, 20939, 6, 249.4272, 50.5, 30),
            R(.month, 20939, 20970, 6, 196.3434, 50.5, 30),
            R(.month, 20970, 21000, 6, 143.2595, 50.5, 30),
        ])
        drawn(s, [
            C("tick", [660.5]),
            C("label", [20, 633.9033, 12, 500], "ink3", 1, "Sep 2026", ""),
            C("tick", [607.5]),
            C("label", [20, 580.8195, 12, 500], "ink3", 1, "Oct", ""),
            C("tick", [553.5]),
            C("label", [20, 527.7357, 12, 500], "ink3", 1, "Nov", ""),
            C("tick", [501.5]),
            C("label", [20, 474.6518, 12, 600], "ink", 1, "Dec", ""),
            C("tick", [447.5]),
            C("label", [20, 420.6978, 12, 500], "ink3", 1, "Jan 2027", ""),
            C("tick", [393.5]),
            C("label", [20, 369.3544, 12, 500], "ink3", 1, "Feb", ""),
            C("tick", [344.5]),
            C("label", [20, 318.011, 12, 500], "ink3", 1, "Mar", ""),
            C("tick", [291.5]),
            C("label", [20, 264.9272, 12, 500], "ink3", 1, "Apr", ""),
            C("tick", [238.5]),
            C("label", [20, 211.8434, 12, 500], "ink3", 1, "May", ""),
            C("tick", [184.5]),
            C("label", [20, 158.7595, 12, 500], "ink3", 1, "Jun", ""),
            C("band", [112, 177.1461, 490.2611, 177.2446, 546.2611, 205, 598.5942, 204.7004, 544.2611, 204.8539, 490.2611, 191, 598.5942, 14], "past"),
            C("branch", [202.2, 490.2611, 202.2, 486.5191, 202.2, 486.5191, 216.8198, 486.5191, 236.7136, 486.5191, 6.2, 193.7506], "ink"),
            C("branch", [179.8, 490.2611, 179.8, 463.1553, 179.8, 389.5816, 165.1802, 344.4881, 145.2864, 344.4881, 6.2, 193.7506], "ink"),
            C("branch", [196.6, 490.2611, 196.6, 356.9877, 196.6, 283.414, 211.2198, 238.3204, 236.7136, 238.3204, 6.2, 193.7506], "ink"),
            C("branch", [185.4, 490.2611, 185.4, 303.0336, 185.4, 229.4599, 170.7802, 184.3663, 145.2864, 184.3663, 6.2, 193.7506], "ink"),
            C("line", [191, 490.2611, 191, 165.5, 6.2, 193.7506], "ink"),
            C("glint", [179.8, 472.2611, 463.1553, 3.1, 0.6411, 193.7506]),
            C("ring", [243.2136, 486.5191, 6.1, 2.4], "ink"),
            C("ring", [138.7864, 344.4881, 6.1, 2.4], "ink"),
            C("circle", [138.7864, 344.4881, 12.4474, 1.5], "ink", 0.3947),
            C("ring", [243.2136, 238.3204, 6.1, 2.4], "ink"),
            C("disc", [191, 516.2611, 9], "land"),
            C("disc", [191, 516.2611, 6.5], "ink"),
            C("label", [260.7136, 487.0191, 13.5, 600], "ink", 1, "Tax return", "H"),
            C("label", [121.2864, 344.9881, 13.5, 600], "ink", 1, "Portfolio site", "RH"),
            C("label", [260.7136, 238.8204, 13.5, 600], "ink", 1, "Half-marathon…", "H"),
            C("label", [215.587, 516.7611, 13.5, 600], "ink2", 1, "Read 12 books this y…", "H"),
            C("label", [217, 599.0942, 12.5, 500], "ink3", 1, "Start · Oct 6", "H"),
        ])
    }

    /// An iPad with a month open from the ruler, its panel at the side.
    func testAnIPadWithAMonthOpenFromTheRuler() {
        let s = RoadmapScene(.init(world: RoadmapFixture.A, width: 820, height: 1100, view: RoadmapView(z: 3.512551346417156, cy: -147.80223492723476),
                                   selected: .stretch(.init(kind: .month, a: 20788, b: 20819)),
                                   blocks: [CGRect(x: 164, y: 0, width: 468, height: 166), CGRect(x: 464, y: 0, width: 356, height: 1100)],
                                   inset: 352, measure: RoadmapFixture.measure))
        seen(s, a: 20727.776, b: 21031.8285, you: [398, 850], x0: 398, sw: 5.6)
        marks(s, [
            H("g6", 508, 842.9749, box: nil, hidden: true, done: false, points: 15, ends: [409.2, 842.9749, 501.5, 842.9749]),
            H("g2", 288, 556.3304, box: CGRect(x: 156.5, y: 543.3304, width: 123, height: 26), hidden: false, done: false, points: 15, ends: [386.8, 706.3304, 294.5, 556.3304]),
            H("g1", 508, 342.0648, box: nil, hidden: true, done: false, points: 15, ends: [403.6, 492.0648, 501.5, 342.0648]),
            H("g3", 288, 233.1757, box: CGRect(x: 66.5, y: 220.1757, width: 213, height: 26), hidden: false, done: false, points: 15, ends: [392.4, 383.1757, 294.5, 233.1757]),
            H("g5", 398, 184, box: nil, hidden: true, done: false, points: 29, ends: [398, 383.1757, 398, 187.1757]),
            H("g4", 398, 879.4852, box: nil, hidden: true, done: true, points: 0, ends: []),
        ])
        rules(s, [
            R(.month, 20727, 20758, 6, 1017.2812, 118, 30),
            R(.month, 20758, 20788, 6, 910.1483, 88, 30),
            R(.month, 20788, 20819, 6, 803.0155, 88, 30),
            R(.month, 20819, 20850, 6, 694.1264, 118, 30),
            R(.month, 20850, 20878, 6, 590.5062, 88, 30),
            R(.month, 20878, 20909, 6, 486.8859, 65.5, 30),
            R(.month, 20909, 20939, 6, 379.7531, 65.5, 30),
            R(.month, 20939, 20970, 6, 272.6203, 50.5, 30),
            R(.month, 20970, 21000, 6, 165.4874, 58, 30),
            R(.month, 21000, 21031, 6, 58.3546, 58, 30),
        ])
        drawn(s, [
            C("tick", [1087.5]),
            C("label", [20, 1032.7812, 12, 500], "ink3", 1, "October 2026", ""),
            C("tick", [978.5]),
            C("label", [20, 925.6483, 12, 500], "ink3", 1, "November", ""),
            C("tick", [872.5]),
            C("pill", [10, 805.0155, 80, 26], "sel"),
            C("label", [20, 818.5155, 12, 600], "ink", 1, "December", ""),
            C("tick", [764.5]),
            C("label", [20, 709.6264, 12, 500], "ink3", 1, "January 2027", ""),
            C("tick", [655.5]),
            C("label", [20, 606.0062, 12, 500], "ink3", 1, "February", ""),
            C("tick", [556.5]),
            C("label", [20, 502.3859, 12, 500], "ink3", 1, "March", ""),
            C("tick", [447.5]),
            C("label", [20, 395.2531, 12, 500], "ink3", 1, "April", ""),
            C("tick", [342.5]),
            C("label", [20, 288.1203, 12, 500], "ink3", 1, "May", ""),
            C("tick", [233.5]),
            C("label", [20, 180.9874, 12, 500], "ink3", 1, "June", ""),
            C("tick", [128.5]),
            C("label", [20, 73.8546, 12, 500], "ink3", 1, "July", ""),
            C("tick", [19.5]),
            C("band", [222, 384, 850, 384.9462, 960, 411.0519, 1069.1629, 411.0538, 960, 412, 850, 398, 1069.1629, 13.0519], "past"),
            C("band", [26, 384, 850, 385.1793, 862, 409.937, 872.4601, 410.8207, 862, 412, 850], "pastOn"),
            C("branch", [409.2, 850, 409.2, 842.9749, 409.2, 842.9749, 440, 842.9749, 501.5, 842.9749, 6.2, -1], "ink"),
            C("branch", [386.8, 850, 386.8, 706.3304, 386.8, 613.3304, 356, 556.3304, 294.5, 556.3304, 6.2, -1], "ink"),
            C("branch", [403.6, 850, 403.6, 492.0648, 403.6, 399.0648, 434.4, 342.0648, 501.5, 342.0648, 6.2, -1], "ink"),
            C("branch", [392.4, 850, 392.4, 383.1757, 392.4, 290.1757, 361.6, 233.1757, 294.5, 233.1757, 6.2, -1], "ink"),
            C("line", [398, 850, 398, 189.5, 6.2, -1], "ink"),
            C("ring", [508, 842.9749, 6.1, 2.4], "ink"),
            C("ring", [288, 556.3304, 6.1, 2.4], "ink"),
            C("ring", [508, 342.0648, 6.1, 2.4], "ink"),
            C("ring", [288, 233.1757, 6.1, 2.4], "ink"),
            C("ring", [398, 184, 6.1, 2.4], "ink"),
            C("disc", [398, 879.4852, 9], "land"),
            C("disc", [398, 879.4852, 6.5], "ink"),
            C("label", [270.5, 556.8304, 14.5, 600], "ink", 1, "Portfolio site", "RH"),
            C("label", [270.5, 233.6757, 14.5, 600], "ink", 1, "Speak Polish at the market", "RH"),
        ])
    }

    /// Eight goals on a phone: strands as narrow as they get, words that wait for room.
    func testACrowdedRoad() {
        let s = RoadmapScene(.init(world: RoadmapFixture.MANY, width: 393, height: 700, view: RoadmapView(z: 2.6063829787234165, cy: -84.10204081632688),
                                   blocks: [CGRect(x: -2, y: 0, width: 388, height: 142)], measure: RoadmapFixture.measure))
        seen(s, a: 20719.9551, b: 20976.249, you: [191, 490], x0: 191, sw: 3.5)
        marks(s, [
            H("m1", 257, 454.5213, box: CGRect(x: 265.5, y: 441.5213, width: 116, height: 26), hidden: false, done: false, points: 15, ends: [203.25, 476, 250.5, 454.5213]),
            H("m2", 125, 444.0957, box: CGRect(x: 8.5, y: 431.0957, width: 108, height: 26), hidden: false, done: false, points: 15, ends: [178.75, 476, 131.5, 444.0957]),
            H("m3", 257, 399.7872, box: CGRect(x: 265.5, y: 386.7872, width: 108, height: 26), hidden: false, done: false, points: 15, ends: [199.75, 476, 250.5, 399.7872]),
            H("m4", 125, 394.5745, box: CGRect(x: 8.5, y: 381.5745, width: 108, height: 26), hidden: false, done: false, points: 15, ends: [182.25, 476, 131.5, 394.5745]),
            H("m5", 257, 342.4468, box: CGRect(x: 265.5, y: 329.4468, width: 116, height: 26), hidden: false, done: false, points: 15, ends: [196.25, 476, 250.5, 342.4468]),
            H("m6", 125, 232.9787, box: CGRect(x: 8.5, y: 219.9787, width: 108, height: 26), hidden: false, done: false, points: 15, ends: [185.75, 382.9787, 131.5, 232.9787]),
            H("m7", 257, 196.4894, box: CGRect(x: 265.5, y: 183.4894, width: 86, height: 26), hidden: false, done: false, points: 15, ends: [192.75, 346.4894, 250.5, 196.4894]),
            H("m8", 189.25, 160, box: CGRect(x: 198.75, y: 147, width: 176, height: 26), hidden: false, done: false, points: 27, ends: [189.25, 346.4894, 189.25, 164.4894]),
        ])
        rules(s, [
            R(.month, 20727, 20758, 6, 610.2394, 88, 30),
            R(.month, 20758, 20788, 6, 530.7447, 50.5, 30),
            R(.month, 20850, 20878, 6, 293.5638, 88, 30),
            R(.month, 20909, 20939, 6, 137.1809, 50.5, 30),
        ])
        drawn(s, [
            C("tick", [666.5]),
            C("label", [20, 625.7394, 12, 500], "ink3", 1, "Oct 2026", ""),
            C("tick", [585.5]),
            C("label", [20, 546.2447, 12, 500], "ink3", 1, "Nov", ""),
            C("tick", [507.5]),
            C("tick", [426.5]),
            C("tick", [345.5]),
            C("label", [20, 309.0638, 12, 500], "ink3", 1, "Feb 2027", ""),
            C("tick", [272.5]),
            C("tick", [191.5]),
            C("label", [20, 152.6809, 12, 500], "ink3", 1, "Apr", ""),
            C("band", [82, 179.9192, 490, 177.4259, 530, 205, 569.2021, 204.5741, 530, 202.0808, 490, 191, 569.2021, 14], "past"),
            C("branch", [203.25, 490, 203.25, 476, 203.25, 462.6832, 221.73, 454.5213, 250.5, 454.5213, 4.1, -1], "ink"),
            C("branch", [178.75, 490, 178.75, 476, 178.75, 456.2194, 160.27, 444.0957, 131.5, 444.0957, 4.1, -1], "ink"),
            C("branch", [199.75, 490, 199.75, 476, 199.75, 428.7481, 218.23, 399.7872, 250.5, 399.7872, 4.1, -1], "ink"),
            C("branch", [182.25, 490, 182.25, 476, 182.25, 425.5162, 163.77, 394.5745, 131.5, 394.5745, 4.1, -1], "ink"),
            C("branch", [196.25, 490, 196.25, 476, 196.25, 393.197, 214.73, 342.4468, 250.5, 342.4468, 4.1, -1], "ink"),
            C("branch", [185.75, 490, 185.75, 382.9787, 185.75, 289.9787, 167.27, 232.9787, 131.5, 232.9787, 4.1, -1], "ink"),
            C("branch", [192.75, 490, 192.75, 346.4894, 192.75, 253.4894, 211.23, 196.4894, 250.5, 196.4894, 4.1, -1], "ink"),
            C("line", [189.25, 490, 189.25, 165.5, 4.1, -1], "ink"),
            C("ring", [257, 454.5213, 6.1, 2.4], "ink"),
            C("ring", [125, 444.0957, 6.1, 2.4], "ink"),
            C("ring", [257, 399.7872, 6.1, 2.4], "ink"),
            C("ring", [125, 394.5745, 6.1, 2.4], "ink"),
            C("ring", [257, 342.4468, 6.1, 2.4], "ink"),
            C("ring", [125, 232.9787, 6.1, 2.4], "ink"),
            C("ring", [257, 196.4894, 6.1, 2.4], "ink"),
            C("ring", [189.25, 160, 6.1, 2.4], "ink"),
            C("label", [274.5, 455.0213, 13.5, 600], "ink", 1, "Finish the q…", "H"),
            C("label", [107.5, 444.5957, 13.5, 600], "ink", 1, "Call grandma", "RH"),
            C("label", [274.5, 400.2872, 13.5, 600], "ink", 1, "Ship the app", "H"),
            C("label", [107.5, 395.0745, 13.5, 600], "ink", 1, "Book the fl…", "RH"),
            C("label", [274.5, 342.9468, 13.5, 600], "ink", 1, "Learn the fi…", "H"),
            C("label", [107.5, 233.4787, 13.5, 600], "ink", 1, "Paint the k…", "RH"),
            C("label", [274.5, 196.9894, 13.5, 600], "ink", 1, "Read more", "H"),
            C("label", [207.75, 160.5, 13.5, 600], "ink", 1, "Stretch every morning", "H"),
            C("label", [217, 569.7021, 12.5, 500], "ink3", 1, "Start · Nov 7", "H"),
        ])
    }

    /// No goals: only the road behind you and what is planned.
    func testARoadWithNoGoals() {
        let s = RoadmapScene(.init(world: RoadmapFixture.NONE, width: 393, height: 700, view: RoadmapView(z: 4.4, cy: -94.2124125874123),
                                   blocks: [CGRect(x: -2, y: 0, width: 388, height: 142)], measure: RoadmapFixture.measure))
        seen(s, a: 20750.3033, b: 20902.1215, you: [191, 490], x0: 191, sw: 10)
        marks(s, [

        ])
        rules(s, [
            R(.month, 20758, 20788, 6, 569.1346, 88, 30),
            R(.month, 20788, 20819, 6, 434.9346, 50.5, 30),
            R(.month, 20819, 20850, 6, 298.5346, 88, 30),
            R(.month, 20850, 20878, 6, 168.7346, 50.5, 30),
        ])
        drawn(s, [
            C("tick", [650.5]),
            C("label", [20, 584.6346, 12, 500], "ink3", 1, "Nov 2026", ""),
            C("tick", [518.5]),
            C("label", [20, 450.4346, 12, 600], "ink", 1, "Dec", ""),
            C("tick", [382.5]),
            C("label", [20, 314.0346, 12, 500], "ink3", 1, "Jan 2027", ""),
            C("tick", [245.5]),
            C("label", [20, 184.2346, 12, 500], "ink3", 1, "Feb", ""),
            C("band", [220, 177, 490, 179.9335, 600, 203.941, 708, 202.0712, 598, 205, 490], "past"),
            C("line", [191, 490, 191, 104.5346, 10, -1], "ink"),
            C("line", [191, 490, 191, 104.5346, 10, -1], "ink"),
            C("fade", [184, 102.5346, 14, 120.8, 223.3346, 104.5346, -1]),
        ])
    }

    // MARK: A touch

    private let C = RoadmapCamera(world: RoadmapFixture.A, vh: 700, top: 160)

    private func scene(_ v: RoadmapView) -> RoadmapScene {
        let b = CGRect(x: -2, y: 0, width: 388, height: 142)
        return RoadmapScene(.init(world: RoadmapFixture.A, width: 393, height: 700, view: v, blocks: [b], measure: RoadmapFixture.measure))
    }

    /// What a pointer lands on, as on the web: a goal (its ring, its words, its branch), a stretch of the road behind you
    /// (a week from afar, a day close up), a word of the ruler, or nothing.
    func testWhatAPointerLandsOn() {
        // the year
        var v = RoadmapView(z: 1.7404533698463385, cy: -142.8330419580418)
        var s = scene(v)
        XCTAssertEqual(s.pick(CGPoint(x: 191, y: 490.5221), camera: C, view: v, width: 393), .stretch(.init(kind: .week, a: 20794, b: 20801)))
        XCTAssertEqual(s.pick(CGPoint(x: 201, y: 526.3654), camera: C, view: v, width: 393), .goal("g4"))
        XCTAssertEqual(s.pick(CGPoint(x: 179, y: 495.0373), camera: C, view: v, width: 393), .stretch(.init(kind: .week, a: 20787, b: 20794)))
        XCTAssertEqual(s.pick(CGPoint(x: 231, y: 499.3884), camera: C, view: v, width: 393), nil)
        XCTAssertEqual(s.pick(CGPoint(x: 378, y: 525), camera: C, view: v, width: 393), .goal("g4"))
        XCTAssertEqual(s.pick(CGPoint(x: 255.2136, y: 486.5191), camera: C, view: v, width: 393), .goal("g6"))
        XCTAssertEqual(s.pick(CGPoint(x: 298.2136, y: 486.5191), camera: C, view: v, width: 393), .goal("g6"))
        XCTAssertEqual(s.pick(CGPoint(x: 208.5624, y: 486.5191), camera: C, view: v, width: 393), .goal("g6"))
        XCTAssertEqual(s.pick(CGPoint(x: 150.7864, y: 344.4881), camera: C, view: v, width: 393), .goal("g2"))
        XCTAssertEqual(s.pick(CGPoint(x: 68.7864, y: 344.4881), camera: C, view: v, width: 393), .goal("g2"))
        XCTAssertEqual(s.pick(CGPoint(x: 179.4376, y: 407.4544), camera: C, view: v, width: 393), .goal("g2"))
        XCTAssertEqual(s.pick(CGPoint(x: 255.2136, y: 238.3204), camera: C, view: v, width: 393), .goal("g1"))
        XCTAssertEqual(s.pick(CGPoint(x: 313.2136, y: 238.3204), camera: C, view: v, width: 393), .goal("g1"))
        XCTAssertEqual(s.pick(CGPoint(x: 203.093, y: 301.2867), camera: C, view: v, width: 393), .goal("g1"))
        XCTAssertEqual(s.pick(CGPoint(x: 150.7864, y: 184.3663), camera: C, view: v, width: 393), .goal("g3"))
        XCTAssertEqual(s.pick(CGPoint(x: 72.7864, y: 184.3663), camera: C, view: v, width: 393), .goal("g3"))
        XCTAssertEqual(s.pick(CGPoint(x: 184.907, y: 247.3327), camera: C, view: v, width: 393), .goal("g3"))
        XCTAssertEqual(s.pick(CGPoint(x: 203, y: 160), camera: C, view: v, width: 393), .goal("g5"))
        XCTAssertEqual(s.pick(CGPoint(x: 251, y: 160), camera: C, view: v, width: 393), .goal("g5"))
        XCTAssertEqual(s.pick(CGPoint(x: 194, y: 275.0336), camera: C, view: v, width: 393), .goal("g3"))
        XCTAssertEqual(s.pick(CGPoint(x: 203, y: 516), camera: C, view: v, width: 393), .goal("g4"))
        XCTAssertEqual(s.pick(CGPoint(x: 294.5796, y: 516), camera: C, view: v, width: 393), .goal("g4"))
        XCTAssertEqual(s.pick(CGPoint(x: 50, y: 633.4033), camera: C, view: v, width: 393), .stretch(.init(kind: .month, a: 20697, b: 20727)))
        XCTAssertEqual(s.pick(CGPoint(x: 31.25, y: 580.3195), camera: C, view: v, width: 393), .stretch(.init(kind: .month, a: 20727, b: 20758)))
        XCTAssertEqual(s.pick(CGPoint(x: 31.25, y: 527.2357), camera: C, view: v, width: 393), .stretch(.init(kind: .month, a: 20758, b: 20788)))
        // the week
        v = RoadmapView(z: 144, cy: -63.25613102175743)
        s = scene(v)
        XCTAssertEqual(s.pick(CGPoint(x: 191, y: 514.4182), camera: C, view: v, width: 393), .stretch(.init(kind: .day, a: 20794, b: 20795)))
        XCTAssertEqual(s.pick(CGPoint(x: 378, y: 525), camera: C, view: v, width: 393), nil)
        XCTAssertEqual(s.pick(CGPoint(x: 269, y: 155.3864), camera: C, view: v, width: 393), .goal("g6"))
        XCTAssertEqual(s.pick(CGPoint(x: 312, y: 155.3864), camera: C, view: v, width: 393), .goal("g6"))
        XCTAssertEqual(s.pick(CGPoint(x: 209.5592, y: 234.9782), camera: C, view: v, width: 393), .goal("g6"))
        XCTAssertEqual(s.pick(CGPoint(x: 38.75, y: 602.8829), camera: C, view: v, width: 393), .stretch(.init(kind: .day, a: 20793, b: 20794)))
        XCTAssertEqual(s.pick(CGPoint(x: 38.75, y: 443.5192), camera: C, view: v, width: 393), .stretch(.init(kind: .day, a: 20794, b: 20795)))
        XCTAssertEqual(s.pick(CGPoint(x: 38.75, y: 284.1556), camera: C, view: v, width: 393), .stretch(.init(kind: .day, a: 20795, b: 20796)))
    }

    /// A finger reaches further than a pointer: every target at least 44 points across.
    func testAFingerReachesFurther() {
        let v = RoadmapView(z: 1.7404533698463385, cy: -142.8330419580418)
        let s = scene(v)
        let ring = s.marks.first { !$0.done }!
        let off = CGPoint(x: ring.center.x, y: ring.center.y + 20)
        XCTAssertNotEqual(s.pick(off, camera: C, view: v, width: 393), .goal(ring.goal))
        XCTAssertEqual(s.pick(off, camera: C, view: v, width: 393, reach: .finger), .goal(ring.goal))
        let rule = s.rules[0].rect
        let below = CGPoint(x: rule.midX, y: rule.maxY + 6)
        XCTAssertNotEqual(s.pick(below, camera: C, view: v, width: 393), .stretch(s.rules[0].stretch))
        XCTAssertEqual(s.pick(below, camera: C, view: v, width: 393, reach: .finger), .stretch(s.rules[0].stretch))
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
