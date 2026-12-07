import XCTest
@testable import Hyperanchor

/// Frames of the Roadmap as the board's `draw` paints them (run in node on `RoadmapFixture`, 1192 × 844, text 7.5 points
/// a character): where the road, the strands, the goals and their words go, and what a touch lands on.
final class RoadmapSceneTests: XCTestCase {
    private let W = RoadmapFixture.world()
    private lazy var C = RoadmapCamera(world: W, vh: 844)
    private let monday = RoadmapFixture.today

    private func scene(_ v: RoadmapView, hover: RoadmapPick? = nil, ruleHover: Bool = false, selected: RoadmapPick? = nil, blocks: [CGRect] = [],
                       inset: Double = 0, now: Double? = nil, grow: Double? = nil, lit: RoadmapScene.Lit? = nil) -> RoadmapScene {
        RoadmapScene(.init(world: W, width: 1192, height: 844, view: v, hover: hover, hoverFromRule: ruleHover, selected: selected, blocks: blocks,
                           inset: inset, now: now, grow: grow, lit: lit, measure: RoadmapFixture.measure))
    }

    private func labels(_ s: RoadmapScene) -> [RoadmapScene.Label] {
        s.items.compactMap { if case .label(let l) = $0 { l } else { nil } }
    }

    private func label(_ s: RoadmapScene, _ text: String) -> RoadmapScene.Label? { labels(s).first { $0.text == text } }

    private func near(_ p: CGPoint, _ x: Double, _ y: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(p.x, x, accuracy: 1e-3, file: file, line: line)
        XCTAssertEqual(p.y, y, accuracy: 1e-3, file: file, line: line)
    }

    private func near(_ r: CGRect?, _ x: Double, _ y: Double, _ w: Double, _ h: Double, file: StaticString = #filePath, line: UInt = #line) {
        guard let r else { return XCTFail("no box", file: file, line: line) }
        assertClose([r.minX, r.minY, r.width, r.height], [x, y, w, h], file: file, line: line)
    }

