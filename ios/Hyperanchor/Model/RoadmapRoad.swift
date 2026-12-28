import CoreGraphics
import Foundation

/// The shapes of the road (src/components/roadmap/road.ts and draw.ts): it goes straight up from where you are, and the
/// way to a goal leaves it as a slip road does, in a turn that tightens and opens again. Every road is one flat shape with
/// a width of its own at every height (wide near you, narrow far off) and round ends. The way you are on is in ink, and so
/// is the one that is open; all the others are gray. One rule: a filled road has a plan; one that is only edged (gray
/// between two lines of ink, or two gray lines) has none yet.
enum RoadmapRoad {
    typealias Look = RoadmapLayout.Look
    typealias Point = CGPoint
    /// How wide a road is at a height.
    typealias Width = (_ y: Double) -> Double

    static func between(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, v)) }
    static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    // MARK: Lines

    /// The turn, in a unit box: from (0, 0) heading up to (1, -1) heading right; a spiral in, an arc, a spiral out.
    private static let turn: [Point] = {
        let n = 40, ramp = 0.42
        func k(_ t: Double) -> Double { min(1, t / ramp, (1 - t) / ramp) }
        let sum = (0..<n).reduce(0.0) { $0 + k((Double($1) + 0.5) / Double(n)) }
        var points = [Point.zero]
        var a = 0.0, x = 0.0, y = 0.0
        for i in 0..<n {
            let d = k((Double(i) + 0.5) / Double(n)) / sum * .pi / 2
            x += sin(a + d / 2)
            y -= cos(a + d / 2)
            a += d
            points.append(Point(x: x, y: y))
        }
        return points.map { Point(x: $0.x / x, y: $0.y / -y) }
    }()

    /// A straight piece has a point this often: its width changes slowly, and the road is drawn anew at every step of a zoom.
    private static let step = 24.0

    /// The way to a goal: up the road at `x` from `from`, then its turn (`r` high and wide), then on to `end` at the height `y`.
    static func way(x: Double, from: Double, y: Double, end: Double, r: Double) -> [Point] {
        var p: [Point] = []
        var v = from
        while v > y + r {
            p.append(Point(x: x, y: v))
            v -= step
        }
        for t in turn { p.append(Point(x: x + t.x * r, y: y + r + t.y * r)) }
        if end > x + r { p.append(Point(x: end, y: y)) }
        return p
    }

    /// Straight up, from one height to another.
    static func straight(x: Double, from: Double, to: Double) -> [Point] {
        var p: [Point] = []
        var v = from
        while v > to {
            p.append(Point(x: x, y: v))
            v -= step
        }
        p.append(Point(x: x, y: to))
        return p
    }

    /// How far along the line each of its points is.
    private static func lengths(_ p: [Point]) -> [Double] {
        var sum = 0.0
        return p.indices.map { i in
            if i > 0 { sum += hypot(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y) }
            return sum
        }
    }

    /// The point so far along the line.
    private static func spot(_ p: [Point], _ len: [Double], _ at: Double) -> Point {
        let i = max(1, min(p.count - 1, len.firstIndex { $0 >= at } ?? -1))
        let t = between((at - len[i - 1]) / (len[i] - len[i - 1] == 0 ? 1 : len[i] - len[i - 1]), 0, 1)
        return Point(x: mix(p[i - 1].x, p[i].x, t), y: mix(p[i - 1].y, p[i].y, t))
    }

    /// The line's beginning, so far along it.
    private static func cut(_ p: [Point], _ to: Double) -> [Point] {
        let len = lengths(p)
        return p.indices.filter { len[$0] < to }.map { p[$0] } + [spot(p, len, to)]
    }

    /// A piece of a line, from one length along it to another.
    private static func piece(_ line: [Point], _ a: Double, _ b: Double) -> [Point] {
        let head = cut(line, b)
        if a <= 0 { return head }
        let len = lengths(head)
        return [spot(head, len, a)] + head.indices.filter { len[$0] > a }.map { head[$0] }
    }

    // MARK: Shapes

    /// What a shape is filled with: a gray road, the edges of an empty one, ink, or the page itself.
    enum Tone: Sendable, Hashable { case road, edge, ink, page }

    /// One closed outline.
    enum Outline: Sendable, Hashable {
        /// A line with a width at every point: its left side up, its right side back, a half circle round each end.
        case ribbon(line: [Point], left: [Point], right: [Point], start: Double, end: Double)
        case dot(Point, r: Double)
    }

    /// Outlines filled together (`o`: how much of them shows).
    struct Shape: Sendable, Hashable {
        var outlines: [Outline]
        var tone: Tone
        var o = 1.0
    }

    /// A line with a width at every point, as one shape with round ends.
    static func ribbon(_ p: [Point], _ width: Width) -> Outline? {
        let n = p.count
        guard n > 1 else { return nil }
        func half(_ i: Int) -> Double { max(0.1, width(p[i].y) / 2) }
        var left: [Point] = [], right: [Point] = []
        for i in 0..<n {
            let a = p[max(0, i - 1)], b = p[min(n - 1, i + 1)]
            let l = hypot(b.x - a.x, b.y - a.y), h = half(i) / (l == 0 ? 1 : l)
            let nx = -(b.y - a.y) * h, ny = (b.x - a.x) * h
            left.append(Point(x: p[i].x - nx, y: p[i].y - ny))
            right.append(Point(x: p[i].x + nx, y: p[i].y + ny))
        }
        return .ribbon(line: p, left: left, right: right, start: half(0), end: half(n - 1))
    }

    /// The edge of an empty road.
    private static let edge = 1.5

    /// A road: its middle line, and how wide it is.
    private struct Lane {
        var line: [Point]
        var width: Width
    }

    /// `less`: so much narrower.
    private static func filled(_ lanes: [Lane], _ tone: Tone, _ o: Double = 1, less: Double = 0) -> [Shape] {
        let outlines = lanes.compactMap { lane in ribbon(lane.line) { lane.width($0) - less } }
        return outlines.isEmpty || o <= 0 ? [] : [Shape(outlines: outlines, tone: tone, o: o)]
    }

    private static func filled(_ lines: [[Point]], _ width: @escaping Width, _ tone: Tone, _ o: Double = 1) -> [Shape] {
        filled(lines.map { Lane(line: $0, width: width) }, tone, o)
    }

    /// Empty roads, as one: where they meet, they open into each other.
    private static func hollow(_ lanes: [Lane], _ tone: Tone, _ o: Double = 1) -> [Shape] {
        filled(lanes, tone, o) + filled(lanes, tone == .ink ? .road : .page, o, less: 2 * edge)
    }

    /// As much of a road as is there by now: it is laid from where it begins on. `share`: that much of all of it; and the
    /// whole map draws itself from you on (`Look.grown`).
    private static func laid(_ v: Look, _ lane: Lane, _ share: Double = 1) -> Lane? {
        guard share < 1 || v.grown < .infinity, let first = lane.line.first else { return lane }
        let all = lengths(lane.line).last ?? 0, to = min(all * share, v.grown - abs(v.you - first.y))
        if to >= all { return lane }
        return to > 1 ? Lane(line: cut(lane.line, to), width: lane.width) : nil
    }

    /// The width of a way off the road, which leaves it at the height `exit` in a turn of `r`. Its beginning lies on the
    /// road: it is a hair narrower there, or the edges of the two, drawn over each other, come out heavier than elsewhere
    /// (the web has them so; it shows where a point is two pixels).
    private static func tucked(_ width: @escaping Width, exit: Double, r: Double) -> Width {
        { y in width(y) - 1.5 * between(1 + (y - exit) / (0.35 * r), 0, 1) }
    }

    // MARK: The roads

    /// A goal ahead, for its road: the height of its name, whether it has any step planned, and how much of the way off to
    /// it shows.
    struct Sign: Sendable, Hashable {
        var y: Double
        var planned: Bool
        var o = 1.0
    }

    /// The way in ink.
    struct Route: Sendable, Hashable {
        struct Own: Sendable, Hashable {
            var days: Int
            var y: Double
        }

        /// Which of the goals, the nearest first.
        var i: Int
        /// Its own steps: their days and heights, the nearest first; and whether the first of them is the next step (the
        /// big ring).
        var own: [Own]
        var first: Bool
        /// Where it has nothing planned, in days from today.
        var empty: [RoadmapWorld.Stretch]
        /// How much of its later pieces with a plan shows (0: only the one you are on).
        var later: Double
    }

    /// The way to a goal at that height, from another height of the road on. A route up the middle of the map ends at its
    /// goal: there is no turn to take.
    private static func wayTo(_ v: Look, _ y: Double, from: Double) -> [Point] {
        let end = RoadmapLayout.tip(v.F.end, v.road(y))
        if end - v.F.X < 8 { return bent(straight(x: v.F.X, from: from, to: y), v) }
        return bent(way(x: v.F.X, from: from, y: y, end: end, r: v.turn(y)), v)
    }

    /// A line up the road, as the road runs: aside where something is in its way (`Look.bends`), with a point every few
    /// steps of the way round it.
    private static func bent(_ p: [Point], _ v: Look) -> [Point] {
        guard !v.bends.isEmpty else { return p }
        let x = v.F.X
        var out: [Point] = []
        for (i, q) in p.enumerated() {
            if i > 0, p[i - 1].x == x, q.x == x {
                var y = p[i - 1].y - 3
                while y > q.y + 1 {
                    if v.bends.contains(where: { abs(y - $0.y) < $0.reach + 3 }) { out.append(Point(x: x + v.aside(y), y: y)) }
                    y -= 3
                }
            }
            out.append(q.x == x ? Point(x: x + v.aside(q.y), y: q.y) : q)
        }
        return out
    }

    /// The way off to a goal, from where it leaves the main road on.
    private static func off(_ v: Look, _ y: Double, from: Double, tuck: Bool) -> Lane {
        let r = v.turn(y)
        return Lane(line: wayTo(v, y, from: from), width: tuck ? tucked(v.road, exit: y + r, r: r) : v.road)
    }

    /// Every goal's road in gray, the same whichever is looked at. `signs`: the nearest first. `tuck`: see `tucked`.
    static func ahead(_ v: Look, _ signs: [Sign], tuck: Bool = false) -> [Shape] {
        guard !signs.isEmpty else { return [] }
        /// Where a goal's road leaves the main one.
        func exit(_ i: Int) -> Double { signs[i].y + v.turn(signs[i].y) }
        let last = signs.lastIndex(where: \.planned), top = signs.count - 1, there = signs.indices.filter { signs[$0].o >= 1 }
        var full = there.filter { signs[$0].planned }.map { i in
            i == last ? Lane(line: wayTo(v, signs[i].y, from: v.next), width: v.road) : off(v, signs[i].y, from: exit(i) + 2, tuck: tuck)
        }
        // (The road has a plan as far as the last of those goals leaves it, shown or not.)
        if let last, signs[last].o < 1 { full.append(Lane(line: bent(straight(x: v.F.X, from: v.next, to: exit(last)), v), width: v.road)) }
        // The main road goes on, empty, to the farthest goal.
        let bare = there.filter { !signs[$0].planned }.map { i in
            i == top ? Lane(line: wayTo(v, signs[i].y, from: last.map(exit) ?? v.next), width: v.road) : off(v, signs[i].y, from: exit(i) + 2, tuck: tuck)
        }
        return hollow(bare.compactMap { laid(v, $0) }, .edge) + filled(full.compactMap { laid(v, $0) }, .road)
            + signs.filter { $0.o < 1 }.flatMap { ahead(v, $0, o: $0.o, over: there.map { signs[$0] }, tuck: tuck) }
    }

    /// A goal's road that has just come, or is on its way out (`o`: how much of it shows), over those of the others. `share`:
    /// so much of it is laid.
    static func ahead(_ v: Look, _ sign: Sign, o: Double, over others: [Sign], tuck: Bool = false, share: Double = 1) -> [Shape] {
        // (Farther than all of them, it goes on from where the last one leaves.)
        let exit = sign.y + v.turn(sign.y) + 2, from = others.map { $0.y + v.turn($0.y) }.min() ?? v.next
        guard let lane = laid(v, off(v, sign.y, from: max(exit, from), tuck: tuck && from <= exit), share) else { return [] }
        return sign.planned ? filled([lane], .road, o) : hollow([lane], .edge, o)
    }

    /// The way to one goal, in ink: its edges all along it, and the pieces with a plan (nil: no goal at all, the road ahead
    /// is open). One way over another: all the edges first, then all the pieces, so what is planned on either is filled.
    /// `share`: so much of the way is laid, from you on.
    static func to(_ v: Look, _ signs: [Sign], _ route: Route?, share: Double = 1) -> (edge: [Shape], ink: [Shape]) {
        let ring = v.F.ring
        guard let route, signs.indices.contains(route.i) else {
            return (hollow([laid(v, Lane(line: straight(x: v.F.X, from: v.you, to: -20), width: v.road), share)].compactMap { $0 }, .ink), [])
        }
        let all = wayTo(v, signs[route.i].y, from: v.you)
        guard let there = laid(v, Lane(line: all, width: v.road), share) else { return ([], []) }
        if route.empty.isEmpty { return ([], filled([there], .ink)) }
        let len = lengths(all), end = len.last ?? 0, front = min(end * share, v.grown)
        /// How far along it a height is (over the turn, none of its steps stands). Where the road steps aside it is longer
        /// than it is high.
        func along(_ y: Double) -> Double {
            guard !v.bends.isEmpty else { return between(v.you - y, 0, end) }
            guard let i = all.firstIndex(where: { $0.y <= y }) else { return end }
            guard i > 0 else { return 0 }
            let a = all[i - 1], b = all[i]
            return len[i - 1] + (len[i] - len[i - 1]) * (a.y == b.y ? 0 : (a.y - y) / (a.y - b.y))
        }
        let big = along(v.next)
        /// The plan reaches a little past a step on either side of it.
        func past(_ s: Route.Own) -> Double { s.y == v.next ? ring + 12 : mix(5, 16, min(1, v.z)) }
        var pieces: [(a: Double, b: Double)] = []
        var from: Double? = 0
        for e in route.empty {
            let before = route.own.last { $0.days < e.from }
            let after = e.to.flatMap { to in route.own.first { $0.days > to } }
            // Nothing planned from the start: only the piece from you to the ring is filled, or, when that is its own first
            // step and it is far off, none at all before it.
            if let from, before != nil || !route.first { pieces.append((from, before.map { along($0.y) + past($0) } ?? big)) }
            from = after.map { along($0.y) - ($0.y == v.next ? 0 : past($0)) }
        }
        if let from { pieces.append((from, end)) }
        let parts = pieces.map { (a: $0.a, b: min($0.b, front)) }.filter { $0.b - $0.a > 1 }
            .map { (line: piece(all, $0.a, $0.b), o: $0.a <= big ? 1 : route.later * between(($0.b - $0.a - 8) / 16, 0, 1)) }
        return (hollow([there], .ink),
                filled(parts.filter { $0.o == 1 }.map(\.line), v.road, .ink) + parts.filter { $0.o < 1 }.flatMap { filled([$0.line], v.road, .ink, $0.o) })
    }

    /// The ways off the road behind you, to the goals reached: where the sign of one stands.
    static func wonAt(_ F: RoadmapLayout.Frame) -> Double { F.end - (F.phone ? 7 : 8) }

    private static func offTo(_ v: Look, _ y: Double, from: Double) -> [Point] {
        way(x: v.F.X, from: from, y: y, end: wonAt(v.F), r: v.off)
    }

    private static func offTo(_ v: Look, _ y: Double, tuck: Bool) -> Lane {
        Lane(line: offTo(v, y, from: y + v.off + 2), width: tuck ? tucked(v.gone, exit: y + v.off, r: v.off) : v.gone)
    }

    /// The road behind you, with a way off it to every goal reached (their heights, the latest first).
    static func behind(_ v: Look, won: [Double], tuck: Bool = false) -> [Shape] {
        guard v.back - v.you >= 1 else { return [] }
        return filled([Lane(line: straight(x: v.F.X, from: min(v.back, v.you + v.grown), to: v.you), width: v.gone)]
            + won.compactMap { laid(v, offTo(v, $0, tuck: tuck)) }, .road)
    }

    /// The way off it to one goal reached that has just come, or is on its way out.
    static func behind(_ v: Look, won y: Double, o: Double, tuck: Bool = false, share: Double = 1) -> [Shape] {
        filled([laid(v, offTo(v, y, tuck: tuck), share)].compactMap { $0 }, .road, o)
    }

    /// The way a goal reached came along, once it is open: from the first step done for it up to its own turn, seen from
    /// afar with a hole for every week with one (`steps`: their heights). `apart`: the steps of one week come out of its
    /// hole one after another as you come nearer. (On the web two of them overlap on the way.)
    static func came(_ v: Look, y: Double, steps: [Double], apart: Bool = false) -> [Shape] {
        let line = offTo(v, y, from: ([y + v.off + 2] + steps).max()!)
        var holes: [(y: Double, r: Double)] = []
        if v.z < 0.5 {
            for s in steps.map({ ($0 + 0.5).rounded(.down) }) where s > y + v.off && !holes.contains(where: { $0.y == s }) {
                holes.append((s, weekDot(v, s)))
            }
        }
        if apart {
            holes = holes.sorted { $0.y < $1.y }.reduce(into: []) { kept, hole in
                let r = min(hole.r, kept.last.map { hole.y - $0.y - $0.r - 1.5 } ?? hole.r)
                if r > 0.3 { kept.append((hole.y, r)) }
            }
        }
        let dots = holes.map { Outline.dot(Point(x: v.F.X, y: $0.y), r: $0.r) }
        return filled([line], v.gone, .ink) + (dots.isEmpty ? [] : [Shape(outlines: dots, tone: .page)])
    }

    /// A week's dot on the road behind you, at a height.
    static func weekDot(_ v: Look, _ y: Double) -> Double { max(1.4, v.gone(y) * 0.2) }
    /// Where a week behind you is, seen from afar.
    static func weekY(_ p: RoadmapLayout.Plan, _ v: Look, ago: Int) -> Double { v.you + p.past + Double(ago) * RoadmapLayout.week }
}
