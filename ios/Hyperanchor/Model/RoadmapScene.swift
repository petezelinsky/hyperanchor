import CoreGraphics
import Foundation

/// What the Roadmap points at or has open: a goal, or a stretch of days (the web's `Mark`).
enum RoadmapPick: Hashable, Sendable {
    case goal(String)
    case stretch(Stretch)

    struct Stretch: Hashable, Sendable {
        enum Kind: Hashable, Sendable { case day, week, month }
        var kind: Kind
        /// Its first day, and the day after its last.
        var a: Int
        var b: Int

        static func day(_ n: Int) -> Stretch { Stretch(kind: .day, a: n, b: n + 1) }
    }

    var goal: String? { if case .goal(let g) = self { g } else { nil } }
    var stretch: Stretch? { if case .stretch(let s) = self { s } else { nil } }
}

/// One frame of the Roadmap, as the web's `draw` (src/components/roadmap/draw.ts) paints it, in drawing order: the
/// ruler, the road behind you, the strands ahead, the goals, their words. Made from a world and a view; the canvas only
/// paints it, and touches are matched against what it says can be touched. Points are the map's, from its top left.
struct RoadmapScene: Sendable {
    /// The map's colors (the web's `Pal`: the page's tokens).
    enum Ink: Sendable, Hashable { case land, ink, ink2, ink3, past, pastHov, pastOn, dim, dimHov, tick, halo, sel }

    struct Font: Sendable, Hashable {
        var size: Double
        /// 400, 500 or 600.
        var weight: Int
    }

    struct Label: Sendable, Hashable {
        var text: String
        var font: Font
        var x: Double
        /// The middle of the line.
        var y: Double
        /// Ends at `x` instead of starting there.
        var right = false
        var ink: Ink
        var alpha = 1.0
        /// A ring of the ground around the letters, so a line under them never cuts through.
        var halo = true
    }

    enum Item: Sendable {
        /// The road behind you between two moments: its outline, and a round end where it began.
        case band(outline: [CGPoint], end: CGPoint?, endRadius: Double, ink: Ink, alpha: Double)
        /// A tick of the ruler.
        case tick(y: Double, alpha: Double)
        /// The ground under a ruler's word that is open or pointed at.
        case pill(CGRect, ink: Ink, alpha: Double)
        /// A straight line; `clip`: only what lies below this height shows (the road growing).
        case line(from: CGPoint, to: CGPoint, width: Double, ink: Ink, clip: Double?)
        /// A goal's strand: up the trunk from you, then a branch out to its ring.
        case branch(from: CGPoint, to: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint, width: Double, ink: Ink, clip: Double?)
        /// The ground fading in over a stretch, from clear at `clear` to solid at `solid`.
        case fade(CGRect, clear: Double, solid: Double, clip: Double?)
        /// A light running up a strand: clear at `from`, `alpha` halfway, clear at `to`.
        case glint(x: Double, from: Double, to: Double, width: Double, alpha: Double, clip: Double?)
        case disc(center: CGPoint, radius: Double, ink: Ink, alpha: Double)
        /// A goal still to reach: the ground inside, a line around.
        case ring(center: CGPoint, radius: Double, width: Double, ink: Ink, alpha: Double)
        /// Only a line around (a goal answering the light).
        case circle(center: CGPoint, radius: Double, width: Double, ink: Ink, alpha: Double)
        case label(Label)
    }

    /// A goal on the map and what touches it (the web's `Hit`).
    struct Mark: Sendable, Hashable {
        var goal: String
        var name: String
        var sub: String
        var done: Bool
        /// -1 its branch leaves to the left, 1 to the right, 0 straight ahead (or reached).
        var side: Int
        var center: CGPoint
        /// Where its words are, when they show.
        var box: CGRect?
        /// Its words wait (under the next step or the panel, or with no room).
        var hidden: Bool
        /// Its branch, as points along it.
        var points: [CGPoint]
        var alpha: Double
    }

    /// A word of the ruler that can be touched.
    struct Rule: Sendable, Hashable {
        var rect: CGRect
        var stretch: RoadmapPick.Stretch
    }