    func testTheYearView() {
        let s = scene(C.frame(.year))
        XCTAssertEqual(s.a, 20731)
        XCTAssertEqual(s.b, 20998)
        near(s.you, 578, 594)
        XCTAssertEqual(s.sw, 9.3333, accuracy: 1e-4)

        // The goals: Portfolio site to the right, Half-marathon to the left, Polish straight ahead; the books reached.
        XCTAssertEqual(s.marks.map(\.goal), ["g2", "g1", "g3", "g4"])
        XCTAssertEqual(s.marks.map(\.side), [1, -1, 0, 0])
        near(s.marks[0].center, 688, 395.9427)
        near(s.marks[0].box, 696.5, 382.9427, 123, 26)
        near(s.marks[1].center, 468, 251.4372)
        near(s.marks[1].box, 276.5, 238.4372, 183, 26)
        near(s.marks[2].center, 578, 178)
        near(s.marks[2].box, 587.5, 165, 213, 26)
        near(s.marks[3].center, 578, 620)
        near(s.marks[3].box, 592.9093, 607, 191, 26)
        XCTAssertEqual(s.marks.map(\.hidden), [false, false, false, false])
        XCTAssertEqual(s.marks.map(\.points.count), [15, 15, 32, 0])
        near(s.marks[0].points.first!, 587.3333, 545.9427)
        near(s.marks[0].points.last!, 681.5, 395.9427)
        near(s.marks[2].points.first!, 578, 401.4372)
        near(s.marks[2].points.last!, 578, 184.4372)

        // The ruler: months, this one in bold, the year on the first and on January.
        XCTAssertEqual(s.rules.count, 11)
        XCTAssertEqual(s.rules[0].stretch, .init(kind: .month, a: 20697, b: 20727))
        near(s.rules[0].rect, 6, 774.1872, 133, 30)
        near(s.rules[3].rect, 6, 557.429, 88, 30)
        let words = labels(s).filter { $0.x == 20 }
        XCTAssertEqual(words.map(\.text), ["September 2026", "October", "November", "December", "January 2027", "February", "March", "April", "May", "June", "July"])
        XCTAssertEqual(words[3].font.weight, 600)
        XCTAssertEqual(words[3].ink, .ink)
        XCTAssertEqual(words[0].ink, .ink3)
        XCTAssertEqual(words[0].y, 789.6872, accuracy: 1e-3)
        let ticks = s.items.compactMap { if case .tick(let y, _) = $0 { y } else { nil } }
        XCTAssertEqual(ticks, [825.5, 754.5, 680.5, 609.5, 536.5, 462.5, 396.5, 323.5, 251.5, 178.5, 107.5, 33.5])

        // The road behind you, with a round end where it began.
        guard case .band(let outline, let end, let r, let ink, _) = s.items.first(where: { if case .band = $0 { true } else { false } }) else { return XCTFail() }
        XCTAssertEqual(outline.count, 154)
        near(outline[0], 564, 594)
        near(outline[38], 564.3373, 670)
        near(end!, 578, 744.1773)
        XCTAssertEqual(r, 12.0335, accuracy: 1e-4)
        XCTAssertEqual(ink, .past)

        // The strands: two branches and the last goal straight ahead.
        let strands = s.items.compactMap { item -> (CGPoint, CGPoint, CGPoint?, Double, RoadmapScene.Ink)? in
            switch item {
            case .branch(let from, let to, let c1, let c2, let e, let w, let ink, _):
                // It leaves the trunk over 150 points, bending out toward its ring.
                near(c1, from.x, to.y - 93)
                near(c2, from.x + (e.x > from.x ? 30.8 : -30.8), e.y)
                return (from, to, e, w, ink)
            case .line(let from, let to, let w, let ink, _) where w > 9: return (from, to, nil, w, ink)
            default: return nil
            }
        }
        XCTAssertEqual(strands.count, 3)
        near(strands[0].0, 587.3333, 594)
        near(strands[0].1, 587.3333, 545.9427)
        near(strands[0].2!, 681.5, 395.9427)
        near(strands[1].2!, 474.5, 251.4372)
        near(strands[2].1, 578, 183.5)
        XCTAssertEqual(strands[0].3, 9.9333, accuracy: 1e-4)
        XCTAssertEqual(strands.map(\.4), [.ink, .ink, .ink])

        // The words: the names only, the reached one a step quieter, and where it began.
        XCTAssertEqual(labels(s).filter { $0.x != 20 }.map(\.text),
                       ["Portfolio site", "Half-marathon in April", "Speak Polish at the market", "Read 12 books this year", "Start · Oct 5"])
        let site = label(s, "Portfolio site")!
        assertClose([site.x, site.y], [705.5, 396.4427])
        let run = label(s, "Half-marathon in April")!
        assertClose([run.x, run.y], [450.5, 251.9372])
        XCTAssertTrue(run.right)
        XCTAssertEqual(label(s, "Read 12 books this year")?.ink, .ink2)
        XCTAssertEqual(label(s, "Read 12 books this year")!.x, 601.9093, accuracy: 1e-3)
        let start = label(s, "Start · Oct 5")!
        assertClose([start.x, start.y], [602.0335, 744.6773])
        XCTAssertEqual(start.font, RoadmapScene.startFont)
    }

