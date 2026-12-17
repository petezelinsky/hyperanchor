import CoreGraphics
import Foundation

/// What is under a finger or the pointer: a goal, a goal reached, a step, an obstacle, or a week behind you (`Mark` in
/// src/components/roadmap/draw.ts).
enum RoadmapMark: Sendable, Hashable {
    enum At: String, Sendable, Hashable { case ring, name, lane }

    case goal(String, at: At, u: Double, w: Double)
    case reached(String, at: At, u: Double, w: Double)
    case step(String, RoadmapWorld.Step, u: Double, w: Double)
    case obstacle(String, RoadmapWorld.Hurdle, u: Double, w: Double)
    case week(Int, u: Double)

    /// The goal it belongs to (nil for a week).
    var goal: String? {
        switch self {
        case .goal(let g, _, _, _), .reached(let g, _, _, _), .step(let g, _, _, _), .obstacle(let g, _, _, _): g
        case .week: nil
        }
    }

    var u: Double {
        switch self {
        case .goal(_, _, let u, _), .reached(_, _, let u, _), .step(_, _, let u, _), .obstacle(_, _, let u, _), .week(_, let u): u
        }
    }

    var w: Double {
        switch self {
        case .goal(_, _, _, let w), .reached(_, _, _, let w), .step(_, _, _, let w), .obstacle(_, _, _, let w): w
        case .week: 0
        }
    }

    /// The same thing, wherever on it (`sameMark`).
    func same(_ q: RoadmapMark?) -> Bool {
        guard let q else { return false }
        switch (self, q) {
        case (.week(let a, _), .week(let b, _)): return a == b
        case (.step(let g, let s, _, _), .step(let h, let t, _, _)): return g == h && s.key == t.key
        case (.obstacle(_, let a, _, _), .obstacle(_, let b, _, _)): return a.id == b.id
        case (.goal(let g, _, _, _), .goal(let h, _, _, _)), (.reached(let g, _, _, _), .reached(let h, _, _, _)): return g == h
        default: return false
        }
    }
}

/// The Roadmap, painted (`draw` in src/components/roadmap/draw.ts): what to paint, in order, and what the painting put
/// where (`seen`), for finding what is under a point (`hit`). Quiet at rest: under today's line, in gray, what got done
/// (a dot for every step, from afar a dot a week, and a check where a goal was reached); over it a fine line for every
/// goal ahead, the way to the goal you are heading for in ink from the arrow that is you, solid where steps are planned
/// and dotted where nothing is planned yet; and every goal by name where it is likely to be reached. The rest comes when
/// it is pointed at or chosen. Nothing here moves by itself, and nothing casts a shadow.
struct RoadmapScene: Sendable {
    typealias Geo = RoadmapGeometry.Geo
    typealias Layout = RoadmapGeometry.Layout
    typealias LaneAt = RoadmapGeometry.LaneAt

    /// The map's inks (the tokens' `map*` grays and the app's inks).
    enum Ink: Sendable, Hashable { case bg, ink, ink2, ink3, faint, rail, railDots, past, dot, ring, tick, band, bandOn }

    /// A font of the map's words: its size in points and its weight (400, 500, 600).
    struct Font: Sendable, Hashable {
        var size: Double
        var weight: Int
    }

    /// One call of the web's canvas.
    enum Op: Sendable {
        case rect(CGRect, Ink)
        case roundRect(CGRect, radius: Double, Ink)
        /// A line through the points: solid with flat ends, or (with `dots`) round dots `gap` apart starting `phase` in.
        case line([CGPoint], Ink, width: Double, dots: (gap: Double, phase: Double)?)
        /// A line with round ends and joins (the check of a goal reached, the arrow at the map's head).
        case mark([CGPoint], Ink, width: Double)
        case disc(CGPoint, r: Double, Ink)
        /// A disc of the page with a line round it, broken where `dash` says.
        case ring(CGPoint, r: Double, Ink, width: Double, dash: [Double])
        case diamond(CGPoint, r: Double, stroke: Ink, width: Double, fill: Ink)
        /// Words on a baseline at `y`, from `x`; with a rim of the page round them over lines (`halo`).
        case text(String, x: Double, y: Double, Font, Ink, halo: Bool)
    }

    /// What is pointed at, what is open, and where words must not go (the chip, the zoom, the panel).
    struct Paint: Sendable {
        var hover: RoadmapMark?
        var sel: String?
        var week: Int?
        var blocks: [CGRect] = []
    }