    var items: [Item] = []
    var marks: [Mark] = []
    var rules: [Rule] = []
    /// Where you stand.
    var you: CGPoint = .zero
    /// The days the ruler shows, less a sliver at either edge: what the bar names.
    var a: Double = 0, b: Double = 0
    var x0: Double = 0
    /// A strand's width (or the single line's).
    var sw: Double = 10

    // MARK: Measures (the web's)

    static let road = 28.0, swMin = 3.5, swMax = 10.0, goalR = 6.5, halfMin = 1.5, halfMax = road / 2, reach = 110.0, rise = 150.0
    static let subFont = Font(size: 12.5, weight: 400), startFont = Font(size: 12.5, weight: 500)

    /// Where the road stands: always in the same place, a little left of the middle. The panel comes in over the empty
    /// side and moves nothing.
    static func trunkX(_ width: Double) -> Double { Double(RoadmapWorld.jsRound(width * 0.485)) }

    /// Narrower than this, the branches stay closer in, names are smaller and months short.
    static func narrow(_ width: Double) -> Bool { width < 560 }

    struct Lit: Sendable, Hashable {
        /// The goal whose strand it runs up (nil: the single line).
        var goal: String?
        /// 0…1 of its way.
        var k: Double
        /// After a step is done: brighter, and the goal answers.
        var strong = false
    }

    /// What a frame is made from.
    struct Input {
        var world: RoadmapWorld
        var width: Double
        var height: Double
        var view: RoadmapView
        var hover: RoadmapPick?
        /// The stretch pointed at is a word of the ruler (the word gets a ground of its own).
        var hoverFromRule = false
        /// What the panel has open.
        var selected: RoadmapPick?
        /// What lies over the map (the next step, the panel): no words go under it.
        var blocks: [CGRect] = []
        /// The width the panel takes at the right edge.
        var inset: Double = 0
        /// Where you stand, while you move after a step is done.
        var now: Double?
        /// Arriving: the road grows up from you, 0…1; nil: grown.
        var grow: Double?
        var lit: Lit?
        /// A stretch taller than the map keeps its ruler word between these heights (from the top, from the bottom).
        var ruleTop = 150.0, ruleBottom = 80.0
        /// The words' size against the web's (Dynamic Type).
        var textScale = 1.0
        /// The first day of the week a day is in.
        var weekOf: (Int) -> Int = { DayKey(ordinal: $0).startOfWeek.ordinal }
        /// The width of a text in a font.
        var measure: (String, Font) -> Double
    }

    init() {}