    func testAGoalOpenKeepsItsWayDarkAndTheOneUnderThePointerSaysItsDate() {
        let s = scene(C.frame(.year), hover: .goal("g1"), selected: .goal("g2"))
        let inks = s.items.compactMap { item -> RoadmapScene.Ink? in
            switch item {
            case .branch(_, _, _, _, _, _, let ink, _): ink
            case .line(_, _, let w, let ink, _) where w > 9: ink
            default: nil
            }
        }
        // The ones stepping back first, then the open one over them.
        XCTAssertEqual(inks, [.dimHov, .dim, .ink])
        let rings = s.items.compactMap { item -> String? in
            switch item {
            case .disc(let c, let r, let ink, _): "disc \(Int(c.x)) \(r) \(ink)"
            case .ring(let c, let r, let w, let ink, _): "ring \(Int(c.x)) \(r) \(w) \(ink)"
            default: nil
            }
        }
        XCTAssertEqual(rings, ["disc 688 15.5 sel", "ring 688 6.1 3.0 ink", "disc 468 15.5 halo", "ring 468 6.1 3.0 dimHov",
                               "ring 578 6.1 2.4 tick", "disc 578 9.0 land", "disc 578 6.5 tick"])
        let words = labels(s).filter { $0.x != 20 }
        XCTAssertEqual(words.map(\.text), ["Speak Polish at the market", "Read 12 books this year", "Portfolio site", "Feb 28 · 83 days",
                                           "Half-marathon in April", "Apr 30 · 144 days", "Start · Oct 5"])
        XCTAssertEqual(words.map(\.ink), [.ink3, .ink3, .ink, .ink3, .ink, .ink3, .ink3])
        assertClose([words[3].x, words[3].y], [705.5, 414.4427])
        assertClose([words[5].x, words[5].y], [450.5, 269.9372])
        XCTAssertTrue(words[5].right)
    }

    func testCloseUpTheRulerCountsDaysAndTheOpenDayIsDarker() {
        let week = C.frame(.week)
        let s = scene(week, hover: .stretch(.init(kind: .week, a: monday, b: monday + 7)), ruleHover: true, selected: .stretch(.day(RoadmapFixture.today)))
        XCTAssertEqual(s.a, 20792.4856, accuracy: 1e-4)
        XCTAssertEqual(s.b, 20798.1333, accuracy: 1e-4)
        near(s.you, 578, 557.04)
        XCTAssertEqual(s.rules.map(\.stretch.a), [20793, 20794, 20795, 20796, 20797])
        near(s.rules[1].rect, 6, 523.5592, 65.5, 30)
        let words = labels(s)
        XCTAssertEqual(words.map(\.text), ["Sun 6", "Today", "Tue 8", "Wed 9", "Thu 10"])
        XCTAssertEqual(words[1].y, 539.0592, accuracy: 1e-3)
        XCTAssertEqual(words[1].font.weight, 600)
        let pills = s.items.compactMap { if case .pill(_, let ink, _) = $0 { ink } else { nil } }
        XCTAssertEqual(pills, [.sel])
        let bands = s.items.compactMap { item -> (Int, CGPoint, CGPoint, RoadmapScene.Ink, Double)? in
            if case .band(let o, _, _, let ink, let a) = item { (o.count, o[0], o[o.count / 4], ink, a) } else { nil }
        }
        XCTAssertEqual(bands.map(\.0), [298, 72, 72])
        XCTAssertEqual(bands.map(\.3), [.past, .pastHov, .pastOn])
        near(bands[0].1, 568.2905, 557.04)
        near(bands[0].2, 564, 705.04)
        near(bands[1].2, 567.1419, 593.04)
        XCTAssertEqual(bands[1].4, 0.032, accuracy: 5e-4)
        XCTAssertEqual(bands[2].4, 1)
        // The goals are far off the map: no rings, no words, no boxes.
        XCTAssertTrue(s.marks.allSatisfy { $0.box == nil })
        XCTAssertFalse(s.items.contains { if case .ring = $0 { true } else { false } })
    }

