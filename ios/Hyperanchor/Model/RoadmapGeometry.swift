import Foundation

/// Where things stand on the Roadmap (src/components/roadmap/geometry.ts). Time runs up the screen and today is a line
/// across it. `u` is points up from the foot of the map, `w` points to the right of the first line. A view is how much
/// time a point is, and where it starts: `z` points a day, `t0` the moment at u = 0.
enum RoadmapGeometry {
    /// The sizes the map is drawn with. A wide map stands in the middle; a phone's (or a narrow one) keeps to the left.
    struct Geo: Sendable, Hashable {
        /// The canvas, and the width of it the map uses (the panel takes the rest).
        var VW, VH, FW: Double
        /// Where the first line stands, and how far apart the lines are; a line's turn; from the lines to the goals; from
        /// a goal to its name.
        var cross, LW, R, EXIT, GAP: Double
        /// The room between names stacked together.
        var SG: Double
        /// The longest mark beside the calendar, and where the calendar stands: at the right of its words, by the lines,
        /// or at the left.
        var TK: Double
        var rulerRight: Bool
        var rulerGap, rulerX, tickX: Double
        /// A step done; a step planned on the way you're on; how close to the arrow nothing is drawn; an obstacle; a goal;
        /// a goal reached.
        var DOT, BEAD, NEAR, OB, RING, DISC: Double
        /// The goals' names, and the way you're on.
        var NAME, LINE: Double
    }

    /// Narrower than this, the map takes the phone's sizes, the calendar at its left.
    static let compact = 640.0

    static func geo(width w: Double, height h: Double, free: Double, phone: Bool) -> Geo {
        if phone || free < compact {
            return Geo(VW: w, VH: h, FW: free, cross: 94, LW: 11, R: 7, EXIT: 22, GAP: 15, SG: 4, TK: 18, rulerRight: false, rulerGap: 14,
                       rulerX: 14, tickX: 62, DOT: 1.9, BEAD: 3.6, NEAR: 13, OB: 5.2, RING: 5.5, DISC: 6, NAME: 13, LINE: 3)
        }
        return Geo(VW: w, VH: h, FW: free, cross: (max(free * 0.4, 430)).rounded(), LW: 22, R: 11, EXIT: 72, GAP: 18, SG: 7, TK: 36,
                   rulerRight: true, rulerGap: 18, rulerX: 0, tickX: 0, DOT: 2.3, BEAD: 4.2, NEAR: 15, OB: 6, RING: 6.5, DISC: 7,
                   NAME: 14, LINE: 3)
    }

    /// Where the map is: how close (`z`, points a day) and the moment at its foot (`t0`, a day number).
    struct Viewport: Sendable, Hashable {
        var z: Double
        var t0: Double
    }

    /// A goal's line for a view: its column (`w`), where it starts (`ua`) and where it turns off to its goal (`ub`).
    struct LaneAt: Sendable, Hashable {
        var id: String
        var reached: Bool
        var w: Double
        var ua: Double
        var ub: Double
    }

    struct Layout: Sendable {
        var z: Double
        var t0: Double
        /// Today's line.
        var uYou: Double
        var uStart: Double
        var lanes: [LaneAt]
        var by: [String: Int]
        /// From the first line to the last, and to the column of goals.
        var span: Double
        var wCol: Double
        var R: Double

        func U(_ t: Double) -> Double { (t - t0) * z }
        func T(_ u: Double) -> Double { t0 + u / z }
        func lane(_ id: String) -> LaneAt? { by[id].map { lanes[$0] } }

        /// Where a line is at a height: straight up, then a quarter circle to the right, then level to its goal.
        func wOf(_ l: LaneAt, _ u: Double) -> Double {
            let k = u - (l.ub - R)
            return k <= 0 ? l.w : k >= R ? l.w + R : l.w + R - (R * R - k * k).squareRoot()
        }
    }

    /// `Math.round` of JavaScript: halves go up.
    static func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

    static func layout(_ W: RoadmapWorld, _ G: Geo, _ v: Viewport) -> Layout {
        let z = v.z, t0 = v.t0
        let U = { (t: Double) in (t - t0) * z }
        let S = max(1, W.slots)
        let uYou = jsRound(U(W.nowT))
        var lanes = W.lanes.map { l -> LaneAt in
            var ub = jsRound(U(l.b))
            if l.reached { ub = min(ub, uYou - G.DISC - 9) } // reached just now: it stands clear of today's line
            return LaneAt(id: l.id, reached: l.reached, w: Double(S - 1 - l.slot) * G.LW, ua: U(l.a), ub: ub)
        }
        // Two goals on the same day would stand on each other: the later of them moves off, away from today.
        let room = G.RING * 2 + 5
        let ahead = lanes.indices.filter { !lanes[$0].reached }.stableSorted { lanes[$0].ub - lanes[$1].ub }
        for i in ahead.indices.dropFirst() { lanes[ahead[i]].ub = max(lanes[ahead[i]].ub, lanes[ahead[i - 1]].ub + room) }
        let behind = lanes.indices.filter { lanes[$0].reached }.stableSorted { lanes[$1].ub - lanes[$0].ub }
        for i in behind.indices.dropFirst() { lanes[behind[i]].ub = min(lanes[behind[i]].ub, lanes[behind[i - 1]].ub - room) }
        for i in lanes.indices { lanes[i].ua = min(lanes[i].ua, lanes[i].ub - G.R - 4) }
        let span = Double(S - 1) * G.LW
        var by: [String: Int] = [:]
        for (i, l) in lanes.enumerated() { by[l.id] = i }
        return Layout(z: z, t0: t0, uYou: uYou, uStart: U(Double(W.T0)), lanes: lanes, by: by, span: span, wCol: span + G.EXIT, R: G.R)
    }