    init(_ i: Input) {
        let W = i.world, VW = i.width, VH = i.height, z = i.view.z, ts = i.textScale
        let T0 = Double(W.T0), END = Double(W.END), NOW = W.NOW
        let nowT = i.now ?? W.nowT
        let SL = W.strands, N = SL.count
        let tree = N >= 2
        let X0 = Self.trunkX(VW), EW = VW - i.inset
        let narrow = Self.narrow(VW)
        let focus = i.selected?.goal, point = i.hover?.goal
        let R = Self.goalR
        let WE = W.warp(z)
        func Y(_ t: Double) -> Double { VH / 2 + (T0 - W.stretch(t, WE) - i.view.cy) * z }
        func TY(_ y: Double) -> Double { W.unstretch(T0 - i.view.cy - (y - VH / 2) / z, WE) }
        let tTop = TY(0), tBot = TY(VH), pad = 200 / z
        func blocked(_ r: CGRect, _ more: [CGRect] = []) -> Bool { i.blocks.contains { Self.overlap(r, $0) } || more.contains { Self.overlap(r, $0) } }
        func scaled(_ f: Font) -> Font { Font(size: f.size * ts, weight: f.weight) }
        let clamp = RoadmapWorld.clamp, smooth = RoadmapWorld.smooth
        var items: [Item] = []

        // ── arriving: the road grows up from where you are
        let gk = i.grow ?? 1
        let front = gk >= 1 ? Double.infinity : nowT + (END - nowT) * (1 - pow(1 - gk, 2.2))
        let you = CGPoint(x: X0, y: Y(nowT))
        func born(_ x: Double, _ y: Double) -> Double { gk >= 1 ? 1 : smooth(0, 1, (gk * 1500 - hypot(x - you.x, y - you.y)) / 70) }

        // ── behind you: the road you walked, as wide as the effort of what got done there. From far away its width tells
        //    the months apart, closer the weeks; close up a day shows, and a day off narrows the road to a thread
        let SP = W.spread(max(1.5 - 0.9 * smooth(40, 90, z), 12 / z))
        func eAt(_ n: Int) -> Double { SP.e[min(max(n, W.T0), NOW) - W.T0] }
        func half(_ t: Double) -> Double {
            let u = t - 0.5, n0 = Int(u.rounded(.down)), f = u - Double(n0)
            let e = eAt(n0) + (eAt(n0 + 1) - eAt(n0)) * f
            return Self.halfMin + (Self.halfMax - Self.halfMin) * min(1, e / SP.ref)
        }

        // ── the goals: ahead each stands at its date, at the end of its branch or straight ahead; the ones you reached
        //    lie on the road behind you. From far away the branches are smaller, and on a narrow screen they stay closer in.
        let far = clamp(z / 2.2, 0.55, 1), reach = Self.reach * far * (narrow ? 0.6 : 1), rise = Self.rise * far
        let SW = N > 0 ? clamp(Self.road / Double(N), Self.swMin, Self.swMax) : Self.swMax, ONE = min(Self.swMax, Self.road / 2)
        var side: [String: Int] = [:], lane: [String: Double] = [:]
        do {
            var left: [String] = [], right: [String] = [], mid: [String] = []
            for (k, s) in SL.enumerated() {
                let sd = tree && k < N - 1 ? (k % 2 == 1 ? -1 : 1) : 0      // to the right and to the left in turn
                side[s.goal] = sd
                if sd < 0 { left.append(s.goal) } else if sd > 0 { right.append(s.goal) } else { mid.append(s.goal) }
            }
            for (k, g) in (left + mid + right.reversed()).enumerated() { lane[g] = tree ? (Double(k) - Double(N - 1) / 2) * SW : 0 }
        }
        struct M {
            var g: String, name: String, sub: String, done: Bool, side: Int
            var x0: Double, y1: Double, hh: Double, x: Double, y: Double, t: Double, a: Double
            var text = "", lx = 0.0, ly = 0.0, nw = 0.0, lft = false, below = false, box: CGRect?, hid = false, shown = false
        }
        var marks: [M] = []
        for s in SL {
            let yt = Y(s.tip), sd = side[s.goal] ?? 0
            let hh = sd != 0 ? max(0, min(rise, you.y - 14 - yt)) : 0, x0 = X0 + (lane[s.goal] ?? 0)
            marks.append(M(g: s.goal, name: s.name, sub: s.sub, done: false, side: sd, x0: x0, y1: yt + hh, hh: hh,
                           x: sd != 0 ? X0 + Double(sd) * reach : x0, y: yt, t: s.tip,
                           a: gk >= 1 ? 1 : smooth(0, 1, (front - s.tip) * z / 30)))
        }
        for r in W.reached {
            var t = r.tip, yt = Y(t)
            if abs(yt - you.y) < 26 {      // right beside you: it stands clear of you
                yt = you.y + 26
                t = TY(yt)
            }
            marks.append(M(g: r.goal, name: r.name, sub: r.sub, done: true, side: 0, x0: X0, y1: yt, hh: 0, x: X0, y: yt, t: t,
                           a: gk >= 1 ? 1 : born(X0, yt)))
        }
        var lastM: Int?
        for (k, m) in marks.enumerated() where !m.done && m.side == 0 && (lastM.map { m.y < marks[$0].y } ?? true) { lastM = k }

        // ── words. A goal says its name, and nothing else until it is pointed at or open: then its date too. Laid out
        //    first, so the ruler can give way to them
        var gboxes: [CGRect] = []
        var tops: [Int: Double] = [-1: .infinity, 0: .infinity, 1: .infinity]
        var active: Int?
        let nameFont = scaled(Font(size: narrow ? 13.5 : 14.5, weight: 600))
        // every ring is in the way of a name but its own
        func ringBox(_ q: M) -> CGRect { CGRect(x: q.x - R - 4, y: q.y - R - 4, width: 2 * R + 8, height: 2 * R + 8) }
        func clash(_ r: CGRect, _ me: Int) -> Bool {
            gboxes.contains { Self.overlap(r, $0) } || marks.indices.contains { $0 != me && marks[$0].a > 0.02 && Self.overlap(r, ringBox(marks[$0])) }
        }
        func place(_ m: M, _ lx: Double, _ lft: Bool, _ cy: Double) -> (s: String, nw: Double, lx: Double, lft: Bool, box: CGRect) {
            // the room up to the edge, less the box's own padding (9) and a margin, so a name that fits is never cut off
            let room = min(narrow ? 200 : 260, lft ? lx - 14 : EW - 14 - lx)
            let s = room >= 44 ? Self.fit(m.name, room, nameFont, i.measure) : ""
            let nw = s.isEmpty ? 0 : i.measure(s, nameFont)
            return (s, nw, lx, lft, CGRect(x: (lft ? lx - nw : lx) - 9, y: cy - 13 * ts, width: ceil(nw) + 18, height: 26 * ts))
        }
        let byHeight = marks.indices.sorted { marks[$0].y != marks[$1].y ? marks[$0].y > marks[$1].y : $0 < $1 }
        for k in byHeight {
            let m = marks[k]
            let tip = !m.done && m.side != 0, col = tip ? m.side : 0
            let cy = min(m.y, tops[col]! - 22 * ts)
            if cy < -40 || cy > VH + 40 { continue }
            var at = tip ? place(m, m.x + Double(m.side) * (R + 11), m.side < 0, cy)
                : place(m, m.done ? X0 + max(half(m.t), R + 2.5) + 11 : m.x + R + 12, false, cy)
            // the goal at the end of the road says its name to the right; when a goal close in time stands there, to the left
            if !tip && !m.done && clash(at.box, k) {
                let left = place(m, m.x - R - 12, true, cy)
                if !left.s.isEmpty && !clash(left.box, k) && left.box.minX >= 4 { at = left }
            }
            marks[k].text = at.s
            marks[k].lx = at.lx
            marks[k].ly = cy
            marks[k].nw = at.nw
            marks[k].lft = at.lft
            marks[k].below = tip || at.lft
            tops[col] = cy
            marks[k].box = at.box
            // under the next step or the panel: the words wait
            let hid = at.s.isEmpty || blocked(at.box) || at.box.maxX > EW - 4 || at.box.minX < 4
            marks[k].hid = hid
            if m.a < 0.02 || hid { continue }
            gboxes.append(at.box)
            marks[k].shown = true
            if point == m.g || (focus == m.g && active == nil) { active = k }
        }

        // ── time: a ruler at the left edge. From far away it counts months, closer weeks, close up days. Its words open
        //    the panel.
        let aMo = 1 - smooth(8.5, 10, z), aWk = smooth(10, 11.5, z) * (1 - smooth(60, 68, z)), aDy = smooth(70, 78, z)
        var rules: [Rule] = []
        let thisYear = DayKey(ordinal: NOW).year
        let hovRule: RoadmapPick.Stretch? = if case .stretch(let s)? = i.hover, i.hoverFromRule { s } else { nil }
        let selStretch = i.selected?.stretch
        func rule(_ alpha: Double, _ a: Int, _ b: Int, _ name: String, _ cur: Bool, _ kind: RoadmapPick.Stretch.Kind) -> Bool {
            let ya = Double(RoadmapWorld.jsRound(Y(Double(a)))) + 0.5, hh = 10 * ts
            if ya > 6 && ya < VH - 6 && !blocked(CGRect(x: 0, y: ya - 4, width: 14, height: 8)) { items.append(.tick(y: ya, alpha: alpha)) }
            if name.isEmpty { return false }      // a tick alone
            let yA = Y(Double(a)), yB = Y(Double(b))
            var cy = (yA + yB) / 2
            // a stretch taller than the screen: its word stays in view
            if yA - yB > VH * 0.5 { cy = clamp(clamp(cy, yB + 24, yA - 24), i.ruleTop, VH - i.ruleBottom) }
            if cy < hh + 6 || cy > VH - hh - 6 || cy < yB + 8 || cy > yA - 8 { return false }
            let isSel = selStretch.map { $0.a == a && $0.b == b } ?? false
            let on = (hovRule.map { $0.a == a && $0.b == b } ?? false) || isSel
            let font = scaled(Font(size: 12, weight: cur || on ? 600 : 500))
            let wdt = i.measure(name, font)
            if blocked(CGRect(x: 14, y: cy - hh, width: wdt + 12, height: 2 * hh), gboxes) { return false }
            if on { items.append(.pill(CGRect(x: 10, y: cy - hh - 3, width: wdt + 20, height: 2 * hh + 6), ink: isSel ? .sel : .halo, alpha: alpha)) }
            items.append(.label(Label(text: name, font: font, x: 20, y: cy + 0.5, ink: cur || on ? .ink : .ink3, alpha: alpha, halo: false)))
            if alpha > 0.5 {
                rules.append(Rule(rect: CGRect(x: 6, y: cy - hh - 5, width: wdt + 28, height: 2 * hh + 10), stretch: RoadmapPick.Stretch(kind: kind, a: a, b: b)))
            }
            return true
        }
        if aMo > 0.01 {
            // Far out the months get thin: then every second, third or sixth says its name, counted from this month so
            // that it always does, and the rest keep only their tick. A word carries its year when the year changes.
            let names = narrow ? Dates.monthsShort : Dates.months
            let per = 30.44 * z
            let k = [1, 2, 3, 6].first { Double($0) * per >= 34 } ?? 12
            let now = DayKey(ordinal: NOW)
            let at = now.year * 12 + now.month - 1
            var year = 0
            var month = DayKey(ordinal: Int(tBot.rounded(.down))).startOfMonth
            for _ in 0..<1200 {
                let t = month.ordinal
                if Double(t) > tTop { break }
                let next = month.addingMonths(1)
                let (y, m) = (month.year, month.month)
                let said = ((y * 12 + m - 1 - at) % k + k) % k == 0
                if said || per >= 6 {
                    let name = said ? names[m - 1] + (y != year ? " \(y)" : "") : ""
                    if rule(aMo, t, next.ordinal, name, t <= NOW && NOW < next.ordinal, .month) { year = y }
                }
                month = next
            }
        }
        if aWk > 0.01 {
            var d = i.weekOf(Int(tBot.rounded(.down)))
            while Double(d) < tTop {
                _ = rule(aWk, d, d + 7, Dates.shortRange(DayKey(ordinal: d), DayKey(ordinal: d + 6), thisYear: thisYear), d <= NOW && NOW < d + 7, .week)
                d += 7
            }
        }
        if aDy > 0.01 {
            var d = Int(tBot.rounded(.down))
            while Double(d) < tTop {
                let k = DayKey(ordinal: d)
                _ = rule(aDy, d, d + 1, d == NOW ? "Today" : "\(Dates.dayShort(k)) \(k.day)", d == NOW, .day)
                d += 1
            }
        }

        // ── the road behind you, and a stretch of it that is open or pointed at, darker
        func band(_ a0: Double, _ b0: Double, _ ink: Ink, _ alpha: Double = 1) {
            let a = max(a0, T0), b = min(b0, nowT)
            let y0 = max(Y(b), -8), y1 = min(Y(a), VH + 8)
            guard y1 - y0 > 0.5 else { return }
            var left: [CGPoint] = [], right: [CGPoint] = []
            var y = y0
            while true {
                let h = half(TY(y))
                left.append(CGPoint(x: X0 - h, y: y))
                right.append(CGPoint(x: X0 + h, y: y))
                if y >= y1 { break }
                y = min(y + 2, y1)
            }
            let end = a <= T0 && Y(T0) < VH + 8 ? CGPoint(x: X0, y: Y(T0)) : nil      // where it began: a round end
            items.append(.band(outline: left + right.reversed(), end: end, endRadius: half(T0), ink: ink, alpha: alpha))
        }
        if min(nowT, tTop + pad) > max(T0, tBot - pad) { band(max(T0, tBot - pad), min(nowT, tTop + pad), .past) }
        // a stretch that fills the view needs no tone: there is nothing to tell it from
        func cover(_ q: RoadmapPick.Stretch) -> Double {
            let ya = max(0, Y(min(Double(q.b), END))), yb = min(VH, Y(max(Double(q.a), T0)))
            return 1 - smooth(0.42, 0.78, max(0, yb - ya) / VH)
        }
        func tonePast(_ q: RoadmapPick.Stretch?, _ ink: Ink) {
            guard let q else { return }
            let a = max(Double(q.a), T0, tBot - pad), b = min(Double(q.b), nowT, tTop + pad), k = cover(q)
            if b > a && k > 0.01 { band(a, b, ink, k) }
        }
        let hovStretch = i.hover?.stretch
        let same = hovStretch != nil && selStretch != nil && hovStretch!.a == selStretch!.a && hovStretch!.b == selStretch!.b
        if !same { tonePast(hovStretch, .pastHov) }
        tonePast(selStretch, .pastOn)

        // ── ahead: a strand for each goal, side by side. Each leaves for its goal in turn, so the road narrows as it goes;
        //    the last goal is straight ahead. A goal pointed at or open keeps its whole way dark; the other strands step
        //    back. With no goal ahead, one line fades out.
        let topY = lastM.map { marks[$0].y + R } ?? Y(min(END, tTop + pad))
        func tone(_ m: M) -> Ink {
            if let focus { return m.g == focus ? .ink : m.g == point ? .dimHov : .dim }
            if let point { return m.g == point ? .ink : .dimHov }
            return .ink
        }
        let clip: Double? = front < .infinity ? Y(front) : nil
        func strand(_ m: M, _ ink: Ink) {
            if m.done || you.y < -40 || m.y > VH + 40 { return }
            let from = CGPoint(x: m.x0, y: you.y), to = CGPoint(x: m.x0, y: m.side != 0 ? m.y1 : m.y + R - 1)
            if m.side != 0 {
                let sd = Double(m.side)
                items.append(.branch(from: from, to: to, c1: CGPoint(x: m.x0, y: m.y1 - m.hh * 0.62), c2: CGPoint(x: m.x0 + sd * reach * 0.28, y: m.y),
                                     end: CGPoint(x: m.x - sd * R, y: m.y), width: SW + 0.6, ink: ink, clip: clip))
            } else {
                items.append(.line(from: from, to: to, width: SW + 0.6, ink: ink, clip: clip))
            }
        }
        func single(_ ya: Double, _ yb: Double, _ ink: Ink, _ wd: Double) {
            guard ya > yb else { return }
            items.append(.line(from: CGPoint(x: X0, y: ya), to: CGPoint(x: X0, y: yb), width: wd, ink: ink, clip: clip))
        }
        let fm = focus.flatMap { f in marks.first { $0.g == f && !$0.done } }
        if you.y > -200 && tBot - pad < END {
            if tree {
                for m in marks where !m.done && tone(m) != .ink { strand(m, tone(m)) }
                for m in marks where !m.done && tone(m) == .ink { strand(m, .ink) }
            } else {
                single(you.y, topY, focus != nil || point != nil ? .dimHov : .ink, ONE)
                if let pm = fm ?? point.flatMap({ p in marks.first { $0.g == p && !$0.done } }) { single(you.y, pm.y + R, .ink, ONE) }
            }
            if lastM == nil {
                // nothing ahead yet: past the last day it fades
                let f0 = Y(Double(W.last + 1)), f1 = Y(END)
                single(you.y, max(f1, -40), .ink, ONE)
                if f0 > -10 && f1 < VH + 10 {
                    items.append(.fade(CGRect(x: X0 - ONE / 2 - 2, y: f1 - 2, width: ONE + 4, height: f0 - f1 + 2), clear: f0, solid: f1, clip: clip))
                }
            }
            // now and then a glint runs from you up the strand of your next step's goal; after a step is done, a brighter one
            if let lit = i.lit {
                let lg = marks.first { $0.g == lit.goal && !$0.done }
                let lx = lg != nil && tree ? lg!.x0 : X0
                let stop = lg.map { $0.side != 0 ? $0.y1 : $0.y + R + 2 } ?? topY
                let len = you.y - stop, k = lit.k
                let lreach = min(len, 900), e = k * k * (3 - 2 * k), dash = lit.strong ? 96.0 : 70.0
                let s0 = 18 + e * max(0, lreach - 18 - dash * 0.4), s1 = min(len, s0 + dash)
                if s1 > s0 && !(focus != nil && (fm == nil || fm!.g != lit.goal)) {
                    let al = (lit.strong ? 0.85 : 0.55) * sin(Double.pi * min(1, k * 1.04))
                    items.append(.glint(x: lx, from: you.y - s0, to: you.y - s1, width: max(1.5, (tree ? SW : ONE) - 2.5), alpha: al, clip: clip))
                }
            }
        }

        // ── the goals: a ring ahead, a disc behind you
        func ringTone(_ m: M) -> Ink {
            let t: Ink = m.done ? (focus != nil && focus != m.g ? .dim : .ink) : tone(m)
            return t == .dim ? .tick : t
        }
        for m in marks where !(m.y < -30 || m.y > VH + 30 || m.a < 0.02) {
            let on = point == m.g || focus == m.g, c = CGPoint(x: m.x, y: m.y)
            if on { items.append(.disc(center: c, radius: R + 9, ink: focus == m.g ? .sel : .halo, alpha: m.a)) }      // under the ring, never over it
            if m.done {
                items.append(.disc(center: c, radius: R + 2.5, ink: .land, alpha: m.a))
                items.append(.disc(center: c, radius: R, ink: ringTone(m), alpha: m.a))
            } else {
                items.append(.ring(center: c, radius: R - 0.4, width: on ? 3 : 2.4, ink: ringTone(m), alpha: m.a))
            }
            if let lit = i.lit, lit.strong, lit.goal == m.g, lit.k > 0.62 {      // the light arrives: the goal answers
                let u = (lit.k - 0.62) / 0.38
                items.append(.circle(center: c, radius: R + 3 + 14 * u, width: 1.5, ink: .ink, alpha: 0.5 * (1 - u)))
            }
        }

        let subFont = scaled(Self.subFont)
        func words(_ m: M, _ on: Bool) {
            let stepBack = (focus != nil && focus != m.g && point != m.g) || (focus == nil && point != nil && point != m.g)
            items.append(.label(Label(text: m.text, font: nameFont, x: m.lx, y: m.ly + 0.5, right: m.lft,
                                      ink: stepBack ? .ink3 : m.done ? .ink2 : .ink, alpha: m.a)))
            guard on, !m.sub.isEmpty else { return }
            let under = Label(text: m.sub, font: subFont, x: m.lx, y: m.ly + 18.5 * ts, right: m.lft, ink: .ink3, alpha: m.a)
            if m.below {
                items.append(.label(under))
            } else {
                // beside the name, or under it when there is no room
                let sx = m.lx + m.nw + 10
                if sx + i.measure(m.sub, subFont) < EW - 8 {
                    items.append(.label(Label(text: m.sub, font: subFont, x: sx, y: m.ly + 1, ink: .ink3, alpha: m.a)))
                } else {
                    items.append(.label(under))
                }
            }
        }
        for m in marks where m.shown && !(point == m.g || focus == m.g) { words(m, false) }
        for (k, m) in marks.enumerated() where m.shown && (point == m.g || focus == m.g) && k != active { words(m, true) }
        if let active { words(marks[active], true) }

        // where it began
        let ys = Y(T0)
        if W.T0 < NOW - 1 && ys > -20 && ys < VH + 20 && ys - you.y > 30 {
            let r = CGRect(x: X0 + half(T0) + 3, y: ys - 10 * ts, width: 160, height: 20 * ts)
            if !blocked(r, gboxes) {
                items.append(.label(Label(text: "Start · " + Dates.short(DayKey(ordinal: W.T0)), font: scaled(Self.startFont), x: X0 + half(T0) + 12,
                                          y: ys + 0.5, ink: .ink3)))
            }
        }

        // ── what can be touched: a goal's ring, its name, and its branch
        var hiY = you.y
        for m in marks where !m.done && m.side != 0 { hiY = min(hiY, m.y1) }
        func along(_ m: M) -> [CGPoint] {
            var P: [CGPoint] = []
            if m.done || !tree { return P }
            if m.side != 0 {
                let c1y = m.y1 - m.hh * 0.62, c2x = m.x0 + Double(m.side) * reach * 0.28, x3 = m.x - Double(m.side) * R
                for k in 0...14 {
                    let u = Double(k) / 14, q = 1 - u
                    P.append(CGPoint(x: q * q * q * m.x0 + 3 * q * q * u * m.x0 + 3 * q * u * u * c2x + u * u * u * x3,
                                     y: q * q * q * m.y1 + 3 * q * q * u * c1y + 3 * q * u * u * m.y + u * u * u * m.y))
                }
            } else {
                var y = min(hiY, you.y - 20)
                while y > m.y {
                    P.append(CGPoint(x: m.x0, y: y))
                    y -= 7
                }
            }
            return P
        }

        self.items = items
        self.rules = rules
        self.marks = marks.map { m in
            Mark(goal: m.g, name: m.name, sub: m.sub, done: m.done, side: m.side, center: CGPoint(x: m.x, y: m.y), box: m.shown ? m.box : nil,
                 hidden: m.hid, points: along(m), alpha: m.a)
        }
        self.you = you
        let sa = TY(VH - 16)
        a = sa
        b = max(TY(16), sa + 1)
        x0 = X0
        sw = tree ? SW : ONE
    }