    func testAMonthCloseWithAWeekOpen() {
        let s = scene(C.frame(.month), selected: .stretch(.init(kind: .week, a: monday - 14, b: monday - 7)),
                      blocks: [CGRect(x: 700, y: 0, width: 500, height: 300)], inset: 352)
        XCTAssertEqual(s.a, 20783.3573, accuracy: 1e-4)
        XCTAssertEqual(s.b, 20815.8188, accuracy: 1e-4)
        XCTAssertEqual(s.rules.map(\.stretch.a), [20787, 20794, 20801, 20808])
        near(s.rules[0].rect, 6, 643.29, 133, 30)
        XCTAssertEqual(labels(s).map(\.text), ["Nov 30 – Dec 6", "Dec 7 – 13", "Dec 14 – 20", "Dec 21 – 27", "Read 12 books this year"])
        XCTAssertEqual(labels(s)[1].ink, .ink)
        near(s.marks[3].box, 590.0163, 762.29, 191, 26)
        let open = s.items.compactMap { item -> [CGPoint]? in if case .band(let o, _, _, .pastOn, _) = item { o } else { nil } }.first!
        XCTAssertEqual(open.count, 106)
        near(open[0], 567.4832, 749.29)
        near(open[26], 567.9726, 801.29)
    }

    func testWordsWaitUnderWhatLiesOverTheMap() {
        let s = scene(C.frame(.year), blocks: [CGRect(x: 0, y: 560, width: 200, height: 40)], inset: 500)
        XCTAssertEqual(s.marks.map(\.hidden), [true, false, true, true])
        XCTAssertEqual(labels(s).filter { $0.x != 20 }.map(\.text), ["Half-marathon in April", "Start · Oct 5"])
        XCTAssertFalse(labels(s).contains { $0.text == "December" })
        XCTAssertEqual(s.rules.count, 10)
    }

    func testTheRoadGrowsUpFromYou() {
        let s = scene(C.frame(.year), grow: 0.4)
        let clips = s.items.compactMap { item -> Double? in
            switch item {
            case .branch(_, _, _, _, _, _, _, let c), .line(_, _, _, _, let c): c
            default: nil
            }
        }
        XCTAssertEqual(clips.count, 3)
        for c in clips { XCTAssertEqual(c, 268.4448, accuracy: 1e-3) }
        // Only what the growing road has reached shows: the nearest goal and the one behind you.
        let rings = s.items.compactMap { if case .ring(let c, _, _, _, _) = $0 { c.x } else { nil } }
        XCTAssertEqual(rings, [688])
        XCTAssertEqual(labels(s).filter { $0.x != 20 }.map(\.text), ["Portfolio site", "Read 12 books this year", "Start · Oct 5"])
    }

    func testALightRunsUpTheNextStepsStrand() {
        let s = scene(C.frame(.year), lit: .init(goal: "g2", k: 0.5))
        guard case .glint(let x, let from, let to, let w, let a, _)? = s.items.first(where: { if case .glint = $0 { true } else { false } }) else { return XCTFail() }
        assertClose([x, from, to, w], [587.3333, 574.9714, 545.9427, 6.8333])
        XCTAssertEqual(a, 0.55 * sin(Double.pi * 0.52), accuracy: 1e-9)

        // A step done: you move up a little, a brighter light runs, and the goal answers.
        let done = scene(C.frame(.year), now: W.nowT + 0.05, lit: .init(goal: "g1", k: 0.8, strong: true))
        near(done.you, 578, 593.8816)
        guard case .glint(let gx, let gf, let gt, _, _, _)? = done.items.first(where: { if case .glint = $0 { true } else { false } }) else { return XCTFail() }
        assertClose([gx, gf, gt], [568.6667, 453.9858, 401.4372])
        guard case .circle(let c, let r, let cw, _, let ca)? = done.items.first(where: { if case .circle = $0 { true } else { false } }) else { return XCTFail() }
        near(c, 468, 251.4372)
        assertClose([r, cw, ca], [16.1316, 1.5, 0.2632])
        XCTAssertEqual(label(done, "Read 12 books this year")!.y, 620.3816, accuracy: 1e-3)
    }