    // MARK: Views: how much time to a screen, and where it stands

    /// About a week, a month or a year to a screen (the zoom).
    enum Scale: String, Sendable, Hashable, CaseIterable, Identifiable {
        case week, month, year

        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    /// The part of the canvas the map is seen in, counted up from its foot: `lo` is what covers the foot (the next step,
    /// a sheet), `span` the height up to its head. `phone` sizes it as a phone's.
    struct Frame: Sendable, Hashable {
        var lo: Double
        var span: Double
        var phone: Bool
    }

    /// Where today's line stands: two fifths up a wide map; on a phone, a little over what covers its foot.
    private static func youAt(_ f: Frame) -> Double { f.phone ? f.lo + 150 : jsRound(RoadmapWorld.clamp(f.span * 0.4, 170, 340)) }
    private static func zMax(_ f: Frame) -> Double { f.phone ? 140 : 260 }
    private static func zMin(_ W: RoadmapWorld, _ f: Frame) -> Double { (f.span - f.lo) / (W.END - Double(W.T0) + 90) }

    /// The map never leaves the view altogether: so close and no closer, and the road stays in sight.
    static func hold(_ W: RoadmapWorld, _ f: Frame, _ v: Viewport) -> Viewport {
        let z = RoadmapWorld.clamp(v.z, zMin(W, f), zMax(f))
        let lo = f.lo / z
        let span = f.span / z
        return Viewport(z: z, t0: RoadmapWorld.clamp(v.t0, Double(W.T0) - lo - (span - lo) * 0.3,
                                                     W.END - span + (span - lo) * (f.phone ? 0.5 : 0.55)))
    }

    /// Closer or further, as near `z` as the map allows, with the moment `t` at the height `u`.
    static func put(_ W: RoadmapWorld, _ f: Frame, t: Double, u: Double, z: Double) -> Viewport {
        let zz = RoadmapWorld.clamp(z, zMin(W, f), zMax(f))
        return hold(W, f, Viewport(z: zz, t0: t - u / zz))
    }

    /// A view of a scale: a week or a month to a screen around today, or the year, from today to the last goal.
    static func frame(_ W: RoadmapWorld, _ f: Frame, _ scale: Scale) -> Viewport {
        let you = youAt(f)
        let last = max(W.nowT + 30, W.goals.map(\.end).max() ?? -Double.infinity)
        let z: Double = switch scale {
        case .week: f.phone ? 64 : 96
        case .month: f.phone ? 13 : 22
        case .year: f.phone ? (f.span - 8 - you) / (last + 20 - W.nowT) : (f.span - 26 - you) / (last + 26 - W.nowT)
        }
        return hold(W, f, Viewport(z: z, t0: W.nowT - you / z))
    }

    /// What can be opened: a goal (ahead or reached) or a week behind you (its first day).
    enum Sel: Sendable, Hashable {
        case goal(String)
        case week(Int)

        var goal: String? { if case .goal(let id) = self { id } else { nil } }
        var week: Int? { if case .week(let a) = self { a } else { nil } }
    }

    /// Open, the map makes room: a goal ahead fits from you to where its line ends (on a phone, in the part over the
    /// sheet); a goal reached or a week comes into the part of the map left free. Nil when it is in sight already.
    static func fit(_ W: RoadmapWorld, _ f: Frame, _ v: Viewport, _ sel: Sel) -> Viewport? {
        let U = { (t: Double) in (t - v.t0) * v.z }
        let line = sel.goal.flatMap { W.by[$0] }
        let head = f.span - (f.phone ? 34 : 54)
        if case .ahead(let g)? = line {
            let you = f.phone ? f.lo + 34 : youAt(f)
            if !f.phone && U(W.nowT) >= 90 && U(g.end) <= head { return nil }
            let z = RoadmapWorld.clamp((head - you) / max(f.phone ? 3 : 4, g.end - W.nowT), zMin(W, f), zMax(f))
            return hold(W, f, Viewport(z: z, t0: W.nowT - you / z))
        }
        let t: Double = switch sel {
        case .week(let a): Double(a) + 3.5
        case .goal: line?.reached.map { Double($0.n) + 0.5 } ?? W.nowT
        }
        let u = U(t)
        if u >= f.lo + 40 && u <= head - 10 { return nil }
        return hold(W, f, Viewport(z: v.z, t0: t - (f.lo + (f.span - f.lo) * 0.45) / v.z))
    }
}