    struct Placed: Sendable {
        var g: String
        var s: RoadmapWorld.Step
        var u: Double
        var w: Double
    }

    struct Seen: Sendable {
        var lo: Layout
        var rings: [(g: String, u: Double, w: Double, reached: Bool)] = []
        var beads: [Placed] = []
        var dots: [Placed] = []
        var obst: [(g: String, h: RoadmapWorld.Hurdle, u: Double, w: Double)] = []
        var boxes: [(rect: CGRect, g: String, reached: Bool)] = []
        /// Where the calendar's marks start.
        var x0 = 0.0
        /// The arrow: on today's line, on the way you are on.
        var you = CGPoint.zero
    }

    var ops: [Op] = []
    var seen: Seen

    /// The goal the way is drawn to: the one chosen, else the one the next step is for, else the first ahead.
    static func lead(_ W: RoadmapWorld, _ sel: String?) -> String? {
        if let sel, W.by[sel]?.ahead != nil { return sel }
        return W.queue.first?.goal ?? W.goals.first?.id
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    init(_ W: RoadmapWorld, _ G: Geo, _ v: RoadmapGeometry.Viewport, _ o: Paint, measure: (String, Font) -> Double) {
        let Lo = RoadmapGeometry.layout(W, G, v)
        let VH = G.VH, FW = G.FW, R = G.R
        let uYou = Lo.uYou, z = Lo.z
        let far = z < 5
        let near = z >= 9
        let hov = o.hover
        let sel = o.sel
        let X = { (w: Double) in G.cross + w }
        let Y = { (u: Double) in VH - u }
        let U = { (t: Double) in Lo.U(t) }
        let round = RoadmapGeometry.jsRound
        var seen = Seen(lo: Lo)
        var ops: [Op] = []
        let uB = -30.0
        let uT = VH + 30
        let lead = Self.lead(W, sel)
        let tgt = lead.flatMap { Lo.lane($0) }
        let hot: String? = if case .week? = hov { nil } else { hov?.goal }
        let isOn = { (id: String) in hot == id || sel == id }
        var boxes = o.blocks
        var later: [CGRect] = []

        func free(_ b: CGRect) -> Bool {
            boxes.allSatisfy { c in !(b.minX < c.minX + c.width && c.minX < b.minX + b.width && b.minY < c.minY + c.height && c.minY < b.minY + b.height) }
        }
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func R4(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        // A word cut to a width, with an ellipsis.
        func fit(_ t: String, _ room: Double, _ font: Font) -> String {
            if measure(t, font) <= room { return t }
            var s = t
            while s.count > 1 && measure(s + "…", font) > room { s.removeLast() }
            return String(s.reversed().drop(while: \.isWhitespace).reversed()) + "…"
        }

        // ── The calendar down the side: the months, the weeks and days when close, and Today on its line.
        let right = G.rulerRight
        let x0 = right ? G.cross - G.rulerGap - G.TK : G.tickX
        let RX = right ? x0 - 10 : G.rulerX
        let tA = Lo.T(-40)
        let tB = Lo.T(VH + 40)
        let dayLines = z >= 60
        let weekLines = !dayLines && z >= 9
        let yNow = Y(uYou)
        let todayOn = uYou > 8 && uYou < VH - 8
        seen.x0 = x0

        // A week pointed at, or open: a quiet band across the lines.
        let hovWeek: Int? = if case .week(let a, _)? = hov { a } else { nil }
        let wk = hovWeek ?? o.week
        if let wk {
            let ba = Y(min(U(Double(wk + 7)), uYou))
            let bb = Y(U(Double(wk)))
            if bb > ba + 1 { ops.append(.roundRect(R4(x0 - 8, ba, X(Lo.span) + 14 - (x0 - 8), bb - ba), radius: 5, hovWeek == nil ? .bandOn : .band)) }
        }

        enum Kind { case month, year, day, week }
        var words: [(u: Double, t: String, kind: Kind)] = []
        let fA = Int(tA.rounded(.down))
        if dayLines {
            var d = fA
            while Double(d) < tB {
                let k = DayKey(ordinal: d)
                words.append((U(Double(d) + 0.5), "\(Dates.dayShort(k)) \(k.day)", .day))
                d += 1
            }
        }
        if weekLines {
            var d = RoadmapWorld.weekOf(fA)
            while Double(d) < tB {
                let k = DayKey(ordinal: d)
                if k.day > 3 { words.append((U(Double(d)), Dates.short(k), .week)) }
                d += 7
            }
        }
        var yy = DayKey(ordinal: fA).year, mm = DayKey(ordinal: fA).month
        while Double(RoadmapWorld.monthStart(yy, mm)) <= tB {
            let year = mm == 1 && !dayLines
            words.append((U(Double(RoadmapWorld.monthStart(yy, mm))), dayLines ? Dates.months[mm - 1] : year ? String(yy) : Dates.monthsShort[mm - 1],
                          year ? .year : .month))
            mm += 1
            if mm > 12 {
                mm = 1
                yy += 1
            }
        }
        func put(_ t: String, _ yb: Double, _ font: Font, _ col: Ink) -> Bool {
            let tw = measure(t, font)
            let xa = right ? RX - tw : RX
            if !free(R4(xa - 2, yb - 12, tw + 4, 16)) { return false }
            ops.append(.text(t, x: xa, y: yb, font, col, halo: false))
            return true
        }
        var placed: [Double] = []
        let today = "Today"
        let todayFont = Font(size: 12, weight: 600)
        let said = todayOn && put(today, yNow + 4, todayFont, .ink)
        if said { placed.append(yNow + 4) }
        let rank = { (k: Kind) -> Double in k == .month || k == .year ? 2 : k == .day ? 1 : 0 }
        for w in words.stableSorted(by: { rank($1.kind) - rank($0.kind) }) {
            let yb = round(Y(w.u) + 4)
            if yb < 16 || yb > VH - 6 { continue }
            // A week gives way to the month beside it.
            if placed.contains(where: { abs($0 - yb) < (w.kind == .week ? 24 : 18) }) { continue }
            let font = Font(size: 12, weight: w.kind == .year ? 600 : w.kind == .week ? 400 : 500)
            if put(w.t, yb, font, w.kind == .year ? .ink2 : w.kind == .week ? .faint : .ink3) { placed.append(yb) }
        }

        // Beside it, while a week behind you is pointed at or open: a mark for every week (close up, every day), as long
        // as what got done then was big.
        func tick(_ uu: Double, _ done: Int, _ ref: Int) {
            let y = round(Y(uu))
            let ld = done > 0 ? max(4, round(G.TK * pow(min(1, Double(done) / Double(ref)), 0.9))) : 0
            if y < 3 || y > VH - 3 || ld == 0 || y < yNow + 3 || !free(R4(x0, y - 2, G.TK, 4)) { return }
            ops.append(.rect(R4(x0, y - 1, ld, 2), .tick))
        }
        if wk != nil && !near {
            var a = RoadmapWorld.weekOf(fA)
            while Double(a) < tB && a <= W.NOW {
                tick(min(U(Double(a) + 3.5), uYou - 6), W.weekEffort(a), W.ref.week)
                a += 7
            }
        } else if wk != nil {
            var n = max(W.T0, fA)
            while Double(n) < tB && n <= W.NOW {
                tick(U(Double(n) + 0.5), W.dayEffort(n), W.ref.day)
                n += 1
            }
        }

        // Today: one line across the map. Under it is what happened, over it what is planned and likely.
        if todayOn {
            // With the calendar on the left (on a phone), the line starts after the word, however long it is.
            let from = right || !said ? x0 : max(x0, RX + measure(today, todayFont) + 6)
            ops.append(.rect(R4(from, yNow - 0.5, FW - from, 1), .ink))
        }

        // ── A line for every goal. Behind today it is what happened, in gray: a dot for every step done (from afar a dot
        //    a week, bigger for a fuller week). Ahead it is the plan: a fine line, dotted where nothing is planned yet.
        //    Pointed at, a line says the rest: it turns dark, with a ring for every step planned and a diamond where
        //    something stands in the way.
        func trace(_ l: LaneAt, _ f: Double, _ t: Double, _ run: Double) -> [CGPoint] {
            let k0 = l.ub - R
            let xr = X(l.w)
            var pts = [P(X(Lo.wOf(l, f)), Y(f))]
            if f < k0 { pts.append(P(xr, Y(min(t, k0)))) }
            if t > k0 {
                let fa = asin(RoadmapWorld.clamp((max(f, k0) - k0) / R, 0, 1))
                let ta = asin(RoadmapWorld.clamp((min(t, l.ub) - k0) / R, 0, 1))
                for q in 1...8 {
                    let th = fa + (ta - fa) * Double(q) / 8
                    pts.append(P(xr + R * (1 - cos(th)), Y(k0 + R * sin(th))))
                }
                if run != 0 && t >= l.ub { pts.append(P(X(Lo.wCol) - run, Y(l.ub))) }
            }
            return pts
        }
        func dotted(_ pts: [CGPoint], _ col: Ink, _ wd: Double, _ gap: Double, _ off: Double) {
            ops.append(.line(pts, col, width: wd, dots: (gap, (off.truncatingRemainder(dividingBy: gap) + gap).truncatingRemainder(dividingBy: gap))))
        }
        func planTo(_ g: RoadmapWorld.Ahead) -> Double {
            if let from = g.gapFrom { return U(Double(from) + 0.5) }
            return g.late != 0 ? U(g.tip) : 1e9
        }
        // The plan: solid as far as steps are planned, dotted on from there.
        func aheadOf(_ l: LaneAt, _ f: Double, _ lineCol: Ink, _ lineW: Double, _ dotCol: Ink, _ dotW: Double, _ gap: Double, _ mr: Double) {
            guard l.ub >= uB, let g = W.ahead(l.id) else { return }
            let s0 = max(f, uB)
            let e1 = min(l.ub, uT)
            let whole = l.ub <= uT
            let uP = planTo(g)
            let s1 = RoadmapWorld.clamp(uP, s0, max(s0, e1))
            if e1 <= s0 && !whole { return }
            if s1 > s0 { ops.append(.line(trace(l, s0, s1, uP >= l.ub && whole ? mr : 0), lineCol, width: lineW, dots: nil)) }
            if uP < l.ub && (e1 > s1 || whole) { dotted(trace(l, s1, max(s1, e1), whole ? mr : 0), dotCol, dotW, gap, s1 - uP) }
        }
        func hovered(_ id: String, _ s: RoadmapWorld.Step) -> Bool {
            if case .step(let g, let t, _, _)? = hov { return g == id && t.key == s.key }
            return false
        }
        func hoveredObstacle(_ h: RoadmapWorld.Hurdle) -> Bool {
            if case .obstacle(_, let x, _, _)? = hov { return x.id == h.id }
            return false
        }

        for l in Lo.lanes {
            if l.ub < uB || l.ua > uT { continue }
            guard let g = W.by[l.id] else { continue }
            let isT = l.id == tgt?.id
            let on = isOn(l.id)
            let mr = l.reached ? G.DISC : G.RING
            let f = max(l.ua, uB)
            let pastTo = min(l.ub, uYou, uT)
            let pcol: Ink = on ? .ink : .past
            if pastTo > f { ops.append(.line(trace(l, f, pastTo, l.reached ? mr : 0), pcol, width: 2, dots: nil)) }
            // The day the goal was set.
            if on && l.ua > uB { ops.append(.rect(R4(X(l.w) - 4, round(Y(l.ua)) - 1, 8, 2), pcol)) }
            if let a = g.ahead, !isT {
                aheadOf(l, uYou, on ? .ink2 : .rail, on ? 1.5 : 1, on ? .ink3 : .railDots, 1.7, 4.6, mr)
                if on && a.late != 0 {
                    let ud = U(a.tip)
                    if ud > uB && ud < uT && ud < l.ub - 2 { ops.append(.rect(R4(X(Lo.wOf(l, ud)) - 4, round(Y(ud)) - 1, 8, 2), .ink)) }
                }
            }
            // What got done on it.
            if far {
                var lastD = -1e9
                for q in W.weekly(l.id) {
                    let uu = max(min(U(Double(q.a) + 3.5), uYou - 5, l.ub - R - 3), l.ua + 3)
                    let rr = G.DOT * (0.66 + 0.19 * Double(min(q.c, 4)))
                    if uu < uB || uu > uT || uu > uYou - 3 || uu - lastD < rr * 2 + 1.5 { continue }
                    if isT && uYou - uu < G.NEAR - 4 { continue } // under the arrow that is you
                    lastD = uu
                    ops.append(.disc(P(X(Lo.wOf(l, uu)), Y(uu)), r: rr, on ? .ink : .dot))
                }
            } else {
                for s in g.done {
                    let uu = min(U(Double(s.n) + 0.5), l.ub - 1)
                    if uu < uB || uu > uT || (isT && uYou - uu < G.NEAR - 4) { continue }
                    let ww = Lo.wOf(l, uu)
                    let hv = hovered(l.id, s)
                    seen.dots.append(Placed(g: l.id, s: s, u: uu, w: ww))
                    ops.append(.disc(P(X(ww), Y(uu)), r: hv ? G.DOT + 1.8 : G.DOT, on || hv ? .ink : .dot))
                }
            }
            // What is planned on the line pointed at, and what stands in the way there.
            if let a = g.ahead, !isT, on {
                for s in a.ahead {
                    let uu = min(U(Double(s.n) + 0.5), l.ub - 1)
                    if uu < uYou - 1 || uu < uB || uu > uT { continue }
                    let ww = Lo.wOf(l, uu)
                    seen.dots.append(Placed(g: l.id, s: s, u: uu, w: ww))
                    if hovered(l.id, s) { ops.append(.disc(P(X(ww), Y(uu)), r: G.DOT + 2.2, .ink)) }
                    else { ops.append(.ring(P(X(ww), Y(uu)), r: near ? G.DOT + 0.9 : G.DOT + 0.2, .ink2, width: near ? 1.3 : 1.1, dash: [])) }
                }
                for h in a.hurdles {
                    let uu = min(U(Double(h.n) + 0.5), l.ub - 1)
                    if uu < uYou + 4 || uu < uB || uu > uT { continue }
                    let ww = Lo.wOf(l, uu)
                    let hv = hoveredObstacle(h)
                    seen.obst.append((l.id, h, uu, ww))
                    ops.append(.diamond(P(X(ww), Y(uu)), r: G.OB * 0.68, stroke: hv ? .ink : h.fix != nil ? .ring : .ink3, width: 1.3, fill: hv ? .ink : .bg))
                }
            }
        }

        // ── The way to the goal you are heading for, in ink from the arrow that is you: solid as far as its steps are
        //    planned, dotted on from there.
        if let tgt, let tg = W.ahead(tgt.id) {
            let lim = min(tgt.ub, uT)
            aheadOf(tgt, uYou, .ink, G.LINE, .ink, G.LINE * 0.72, G.LINE * 2.1, G.RING)
            let BR = far ? G.BEAD - 0.8 : G.BEAD
            let leadOn = isOn(tgt.id)
            func onRoute(_ day: Int) -> Double? {
                let uu = min(U(Double(day) + 0.5), tgt.ub - 1)
                return uu > uYou + G.NEAR && uu < lim && uu > uB ? uu : nil
            }
            let obU = leadOn ? tg.hurdles.compactMap { onRoute($0.n) } : []
            var lastB = -1e9
            if near || leadOn {
                for s in tg.ahead {
                    guard let uu = onRoute(s.n) else { continue }
                    // What stands in the way stands over it.
                    if obU.contains(where: { abs($0 - uu) < BR + G.OB + (far ? 5 : 1) }) { continue }
                    let ww = Lo.wOf(tgt, uu)
                    seen.beads.append(Placed(g: tgt.id, s: s, u: uu, w: ww))
                    if hovered(tgt.id, s) {
                        ops.append(.disc(P(X(ww), Y(uu)), r: BR + 2.4, .ink))
                        ops.append(.disc(P(X(ww), Y(uu)), r: 1.7, .bg))
                        continue
                    }
                    // Close behind the last one: that ring says both.
                    if uu - lastB < BR * 2 + (far ? 8 : 4.5) { continue }
                    lastB = uu
                    ops.append(.ring(P(X(ww), Y(uu)), r: BR, .ink, width: far ? 1.8 : 2, dash: []))
                }
            }
            // The day it is due, where no step stands on it.
            if leadOn && tg.late != 0 {
                let ud = U(tg.tip)
                if !seen.beads.contains(where: { abs($0.u - ud) < G.BEAD + 5 }) && ud > uB && ud < uT && ud < tgt.ub - 2 {
                    ops.append(.rect(R4(X(Lo.wOf(tgt, ud)) - 6, round(Y(ud)) - 1, 12, 2), .ink))
                }
            }
            // What Claude suggests for the stretch with no plan: a fine ring from afar, a broken one close up.
            for s in tg.ideas {
                guard let uu = onRoute(s.n) else { continue }
                let ww = Lo.wOf(tgt, uu)
                seen.beads.append(Placed(g: tgt.id, s: s, u: uu, w: ww))
                if far { ops.append(.ring(P(X(ww), Y(uu)), r: BR - 0.4, .ink3, width: 1.2, dash: [])) }
                else { ops.append(.ring(P(X(ww), Y(uu)), r: BR + 0.6, .ink, width: 1.4, dash: [1.8, 2])) }
            }
            if leadOn {
                for h in tg.hurdles {
                    guard let uu = onRoute(h.n) else { continue }
                    let ww = Lo.wOf(tgt, uu)
                    let hv = hoveredObstacle(h)
                    seen.obst.append((tgt.id, h, uu, ww))
                    ops.append(.diamond(P(X(ww), Y(uu)), r: G.OB, stroke: h.fix != nil && !hv ? .faint : .ink, width: 1.8, fill: hv ? .ink : .bg))
                }
            }
        }

        // ── The goals, in one column at the right, each where its line ends: a ring for a goal ahead (a ring round a dot
        //    for the one you are heading for, a broken ring for one with no date), a check for a goal reached.
        var marks: [LaneAt] = []
        for l in Lo.lanes {
            if l.ub < -12 || l.ub > VH + 10 { continue }
            guard let g = W.by[l.id] else { continue }
            let cx = X(Lo.wCol)
            let cy = Y(l.ub)
            let on = isOn(l.id)
            let r = l.reached ? G.DISC : G.RING
            seen.rings.append((l.id, l.ub, Lo.wCol, l.reached))
            marks.append(l)
            later.append(R4(cx - r - 5, cy - r - 5, r * 2 + 10, r * 2 + 10))
            later.append(R4(X(l.w), cy - 4, Lo.wCol - l.w, 8))
            if case .reached = g {
                if sel == l.id { ops.append(.ring(P(cx, cy), r: r + 4, .ink, width: 1, dash: [])) }
                ops.append(.disc(P(cx, cy), r: r, on ? .ink : .ink3))
                let k = r / 7
                ops.append(.mark([P(cx - 3.1 * k, cy + 0.2 * k), P(cx - 0.9 * k, cy + 2.4 * k), P(cx + 3.3 * k, cy - 2.2 * k)], .bg, width: 1.7))
            } else if l.id == tgt?.id {
                ops.append(.ring(P(cx, cy), r: r, .ink, width: 2.2, dash: []))
                ops.append(.disc(P(cx, cy), r: r * 0.38, .ink))
            } else {
                ops.append(.ring(P(cx, cy), r: r - 0.5, on ? .ink : .ink2, width: 1.6, dash: g.ahead?.due == nil ? [2.4, 2.6] : []))
            }
        }

        // Their names at the right of each, and nothing more: the one you are heading for in bold. When each is likely to
        // be reached, and what is in the way, come on hover. Names of goals close together stack, as near their goals as
        // they can.
        struct Sign {
            var l: LaneAt
            var isT: Bool
            var name: String
            var font: Font
            var tw: Double
            var h: Double
            var want: Double
            var y: Double
        }
        let tx = X(Lo.wCol) + G.RING + G.GAP
        let room = FW - 6 - tx
        var signs: [Sign] = []
        if room >= 40 {
            for l in marks {
                let isT = l.id == tgt?.id
                let font = Font(size: G.NAME, weight: isT || isOn(l.id) ? 600 : l.reached ? 400 : 500)
                let name = fit(W.by[l.id]?.goal.title ?? "", room, font)
                let h = G.NAME + 5
                var want = Y(l.ub) - h / 2
                if todayOn { want = l.ub < uYou ? max(want, yNow + 5) : min(want, yNow - 5 - h) } // clear of today's line
                // Half out of the view, it would push the others off their goals.
                if !isT && (want < 4 || want + h > VH - 4) { continue }
                signs.append(Sign(l: l, isT: isT, name: name, font: font, tw: measure(name, font), h: h, want: want, y: want))
            }
        }
        // As near its goals as the stack can stand, inside the view.
        func top(_ list: [Int], _ h: Double) -> Double {
            var acc = 0.0, sum = 0.0
            for i in list {
                sum += signs[i].want - acc
                acc += signs[i].h + G.SG
            }
            return RoadmapWorld.clamp(sum / Double(list.count), 6, VH - 6 - h)
        }
        func stack() {
            var stacks: [(list: [Int], h: Double)] = []
            for i in signs.indices.stableSorted(by: { signs[$0].want - signs[$1].want }) {
                stacks.append(([i], signs[i].h))
                // A stack that runs into the one above joins it.
                while stacks.count > 1 {
                    let a = stacks[stacks.count - 2], b = stacks[stacks.count - 1]
                    if top(a.list, a.h) + a.h + G.SG <= top(b.list, b.h) { break }
                    stacks[stacks.count - 2] = (a.list + b.list, a.h + G.SG + b.h)
                    stacks.removeLast()
                }
            }
            for st in stacks {
                var y = top(st.list, st.h)
                for i in st.list {
                    signs[i].y = y
                    y += signs[i].h + G.SG
                }
            }
        }
        // A name pushed far from its goal would stand by another: it waits for the pointer.
        while true {
            stack()
            var worst: (i: Int, d: Double)?
            for (i, sg) in signs.enumerated() {
                let d = abs(sg.y - sg.want)
                if !sg.isT && d > sg.h * 0.55 && (worst == nil || d > worst!.d) { worst = (i, d) }
            }
            // The one you are heading for stands by its goal: the nearest other gives way.
            if worst == nil, let lead1 = signs.first(where: \.isT), abs(lead1.y - lead1.want) > lead1.h * 0.3 {
                for (i, sg) in signs.enumerated() {
                    let d = abs(sg.want - lead1.want)
                    if !sg.isT && (worst == nil || d < worst!.d) { worst = (i, d) }
                }
            }
            guard let worst else { break }
            signs.remove(at: worst.i)
        }
        for sg in signs.stableSorted(by: { ($1.isT ? 1 : 0) - ($0.isT ? 1 : 0) }) {
            let b = R4(tx - 4, sg.y - 2, sg.tw + 8, sg.h + 4)
            if !free(b) { continue } // no room: the goal says it on hover
            boxes.append(b)
            seen.boxes.append((b, sg.l.id, sg.l.reached))
            ops.append(.text(sg.name, x: tx, y: sg.y + 2 + G.NAME - 1, sg.font, sg.isT || isOn(sg.l.id) ? .ink : sg.l.reached ? .ink3 : .ink2, halo: false))
        }
        boxes.append(contentsOf: later)

        // The goal you are heading for is further up than the view: the head of the map says which, and how far.
        if let tgt, tgt.ub > VH + 10, uYou < VH - 60, let g = W.ahead(tgt.id) {
            let ex = X(Lo.span) + 18
            let ey = 26.0
            let left = Int(round(g.end - 1 - Double(W.NOW)))
            let sub = g.due == nil ? "no date" : RoadmapWords.count(left, "in {n} day", "in {n} days")
            let subFont = Font(size: 12, weight: 400), nameFont = Font(size: 12.5, weight: 600)
            let sw = measure(sub, subFont)
            let nm = fit(g.goal.title, max(40, FW - 12 - ex - 22 - sw), nameFont)
            let nw = measure(nm, nameFont)
            let be = R4(ex - 4, ey - 13, nw + sw + 34, 18)
            if free(be) {
                boxes.append(be)
                seen.boxes.append((be, tgt.id, false))
                ops.append(.mark([P(ex + 1, ey - 3.5), P(ex + 5, ey - 7.5), P(ex + 9, ey - 3.5)], .ink, width: 1.5))
                ops.append(.text(nm, x: ex + 16, y: ey, nameFont, .ink, halo: false))
                ops.append(.text(sub, x: ex + 22 + nw, y: ey, subFont, .ink3, halo: false))
            }
        }

        // ── Close up, the steps on your way say their names at the right of the lines, level with their day; another
        //    line's steps say theirs while it is pointed at or open, each with its goal. Behind today they are what got done.
        if near {
            let says = (seen.beads.map { (b: $0, mine: true, on: isOn($0.g)) }
                + seen.dots.filter { $0.g == lead || isOn($0.g) }.map { (b: $0, mine: $0.g == lead, on: isOn($0.g)) })
                .stableSorted { p, q in
                    p.on != q.on ? (q.on ? 1 : -1) : p.mine != q.mine ? (q.mine ? 1 : -1) : abs(p.b.u - uYou) - abs(q.b.u - uYou)
                }
            var rows: [Double] = []
            let step = 17.0
            let xn = X(Lo.span) + 20
            let space = FW - 12 - xn
            let font = Font(size: 12, weight: 400)
            for (b, mine, _) in says {
                if abs(b.u - uYou) < 11 { continue }
                let yb = round(Y(b.u) + 4)
                var y: Double?
                for d in z >= 60 ? [0, -step, step, -2 * step, 2 * step, -3 * step] : [0] {
                    let yy = yb + d
                    // On the same side of today's line as its step, and clear of the rows already there.
                    if yy > 16 && yy < VH - 6 && (yy - 4 - yNow) * (yb - 4 - yNow) > 0 && rows.allSatisfy({ abs($0 - yy) >= step }) {
                        y = yy
                        break
                    }
                }
                guard let y else { continue }
                let gname = mine ? "" : W.by[b.g]?.goal.title ?? ""
                let gw = gname.isEmpty ? 0 : min(measure(gname, font), space / 3) + 10
                if space - gw < 60 { continue }
                let t = fit(b.s.title, space - gw, font)
                let tw = measure(t, font)
                let bx = R4(xn - 2, y - 12, tw + gw + 4, 16)
                if !free(bx) { continue }
                boxes.append(bx)
                rows.append(y)
                ops.append(.text(t, x: xn, y: y, font, !b.s.done && b.s.task != nil ? .ink : .ink2, halo: true))
                if !gname.isEmpty { ops.append(.text(fit(gname, gw - 10, font), x: xn + tw + 10, y: y, font, .faint, halo: true)) }
            }
        }

        seen.you = P(X(tgt.map { Lo.wOf($0, uYou) } ?? 0), Y(uYou))
        self.ops = ops
        self.seen = seen
    }

    /// What is under a point of the map, the nearest first: a step, an obstacle, a goal, a name, a line, a week behind
    /// you. A finger reaches further than a pointer (`reach`, added to the web's distances).
    static func hit(_ seen: Seen?, _ G: Geo, _ x: Double, _ y: Double, reach: Double = 0) -> RoadmapMark? {
        guard let seen else { return nil }
        let Lo = seen.lo
        let u = G.VH - y
        let w = x - G.cross
        func dist(_ uu: Double, _ ww: Double) -> Double { hypot(G.cross + ww - x, G.VH - uu - y) }
        func nearest<T>(_ list: [T], _ within: Double, _ at: (T) -> (u: Double, w: Double)) -> T? {
            var best: T?
            var bd = within
            for p in list {
                let d = dist(at(p).u, at(p).w)
                if d < bd {
                    bd = d
                    best = p
                }
            }
            return best
        }
        if let b = nearest(seen.beads, 8 + reach, { ($0.u, $0.w) }) { return .step(b.g, b.s, u: b.u, w: b.w) }
        if let o = nearest(seen.obst, 9 + reach, { ($0.u, $0.w) }) { return .obstacle(o.g, o.h, u: o.u, w: o.w) }
        if let r = nearest(seen.rings, G.RING + 7 + reach, { ($0.u, $0.w) }) {
            return r.reached ? .reached(r.g, at: .ring, u: r.u, w: r.w) : .goal(r.g, at: .ring, u: r.u, w: r.w)
        }
        if let box = seen.boxes.first(where: { x >= $0.rect.minX && x <= $0.rect.maxX && y >= $0.rect.minY && y <= $0.rect.maxY }) {
            let u = G.VH - box.rect.midY, w = box.rect.maxX - G.cross
            return box.reached ? .reached(box.g, at: .name, u: u, w: w) : .goal(box.g, at: .name, u: u, w: w)
        }
        if let d = nearest(seen.dots, 6 + reach, { ($0.u, $0.w) }) { return .step(d.g, d.s, u: d.u, w: d.w) }
        // On a line ahead of today, or along its turn to its goal.
        var lane: RoadmapMark?
        var bd = max(G.LW / 2, 5) + reach
        for l in Lo.lanes {
            if abs(u - l.ub) < 6 + reach && w > l.w + G.R && w < Lo.wCol {
                return l.reached ? .reached(l.id, at: .lane, u: l.ub, w: w) : .goal(l.id, at: .lane, u: l.ub, w: w)
            }
            if l.reached || u <= Lo.uYou + 4 || u > l.ub { continue }
            let d = abs(w - Lo.wOf(l, u))
            if d < bd {
                bd = d
                lane = .goal(l.id, at: .lane, u: u, w: Lo.wOf(l, u))
            }
        }
        if let lane { return lane }
        // Behind today: the week.
        if u < Lo.uYou - 2 && u > Lo.uStart && x >= seen.x0 - 8 && w <= Lo.span + 14 { return .week(RoadmapWorld.weekOf(Lo.T(u)), u: u) }
        return nil
    }
}