    func testWhatATouchLandsOn() {
        let year = C.frame(.year)
        let s = scene(year)
        for m in s.marks {
            XCTAssertEqual(s.pick(CGPoint(x: m.center.x + 3, y: m.center.y - 2), camera: C, view: year, width: 1192), .goal(m.goal))
            XCTAssertEqual(s.pick(CGPoint(x: m.box!.maxX - 2, y: m.box!.minY + 3), camera: C, view: year, width: 1192), .goal(m.goal))
        }
        let y = C.y(Double(RoadmapFixture.today - 20), in: year)
        XCTAssertEqual(s.pick(CGPoint(x: 583, y: y), camera: C, view: year, width: 1192), .stretch(.init(kind: .week, a: 20773, b: 20780)))
        XCTAssertNil(s.pick(CGPoint(x: 618, y: y), camera: C, view: year, width: 1192))
        let y30 = C.y(Double(RoadmapFixture.today - 30), in: year)
        XCTAssertNil(s.pick(CGPoint(x: 578, y: C.y(Double(W.T0 - 3), in: year)), camera: C, view: year, width: 1192))
        XCTAssertEqual(s.pick(CGPoint(x: 30, y: s.rules[0].rect.minY + 5), camera: C, view: year, width: 1192), .stretch(.init(kind: .month, a: 20697, b: 20727)))
        // A finger reaches further than the pointer.
        XCTAssertEqual(s.pick(CGPoint(x: 600, y: y30), camera: C, view: year, width: 1192, reach: .finger), .stretch(.init(kind: .week, a: 20759, b: 20766)))
        XCTAssertNil(s.pick(CGPoint(x: 600, y: y30), camera: C, view: year, width: 1192))
        // The reached goal's words take a finger from 9 points above and below them.
        XCTAssertEqual(s.pick(CGPoint(x: 600, y: s.marks[3].box!.maxY + 8), camera: C, view: year, width: 1192, reach: .finger), .goal("g4"))
        // Under the panel, nothing.
        XCTAssertNil(s.pick(CGPoint(x: 700, y: 396), camera: C, view: year, width: 1192, inset: 500))

        let month = C.frame(.month)
        let m = scene(month)
        XCTAssertEqual(m.pick(CGPoint(x: 578, y: C.y(Double(RoadmapFixture.today) - 4.5, in: month)), camera: C, view: month, width: 1192), .stretch(.day(20789)))
    }

    func testOnANarrowScreenANameIsCutShortAndItsDateGoesUnder() {
        // 390 points wide: the branches reach less far and the names fit the room on their side.
        let phone = RoadmapCamera(world: W, vh: 700, top: 220, below: 210, yearMin: 1.2)
        let v = phone.frame(.year)
        let s = RoadmapScene(.init(world: W, width: 390, height: 700, view: v, selected: .goal("g3"), reachScale: 0.7, fitNames: true,
                                   measure: RoadmapFixture.measure))
        let names = labels(s).filter { $0.x != 20 && $0.font == RoadmapScene.nameFont }
        XCTAssertTrue(names.allSatisfy { !$0.right || $0.x - Double($0.text.count) * 7.5 >= 4 })
        XCTAssertTrue(names.allSatisfy { $0.right || $0.x + Double($0.text.count) * 7.5 <= 390 - 4 })
        XCTAssertTrue(names.contains { $0.text.hasSuffix("…") })
        // The open goal straight ahead says its date under its name: beside it there is no room.
        let polish = names.first { $0.text.hasPrefix("Speak") }!
        let date = label(s, "May 31 · 175 days")!
        XCTAssertEqual(date.x, polish.x)
        XCTAssertEqual(date.y, polish.y + 18, accuracy: 1e-9)
        // The ruler's words give way to the goals' names.
        let ruler = labels(s).filter { $0.x == 20 }
        for w in ruler {
            let room = CGRect(x: 14, y: w.y - 10.5, width: Double(w.text.count) * 7.5 + 12, height: 20)
            XCTAssertFalse(s.marks.contains { !$0.hidden && $0.box.map { RoadmapScene.overlap(room, $0) } == true }, w.text)
        }
    }
}