    // MARK: Touching

    /// How far around a thing a touch still reaches it: the web's, for a pointer; a finger gets more.
    struct Reach: Sendable {
        var ring = 17.0, box = CGSize(width: 4, height: 2), branch = 7.0, road = 18.0, roadPad = 6.0, height = 0.0

        static let pointer = Reach()
        /// Every target at least 44 points across.
        static let finger = Reach(ring: 22, box: CGSize(width: 4, height: 9), branch: 12, road: 22, roadPad: 8, height: 44)
    }

    /// What a point belongs to (the web's `pick`): a word of the ruler, a goal (its ring, its name or its branch), or a
    /// stretch of the road behind you (a day, or from far away a week). `grown`: the road has finished growing (until
    /// then only the road and the ruler answer). `now`: where you stand while you move.
    func pick(_ p: CGPoint, camera: RoadmapCamera, view: RoadmapView, width: Double, inset: Double = 0, grown: Bool = true, now: Double? = nil,
              reach: Reach = .pointer, weekOf: (Int) -> Int = { DayKey(ordinal: $0).startOfWeek.ordinal }) -> RoadmapPick? {
        let W = camera.world, z = view.z
        if p.x > width - inset { return nil }
        for r in rules {
            let grow = max(0, (reach.height - r.rect.height) / 2)
            if r.rect.insetBy(dx: 0, dy: -grow).contains(p) { return .stretch(r.stretch) }
        }
        if grown {
            for m in marks {
                if let box = m.box, !m.hidden {
                    let grow = max(reach.box.height, (reach.height - box.height) / 2)
                    if box.insetBy(dx: -reach.box.width, dy: -grow).contains(p) { return .goal(m.goal) }
                }
                if hypot(p.x - m.center.x, p.y - m.center.y) <= reach.ring { return .goal(m.goal) }
            }
            for m in marks where m.points.contains(where: { hypot(p.x - $0.x, p.y - $0.y) <= sw / 2 + reach.branch }) { return .goal(m.goal) }
        }
        let t = camera.t(atY: p.y, in: view)
        let onPath = t >= Double(W.T0) - 2 / z && t <= (now ?? W.nowT) && abs(p.x - x0) <= max(reach.road, Self.halfMax + reach.roadPad)
        if !onPath || t < Double(W.T0) { return nil }
        let n = Int(t.rounded(.down))
        if z < 8.5 {
            let m = weekOf(n)
            return .stretch(RoadmapPick.Stretch(kind: .week, a: m, b: m + 7))
        }
        return .stretch(.day(n))
    }

    // MARK: Helpers

    static func overlap(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.minX + b.width && b.minX < a.minX + a.width && a.minY < b.minY + b.height && b.minY < a.minY + a.height
    }

    /// Words cut to a width, with an ellipsis (`fit`); nothing when not even a letter fits.
    static func fit(_ text: String, _ width: Double, _ font: Font, _ measure: (String, Font) -> Double) -> String {
        if measure(text, font) <= width { return text }
        let chars = Array(text)
        func cut(_ n: Int) -> String {
            var s = chars[..<n]
            while let c = s.last, c.isWhitespace { s.removeLast() }
            return String(s) + "…"
        }
        var lo = 0, hi = chars.count
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if measure(cut(mid), font) <= width { lo = mid } else { hi = mid - 1 }
        }
        return lo > 0 ? cut(lo) : ""
    }
}
