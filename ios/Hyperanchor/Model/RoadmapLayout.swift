import CoreGraphics
import Foundation

/// Where everything on the Roadmap stands (src/components/roadmap/layout.ts). The road goes straight up from you: what is
/// ahead stands on it by its days, a goal at the end of a way of its own to the right; behind you, what got done. The map
/// is looked at from as near as the person likes: from afar (0) only the goals, nearer (1) every step and everything in the
/// way on a line of its own, close by (2) with what there is to know about each. Every thing has its place at those three,
/// and in between it goes in a straight line from one to the next: coming nearer is one smooth move.
///
/// Only numbers and words here, measured by the `Measure` handed in: the map draws them, and a test checks them against the
/// web's.
enum RoadmapLayout {
    private static func between(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, v)) }
    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    private static func round(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

    // MARK: The frame

    struct Frame: Sendable, Hashable {
        /// The map's width, and the height of the window's part that shows it.
        var W: Double
        var H: Double
        /// Narrow, as a phone is: no column of dates, a thumb's height for every line.
        var phone: Bool
        /// The margin at the sides; the dates' right edge; the middle of the road; the left edge of the steps' names, and
        /// of the goals'; the right margin.
        var M: Double
        var c1: Double
        var X: Double
        var step: Double
        var c2: Double
        var right: Double
        /// Where a goal's own way ends, just before its name.
        var end: Double
        /// The radius of the next step's ring, and of the arrow that is you.
        var ring: Double
        /// From one line of a wrapped name to the next, by its size.
        var lead: Double
        /// How narrow the road is: 1 as on a phone, 0 as where there is room, in between on the way from one to the other.
        var slim = 1.0
        /// A phone with one goal's route open (the app's own, the web has none): the road goes up the middle of the map, as
        /// a navigator shows a route, the days stand in a column left of it and the names right of it. `route`: how much of
        /// that it is by now (0 to 1), on the way there or back.
        var mid = false
        var route = 0.0
        /// How much more a route's road looks like one that goes off to the horizon: wide where you stand, narrow at its end.
        var deep = 0.0

        /// On the way to another window (`t`, 0 to 1): the road goes over sideways, and what stands beside it goes along. Laid
        /// out the new way from the start. (The web moves the whole map over, or fades it where the layout is another one.)
        func going(to b: Frame, _ t: Double) -> Frame {
            func beside(_ x: Double, _ y: Double) -> Double { mix(x - X, y - b.X, t) }
            var F = b
            F.X = mix(X, b.X, t)
            F.step = F.X + beside(step, b.step)
            F.c2 = F.X + beside(c2, b.c2)
            F.end = F.X + beside(end, b.end)
            if !b.phone || b.mid { F.c1 = F.X + b.c1 - b.X }
            F.ring = mix(ring, b.ring, t)
            F.slim = mix(slim, b.slim, t)
            F.route = mix(route, b.route, t)
            F.deep = mix(deep, b.deep, t)
            return F
        }
    }

    /// Narrower than this, the map is a phone's.
    static let narrow = 620.0

    /// `lead`: the system font stands taller in its lines than the web's (1.12).
    static func frame(_ W: Double, _ H: Double, lead: Double = 1.2, mid: Bool = false) -> Frame {
        if W < narrow {
            if mid {
                let M = 16.0, X = round(W / 2), gap = 30.0
                return Frame(W: W, H: H, phone: true, M: M, c1: X - gap, X: X, step: X + gap, c2: X + gap, right: W - M, end: X, ring: 17, lead: lead,
                             mid: true, route: 1)
            }
            let M = 20.0, X = 40.0, c2 = X + 54
            return Frame(W: W, H: H, phone: true, M: M, c1: 0, X: X, step: X + 30, c2: c2, right: W - M, end: c2 - 12, ring: 17, lead: lead)
        }
        // The dates, the way to a goal and its name stand in the middle of the map together.
        let t = between((W - narrow) / 420, 0, 1)
        let M = 28.0, gap = 34.0
        let dates = mix(88, 112, t), side = round(mix(92, 138, t)), names = mix(210, 290, t)
        let X = round(max(M + dates + gap, (W - dates - gap - side - names) / 2 + dates + gap))
        return Frame(W: W, H: H, phone: false, M: M, c1: X - gap, X: X, step: X + gap, c2: X + side, right: W - M, end: X + side - 16,
                     ring: round(mix(19, 21, t)), lead: lead, slim: 0)
    }

    /// Where a road's middle line ends for its round end to come as near to the name as every other one's.
    static func tip(_ end: Double, _ width: Double) -> Double { end + 3 - width / 2 }

    // MARK: The three distances

    /// Something at the three distances: from afar, nearer, close by.
    struct Three: Sendable, Hashable {
        var far: Double
        var near: Double
        var close: Double

        init(_ far: Double, _ near: Double, _ close: Double) {
            self.far = far
            self.near = near
            self.close = close
        }

        /// What it comes to in between.
        func at(_ z: Double) -> Double { z <= 1 ? mix(far, near, z) : mix(near, close, z - 1) }
        func mixed(_ b: Three, _ t: Double) -> Three { Three(mix(far, b.far, t), mix(near, b.near, t), mix(close, b.close, t)) }
        /// Counted from you up the road, what is behind you is less than 0 (and the other way round).
        func turned(_ back: Bool) -> Three { back ? Three(-far, -near, -close) : self }
        func same(_ b: Three) -> Bool { abs(far - b.far) < 0.5 && abs(near - b.near) < 0.5 && abs(close - b.close) < 0.5 }
    }

    /// As near as it goes.
    static let nearest = 2.0

    // MARK: What stands on the way

    /// Ahead: the next step (or a place for one), the steps after it, the ones Claude suggests, what is in the way, the
    /// goals. Behind you: what is done, what was left on its day (from afar all of it in one, `fold`), the goals reached.
    enum Kind: String, Sendable, Hashable { case next, step, idea, snag, goal, done, late, fold, won }

    struct Cast: Sendable, Hashable {
        var key: String
        var kind: Kind
        /// The goal it belongs to.
        var goal: String?
        /// How many days off it is placed (behind you: less than 0; nil: no date, after everything); and how many it is,
        /// when a step comes after the date of its goal and stands before it all the same.
        var days: Int?
        var real: Int?
        var title: String
        /// Its day in words ("": the line before it says so already).
        var date: String
        /// A goal on a phone's whole map: how far it is, at the end of its line, as on a road sign ("": it isn't said there).
        var far = ""
        /// What there is to know about it, thing by thing.
        var more: [String]
        /// Behind you: how many weeks before this one.
        var week: Int?
    }

    struct Placed: Sendable, Hashable, Identifiable {
        var cast: Cast
        /// Its name and the small lines under it, set in type.
        var name: RoadmapType.Setting
        var small: [String]
        /// How far its first line is from you: ahead of you, or behind.
        var at: Three
        /// How much room it takes over that line and under it, nearer and close by.
        var up: Double
        var down: Two
        /// A goal on the way to the open one, seen from afar: there is no room for its date (`bare`), or not even for its
        /// name (`aside`): it shows, with its road, once there is.
        var bare = false
        var aside = false

        var id: String { cast.key }
        var key: String { cast.key }
        var kind: Kind { cast.kind }
    }

    /// Something nearer, and close by.
    struct Two: Sendable, Hashable {
        var near: Double
        var close: Double

        subscript(level: Int) -> Double { level == 0 ? near : close }
    }

    struct Plan: Sendable, Hashable {
        var F: Frame
        var ahead: [Placed]
        var behind: [Placed]
        /// Which of those ahead is the next step.
        var next: Int
        /// Where you stand in the window when all of the way is looked at from afar.
        var you: Double
        /// How much of the map is over you, and under you; and how far the road behind you goes back (0: there is none yet).
        var over: Three
        var under: Three
        var back: Three
        /// From afar, the weeks behind you: how far from you this one is; and how many there are.
        var past: Double
        var weeks: Int
        /// What is done closes up behind you (`plan`).
        var snug = false
        /// On the way here from the plan before it (`blend`).
        var shift: Shift?
    }

    /// What a plan on its way from the one before it still has of that one, and what is new in it.
    struct Shift: Sendable, Hashable {
        /// What has left its line (done, moved, another goal's): how far from you it is (behind you: less than 0), and how
        /// much of it still shows.
        struct Gone: Sendable, Hashable {
            var x: Placed
            var up: Three
            var o: Double
        }

        var gone: [Gone]
        /// How much shows of what has just come.
        var fresh: [String: Double]
        /// You drive on, or back (`blend`): how far a step has come to being the next one (1: it is), or is still that.
        var turns: [String: Double] = [:]
    }

    /// From a week behind you to the one before it, seen from afar.
    static let week = 8.0
    /// The small lines: their size, and from one to the next.
    static let small = 13.0
    static let smallLead = 18.0

    // MARK: Sizes

    /// How big a name is.
    private static func size(_ F: Frame, _ kind: Kind) -> Double {
        switch kind {
        // (On a route the banner over the map says the next step in large.)
        case .next: F.mid ? 17 : 20
        case .goal: F.phone ? 17 : 16
        case .step, .snag, .idea: F.phone ? 15 : 14
        default: 14
        }
    }

    private static func weight(_ kind: Kind) -> Int {
        switch kind {
        case .next, .goal: 600
        case .step, .snag: 500
        default: 400
        }
    }

    /// How round the way to a goal turns: near you and at the far end, from afar; the same everywhere, nearer.
    private static func turns(_ F: Frame) -> (near: Double, far: Double, all: Double) { F.phone ? (36, 20, 32) : (84, 32, 58) }
    /// The same for the ways off the road behind you.
    private static func offs(_ F: Frame) -> Double { F.phone ? 20 : 26 }
    /// How far under its first line a text's last line is.
    private static func under(_ F: Frame, _ s: RoadmapType.Setting) -> Double { Double(s.lines.count - 1) * s.size * F.lead }
    /// What a phone says right under a goal's name: its date.
    private static func meta(_ F: Frame, _ kind: Kind) -> Double { F.phone && !F.mid && (kind == .goal || kind == .won) ? smallLead : 0 }

    /// Near is long, far is short, as a road looks from where you stand: this many days off, it is half way to the horizon.
    private static let half = 117.0
    /// How far up the map a day stands, 0 at today and nearing 1 at the horizon.
    static func reach(_ days: Int) -> Double { 1 - 1 / (1 + Double(max(0, days)) / half) }

    // MARK: The plan

    /// `ahead`: the nearest first; the next step is among them, and there is one. `behind`: the latest first. `lines`: what
    /// has a line of its own right behind you, seen from afar: the step done last (`last`), the ones left behind, goals
    /// reached since. `weeks`: how many weeks there are behind you (0: nothing is done yet). `snug`: what is done closes up
    /// behind you as you come nearer. (On the web it stays under the goals reached and the steps left behind, as from afar,
    /// also once those have gone to days of their own: right behind you the road is bare then.) `clear`: so much of the
    /// window's foot is taken by the tools: what was left behind, with a button at the end of its line, stands over them.
    /// `pill`: how wide that button is, with some air: a phone has it in place of the day, and the name ends before it.
    /// `open`: the goal that is open in the sheet, and how far down the window over it you stand then (told how far that has
    /// to be for a route to have every line in it): all of the way to it is in sight, if need be with the goals on that way
    /// closer together, without their dates, or not shown at all.
    /// `head`: so much of the window's top is taken by a banner: the farthest thing stands under it.
    static func plan(_ F: Frame, ahead: [Cast], behind: [Cast], lines: [RoadmapWorld.Behind], last: String?, weeks: Int,
                     snug: Bool = false, clear: Double = 0, pill: Double = 0, open: (key: String, you: (_ need: Double) -> Double)? = nil,
                     head: Double = 0, _ m: RoadmapType.Measure) -> Plan {
        let phone = F.phone, ring = F.ring, turn = turns(F), off = offs(F)
        let lone = behind.count { $0.kind == .late } == 1

        func set(_ c: Cast) -> Placed {
            let own = c.kind == .goal || c.kind == .won
            let left = own ? F.c2 : F.step
            let size = size(F, c.kind), weight = weight(c.kind)
            // A phone has the day at the end of the line (a route up the middle has a column for it).
            let day = own && phone && !F.mid && !c.far.isEmpty ? m(c.far, small, 400) + 14 : !phone || own || F.mid ? 0 : pill > 0 && (c.kind == .fold || (c.kind == .late && lone)) ? pill
                : c.date.isEmpty ? 0 : m(c.date, small, 400) + 14
            let room = min(F.right - left - day, c.kind == .next ? 480 : 400)
            let most = switch c.kind {
            case .next: phone ? 3 : 2
            case .goal, .step, .snag, .idea: 2
            default: 1
            }
            let name = RoadmapType.Setting(text: c.title, size: size, weight: weight,
                                           lines: RoadmapType.wrap(c.title, size: size, weight: weight, max: room, most: most, m))
            let lines = c.more.flatMap { RoadmapType.wrap($0, size: small, weight: 400, max: min(F.right - left, 380), most: 3, even: false, m) }
            let low = under(F, name) + meta(F, c.kind)
            let row = phone ? 24.0 : 20
            let (up, foot): (Double, Double) = switch c.kind {
            case .next: (ring + 14, ring + 15)
            case .goal: (row + 4, row + 2)
            case .done, .won: (row - 4, row - 4)
            default: (row, row)
            }
            // (The way to a goal turns off under its name, where no step's words may stand.)
            let side = F.mid ? 0 : c.kind == .goal ? turn.all + 14 : c.kind == .won ? off + 12 : 0
            return Placed(cast: c, name: name, small: lines, at: Three(0, 0, 0), up: up,
                          down: Two(near: max(foot + low, side),
                                    close: max(foot + low + (lines.isEmpty ? 0 : Double(lines.count) * smallLead + 6), side)))
        }

        let front = ahead.map(set), rear = behind.map(set)
        let next = front.firstIndex { $0.kind == .next } ?? 0
        /// How far up the road something is by its days (0 to 1). With no date, just after everything that has one.
        let dated = ahead.last { $0.days != nil }?.days
        func far(_ days: Int?) -> Double { days.map(reach) ?? dated.map { min(1, reach($0) + 0.08) } ?? 1 }

        // Nearer, and close by: a line for everything, one after another, further apart where more time lies between; and
        // never nearer to you than it was from further off (`before`).
        func pile(_ list: [Placed], ahead: Bool, level: Int, time: Double, before: [Double]? = nil) -> [Double] {
            var sum = ring + (ahead ? 13 : 12)
            var day = 0.0
            return list.indices.map { i in
                let x = list[i]
                // (Several left behind in one: gone by then, where the first of them is.)
                if x.kind == .fold { return max(round(sum + list[i + 1].up), before?[i + 1] ?? 0) }
                let now = ahead ? far(x.cast.days) : 0
                sum += max(0, now - day) * time + (ahead ? x.down[level] : x.up)
                day = max(day, now)
                sum = max(round(sum), round(before?[i] ?? 0))
                let y = sum
                sum += ahead ? x.up : x.down[level]
                return y
            }
        }
        func long(_ list: [Double]) -> Double { list.last ?? 0 }
        let bare1 = long(pile(front, ahead: true, level: 0, time: 0)), bare2 = long(pile(front, ahead: true, level: 1, time: 0))

        // From afar. The next step stands right over you, the goals by their dates, as far apart as the window allows.
        let nextUp = 2 * ring + 28 + under(F, front[next].name)
        var signs = front.indices.filter { front[$0].kind == .goal }

        // Behind you, line after line; then week by week.
        var v = ring + (phone ? 8 : 10)
        func lineOf(_ h: Double) -> Double {
            v += h
            return round(v - h / 2)
        }
        let (doneH, leftH, wonH): (Double, Double, Double) = phone ? (36, 48, 58) : (32, 34, 32)
        var yLast = 0.0, yLeft = 0.0
        var wons: [Double] = []
        for x in lines {
            switch x {
            case .last: yLast = lineOf(doneH)
            case .left: yLeft = lineOf(leftH)
            case .won:
                wons.append(lineOf(wonH))
                v += off + 8 - wonH / 2
            }
        }
        let past = round(v + (lines.isEmpty ? 14 : 20))
        let later = wons.count
        // (The other goals reached stand by their weeks, as near to them as the lines allow.)
        for x in rear.filter({ $0.kind == .won }).dropFirst(later) {
            wons.append(max(past + Double(x.cast.week ?? 0) * week, wons.count > later ? wons[wons.count - 1] + wonH : 0))
        }
        var w = 0
        let rear0 = rear.map { x -> Double in
            switch x.kind {
            case .won:
                w += 1
                return wons[w - 1]
            case .late, .fold: return yLeft
            default: return x.key == last ? yLast : past + Double(x.cast.week ?? 0) * week
            }
        }
        let back0 = max(0, yLast, yLeft, weeks > 0 ? past + Double(weeks - 1) * week : 0, wons.last.map { $0 + off + 2 } ?? 0)
        let tail = max(back0, (wons.last ?? 0) + 14) + (phone ? 28 : 30)

        let H = open == nil ? max(F.H, phone ? 460 : 500) : F.H
        let lastUp = front.last?.up ?? 0
        /// How far down the window you have to stand for a route to have every line in it, name by name.
        let need = head + 8 + lastUp + bare1
        var you = round(open?.you(need) ?? between(H - min(tail, phone ? 150 : 210), H * 0.6, H * (phone ? 0.72 : 0.8)))
        // (Under a route's banner the goal stands a little nearer to it than under the app's bar, the banner is the heavier; and
        // nearer still where there is no room to spare.)
        let top = (F.mid ? between(8 + you - need, 8, 18) : phone ? 34.0 : 58) + head
        if clear > 0, yLeft > 0, you + yLeft > H - clear { you = max(round(H * 0.5), min(you, round(H - clear - yLeft))) }
        // (A route has the room of its goal's line over that line from afar as well: nearer, it is the same window.)
        let room = you - top - nextUp - (F.mid ? lastUp : 0)
        var own = open.flatMap { open in signs.firstIndex { front[$0].key == open.key } }
        /// How much closer together the goals on the way to the open one stand (1: name by name).
        var tight = 0.0
        /// How far over the next step every goal stands: by its time (`up`), and never nearer to the one before than its
        /// name needs (`air`).
        func spread(_ air: Double, _ up: Double) -> [Double] {
            var y = 0.0
            return signs.indices.map { i in
                let x = front[signs[i]]
                let clear = i > 0
                    ? mix(34, phone ? 58 : 62, air) * (x.cast.days == nil && front[signs[i - 1]].cast.days != nil ? 1.4 : 1)
                    : ring + 10 + mix(turn.far, turn.near, air)
                y = max(y + clear + under(F, x.name) + meta(F, .goal) * (own.map { i < $0 } == true ? 1 - tight : 1), far(x.cast.days) * up)
                return y
            }
        }
        /// The largest share (0 to 1) that still fits.
        func most(_ ok: (Double) -> Bool) -> Double {
            if ok(1) { return 1 }
            var a = 0.0, b = 1.0
            for _ in 0..<8 {
                let t = (a + b) / 2
                if ok(t) { a = t } else { b = t }
            }
            return a
        }
        // (All of the goals are in the window; when there are too many of them, at least the open one.)
        let whole = (spread(0, 0).last ?? 0) <= room
        func fits(_ list: [Double]) -> Bool { (own.flatMap { whole ? nil : list[$0] } ?? list.last ?? 0) <= room }
        var aside: [Int] = []
        if let i = own, !fits(spread(0, 0)) {
            tight = 1 - most {
                tight = 1 - $0
                return fits(spread(0, 0))
            }
            if i > 0, !fits(spread(0, 0)) {
                (aside, tight, own) = (Array(signs[..<i]), 0, 0)
                signs.removeFirst(i)
            }
        }
        let air = most { fits(spread($0, 0)) }
        let time = most { fits(spread(air, room * 1.5 * $0)) }
        let ups = spread(air, room * 1.5 * time).map { round(nextUp + $0) }
        let top0 = ups.last ?? nextUp

        var front0 = front.indices.map { $0 == next ? nextUp : 0 }
        for (i, k) in signs.enumerated() { front0[k] = ups[i] }
        // What stands between two of those is close together, by its days, yet each for itself while there is room.
        let fixed = [-1] + front.indices.filter { $0 == next || signs.contains($0) } + [front.count]
        for j in 1..<fixed.count {
            let a = fixed[j - 1], b = fixed[j], n = b - a - 1
            guard n > 0 else { continue }
            let ya = a < 0 ? 0 : front0[a], yb = b < front.count ? front0[b] : top0 + 40
            let lo = ya + (a < 0 || a == next ? ring + 9 : 9)
            let hi = max(lo, yb - (b == next ? ring + 9 : min(turnUp(F, 0, (yb - nextUp) / max(1, top0 - nextUp)) + 8, (yb - ya) * 0.55)))
            let step = min(8, (hi - lo) / Double(max(1, n - 1)))
            let da = a < 0 ? 0 : far(front[a].cast.days), db = b < front.count ? far(front[b].cast.days) : 1
            var y = lo - step
            for i in 1...n {
                let want = lo + between((far(front[a + i].cast.days) - da) / (db - da == 0 ? 1 : db - da), 0, 1) * (hi - lo)
                y = between(want, y + step, hi - Double(n - i) * step)
                front0[a + i] = y
            }
        }

        // Coming nearer always takes the things ahead further apart, also when there are only a few of them.
        let least = phone ? 130.0 : 170
        let farthest = far(front.last?.cast.days ?? 0)
        let share = farthest == 0 ? 1 : farthest
        // A route is all in the window from here, every step with its line, as long as there is room for them: you at its
        // foot, its goal at its top. (With more steps than that it goes on under the banner.)
        let near = pile(front, ahead: true, level: 0,
                        time: F.mid ? max(0, (you - top - lastUp - bare1) / share) : max(least, (top0 * 1.6 - bare1) / share), before: front0)
        let close = pile(front, ahead: true, level: 1, time: max(least * 1.2, (max(long(near) * 1.15, top0 * 2) - bare2) / share), before: near)
        // (From afar what is done doesn't show, but for the step done last: it has no place to keep.)
        let kept = snug ? rear.indices.map { rear[$0].kind == .done && rear[$0].key != last ? 0 : rear0[$0] } : rear0
        let near2 = pile(rear, ahead: false, level: 0, time: 0, before: kept)
        let far2 = snug ? zip(rear0, near2).map(min) : rear0
        let close2 = pile(rear, ahead: false, level: 1, time: 0, before: near2)
        let over0 = max(you, top0 + top)
        let over1 = max(over0, long(near) + lastUp + top)
        let under0 = max(H - you, tail)
        func end(_ list: [Double], _ level: Int) -> Double { rear.last.map { long(list) + $0.down[level] + 40 } ?? 0 }
        // (A route ends right under the first thing done for it: its weeks from afar need no room here.)
        let under1 = max(F.mid ? H - you : under0, end(near2, 0))
        func back(_ list: [Double]) -> Double { rear.last.map { long(list) + ($0.kind == .won ? off + 2 : 0) } ?? back0 }
        func placed(_ list: [Placed], _ a: [Double], _ b: [Double], _ c: [Double]) -> [Placed] {
            list.indices.map { i in
                var x = list[i]
                x.at = Three(round(a[i]), b[i], c[i])
                return x
            }
        }
        var way = placed(front, front0, near, close)
        if let own, tight > 0.28 { for i in signs[..<own] { way[i].bare = true } }
        for i in aside { way[i].aside = true }
        return Plan(F: F, ahead: way, behind: placed(rear, far2, near2, close2), next: next, you: you,
                    over: Three(over0, over1, max(over1, long(close) + lastUp + top)),
                    under: Three(under0, under1, max(under1, end(close2, 1))),
                    back: Three(back0, back(near2), back(close2)), past: past, weeks: weeks, snug: snug)
    }

    /// How round a way turns, seen from so near, that far up the road (0 to 1).
    private static func turnUp(_ F: Frame, _ z: Double, _ deep: Double) -> Double {
        let turn = turns(F)
        return mix(mix(turn.near, turn.far, between(deep, 0, 1)), turn.all, min(1, z))
    }

    // MARK: From one plan to the next

    /// Whether two plans have the same things in the same places.
    static func sameWay(_ a: Plan, _ b: Plan) -> Bool {
        func same(_ p: [Placed], _ q: [Placed]) -> Bool {
            p.count == q.count && zip(p, q).allSatisfy { $0.key == $1.key && $0.kind == $1.kind && $0.aside == $1.aside && $0.at.same($1.at) }
        }
        return same(a.ahead, b.ahead) && same(a.behind, b.behind)
    }

    /// Between two plans (`t`, 0 to 1): a step was done or moved, a goal opened. What stands in both goes from its old place
    /// to its new one; what is new comes up in its place; what has left, or has become something else (the next step done,
    /// the one after it the next), goes softly. The distance it is looked at from may change meanwhile.
    /// `going`, `coming`: how much shows of what leaves and of what is new, where that has a time of its own. `drives`: the
    /// next step is done, and you go on up the road, looked at from so near: it passes under you and comes out behind you,
    /// done, while the one after it comes down the road and is the next one; opened again, all of it goes back. `turns`:
    /// another goal's way is looked at; the ring over you stays, and what stands beside it is that way's next step.
    static func blend(_ from: Plan, _ to: Plan, _ t: Double, going: Double? = nil, coming: Double? = nil, drives: Double? = nil, turns same: Bool = false) -> Plan {
        if t >= 1 { return to }
        // What goes is gone before what comes is all there: the two never read as one.
        let going = going ?? between(1 - t / 0.5, 0, 1), coming = coming ?? between((t - 0.3) / 0.6, 0, 1)
        var was: [String: Shift.Gone] = [:]
        var order: [String] = []
        func note(_ list: [Placed], back: Bool) {
            for x in list {
                was[x.key] = Shift.Gone(x: x, up: x.at.turned(back), o: from.shift?.fresh[x.key] ?? 1)
                order.append(x.key)
            }
        }
        note(from.ahead, back: false)
        note(from.behind, back: true)
        var fresh: [String: Double] = [:]
        var now: [String: Three] = [:]
        var turns: [String: Double] = [:]
        let ring = same ? from.ahead.first { $0.kind == .next } : nil
        /// The next step gets done, or is opened again; a step gets to be the next one, or is one of those after it again.
        func passes(_ a: Placed, _ b: Placed) -> Bool { a.kind == .next && b.kind == .done || a.kind == .done && b.kind == .next }
        func nears(_ a: Placed, _ b: Placed) -> Bool { a.kind == .step && b.kind == .next || a.kind == .next && b.kind == .step }
        func placed(_ list: [Placed], back: Bool) -> [Placed] {
            list.map { x in
                if let ring, x.kind == .next, x.key != ring.key {
                    var moved = x
                    moved.at = ring.at.mixed(x.at, t)
                    return moved
                }
                if let drives, let old = was[x.key], passes(old.x, x) || nears(old.x, x) {
                    var moved = x
                    let up = old.up.mixed(x.at.turned(back), t)
                    moved.at = up.turned(back)
                    if passes(old.x, x) {
                        // (Until it has passed under you it is what it was.)
                        fresh[x.key] = (up.at(drives) > 0) == (x.kind == .next) ? 1 : 0
                        now[x.key] = x.at.turned(back)
                    } else {
                        turns[x.key] = x.kind == .next ? t : 1 - t
                        was[x.key] = nil
                    }
                    return moved
                }
                // (There is no room for it any more, or there is again: it goes, or comes up, in its place.)
                guard let old = was[x.key], old.x.kind == x.kind, old.x.aside == x.aside else {
                    fresh[x.key] = coming
                    now[x.key] = x.at.turned(back)
                    return x
                }
                was[x.key] = nil
                if old.o < 1 { fresh[x.key] = max(old.o, coming) }
                var moved = x
                moved.at = old.up.mixed(x.at.turned(back), t).turned(back)
                return moved
            }
        }
        var out = to
        out.ahead = placed(to.ahead, back: false)
        out.behind = placed(to.behind, back: true)
        // (The next step done passes you by. Anything else would cross the lines between: it only goes from where it was.)
        let kept = ring.map { ring in to.ahead.contains { $0.kind == .next && $0.key != ring.key } } ?? false
        var gone = order.compactMap { key -> Shift.Gone? in
            guard var g = was[key], !(kept && g.x.kind == .next) else { return nil }
            if g.x.kind == .next || drives != nil && g.x.kind == .done, let there = now[key] {
                g.up = g.up.mixed(there, t)
                if let drives {
                    g.o = (g.up.at(drives) > 0) == (g.x.kind == .next) ? 1 : 0
                    return g
                }
            }
            g.o *= going
            return g
        }
        for var g in from.shift?.gone ?? [] {
            g.o *= going
            gone.append(g)
        }
        out.over = from.over.mixed(to.over, t)
        out.under = from.under.mixed(to.under, t)
        out.back = from.back.mixed(to.back, t)
        out.past = mix(from.past, to.past, t)
        out.shift = Shift(gone: gone.filter { $0.o > 0.02 }, fresh: fresh, turns: turns)
        return out
    }

    // MARK: Looking at it

    /// The way as it is looked at from one distance (the web's `View`): the height of everything on the map.
    struct Look: Sendable, Hashable {
        var F: Frame
        var z: Double
        var height: Double
        /// The arrow that is you; the next step's ring; everything ahead, and behind.
        var you: Double
        var next: Double
        var ahead: [Double]
        var behind: [Double]
        /// Where the road behind you begins.
        var back: Double
        var off: Double
        /// Where the road steps aside (a route up the middle, round what is in its way).
        var bends: [Bend] = []
        /// The road draws itself from you on: so far from you it is there by now.
        var grown = Double.infinity
        fileprivate var top: Double
        fileprivate var wide: Double
        fileprivate var thin: Double

        private func deep(_ y: Double) -> Double { between((next - y) / (next - top), 0, 1) }
        /// How wide the road is at a height, ahead of you and behind.
        func road(_ y: Double) -> Double { mix(wide, thin, deep(y)) }
        func gone(_ y: Double) -> Double { mix(wide, thin, between((y - you) / mix(420, 1200, min(1, z)), 0, 1)) }
        /// How round the way to a goal at that height turns.
        func turn(_ y: Double) -> Double { max(8, min(turnUp(F, z, deep(y)), next - y - F.ring - 5, tip(F.end, road(y)) - F.X)) }
        /// How far to the side the road's middle runs at a height (less than 0: to the left). It swings out and back in one
        /// soft wave, a stone at its widest; past two of them close to one another it stays out all the while.
        func aside(_ y: Double) -> Double {
            -Bend.most * (1 - bends.reduce(1) { rest, b in
                let u = 1 - abs(y - b.y) / b.reach
                return u <= 0 ? rest : rest * (1 - b.by / Bend.most * (1 - cos(.pi * u)) / 2)
            })
        }
    }

    /// The road steps aside for something in its way, as a path goes round a stone: at that height, so far, and straight
    /// again so far over and under it.
    struct Bend: Sendable, Hashable {
        var y: Double
        var by: Double
        var reach: Double

        /// Looked at from near, where there is room for it.
        static let reach = 56.0
        static let most = 17.0

        /// `size`: how much of the stone shows (0 to 1); `room`: how far the road has nothing else standing on it there. With
        /// less room it goes less far aside, so that it never turns sharply.
        init?(y: Double, size: Double, room: Double) {
            let reach = min(Self.reach * (0.4 + 0.6 * size), room)
            guard size > 0.02, reach > 4 else { return nil }
            (self.y, self.reach) = (y, reach)
            by = min(Self.most * size, reach * 0.41)
        }
    }

    /// How high the map is from there, and where you stand on it.
    static func height(_ p: Plan, _ z: Double) -> Double { p.over.at(z) + p.under.at(z) }
    static func you(_ p: Plan, _ z: Double) -> Double { p.over.at(z) }

    /// `still`: nothing moves, so every line stands on a whole point.
    static func look(_ p: Plan, _ z: Double, still: Bool = false) -> Look {
        let F = p.F, n = min(1, z)
        func px(_ y: Double) -> Double { still ? round(y) : y }
        let you = px(you(p, z))
        let ahead = p.ahead.map { px(you - $0.at.at(z)) }
        let next = ahead[p.next]
        // (With nothing after the next step the road narrows all the way up the map.)
        let top = min(next - 1, p.next < ahead.count - 1 ? ahead[ahead.count - 1] : 0)
        return Look(F: F, z: z, height: height(p, z), you: you, next: next, ahead: ahead, behind: p.behind.map { px(you + $0.at.at(z)) },
                    back: you + p.back.at(z), off: offs(F), top: top, wide: mix(mix(16, 12, F.slim), 19, F.deep),
                    thin: mix(mix(mix(6, 11, n), mix(5, 9, n), F.slim), 6, F.deep))
    }

    // MARK: What shows

    /// How much of a thing shows: its sign on the road (its size, 0 to 1), its words, and the small lines under them. At rest
    /// words are there or they aren't; `some`: a little of them would show in motion, so they go softly.
    struct Seen: Sendable, Hashable {
        var dot = 1.0
        var words: Double
        var small = 0.0
        /// Its day (a phone has a goal's under its name).
        var date = 1.0
        var some = false

        /// Its words only go from here on, no more of them than a moment ago (`was`); its sign on the road shows as it does.
        mutating func hush(after was: Seen?) {
            words = min(words, was?.words ?? 0)
            small = min(small, was?.small ?? 0)
            some = words > 0
        }
    }

    /// The radius of a step's ring, and of the sign of something in the way.
    static let dot = 9.0

    /// Those that always have their words.
    private static func isLoud(_ kind: Kind) -> Bool { kind == .next || kind == .goal || kind == .won || kind == .fold }

    /// What shows from there. A sign on the road grows as you come nearer; its words come up once nothing is in their way.
    /// `lit`: the steps on the way to this goal (the open one) show from afar too; `last`: the step done last has its words
    /// anyway; `still`: nothing moves, so words are there or they aren't.
    static func seen(_ p: Plan, _ v: Look, lit: String? = nil, last: String? = nil, still: Bool = false) -> (ahead: [Seen], behind: [Seen]) {
        let z = v.z
        let late = p.behind.count { $0.kind == .late }
        func loud(_ x: Placed) -> Bool { (isLoud(x.kind) && !x.aside) || x.key == last || (x.kind == .late && late == 1) }
        let folded = 1 - between(z / 0.4, 0, 1)

        struct On {
            var x: Placed?
            var y: Double
            var up: Double
            var down: Double
            var says: Bool
            var out: Seen
        }
        func make(_ x: Placed, _ y: Double) -> On {
            let gone = x.kind == .fold
            return On(x: x, y: y, up: x.up, down: mix(x.down.near, x.down.close, between(z - 1, 0, 1)), says: !gone || folded > 0.05,
                      out: Seen(words: gone ? folded : loud(x) ? 1 : 0))
        }
        // Those ahead, you, and those behind: `all` by height, each with where it came from.
        var ons = p.ahead.indices.map { make(p.ahead[$0], v.ahead[$0]) }
        ons.append(On(x: nil, y: v.you, up: p.F.ring + 10, down: p.F.ring + 10, says: true, out: Seen(words: 1)))
        ons += p.behind.indices.map { make(p.behind[$0], v.behind[$0]) }
        let all = ons.indices.stableSorted { ons[$0].y - ons[$1].y }

        let grown = between(z / 0.9, 0, 1), size = grown * grown * (3 - 2 * grown)
        let near = between((z - 1) / 0.3, 0, 1)
        func shows(_ share: Double) -> Double { still ? (share > 0.5 ? 1 : 0) : between(share, 0, 1) }
        let says = all.filter { ons[$0].says }
        var nth = [Int](repeating: -1, count: ons.count)
        for (i, k) in says.enumerated() { nth[k] = i }
        for (i, k) in all.enumerated() {
            guard let x = ons[k].x else { continue }
            let o = ons[k]
            if !isLoud(x.kind) {
                let beside = min(o.y - (i > 0 ? ons[all[i - 1]].y : -1e4), (i + 1 < all.count ? ons[all[i + 1]].y : 1e6) - o.y)
                let mine = lit != nil && x.cast.goal == lit
                let want = x.key == last || (x.kind == .late && late == 1) ? 1 : max(size, mine && x.kind != .done && x.kind != .late ? 0.36 : 0)
                // (Closed up, the one left behind keeps its ring as it goes by what is done, to its own day.)
                ons[k].out.dot = x.kind == .late && (late > 1 || p.snug) ? want : min(want, max(0, (beside - 3) / (2 * dot - 3)))
            }
            if x.bare { ons[k].out.date = shows((z - 0.15) / 0.3) }
            guard o.says else { continue }
            let at = nth[k]
            let a = at > 0 ? ons[says[at - 1]] : nil, b = at + 1 < says.count ? ons[says[at + 1]] : nil
            if !loud(x) {
                let share = min(a.map { (o.y - $0.y) / ($0.down + o.up) } ?? 9, b.map { ($0.y - o.y) / (o.down + $0.up) } ?? 9)
                let much = ((share - 0.66) / 0.26) * between(z / 0.3, 0, 1)
                ons[k].out.words = shows(much)
                ons[k].out.some = much > 0.03
                if x.aside { ons[k].out.dot = ons[k].out.words }
            }
            // (The small lines, once there is room for them over the next name.)
            if !x.small.isEmpty, near > 0 {
                let need = under(p.F, x.name) + meta(p.F, x.kind) + Double(x.small.count) * smallLead + 14
                let room = (b.map { $0.y - min($0.up, p.F.phone ? 20 : 16) } ?? 1e6) - o.y
                ons[k].out.small = shows(((room - need + 8) / 16) * near) * min(1, ons[k].out.words)
            }
        }
        let n = p.ahead.count
        return (ons[..<n].map(\.out), ons[(n + 1)...].map(\.out))
    }

    // MARK: Places on it

    /// A place on the way that is the same one from every distance: between two things ahead (after `i` of them, that share
    /// of the way to the next one), past the last of them (so many points), or that share of the way behind you.
    enum Spot: Sendable, Hashable {
        case ahead(i: Int, f: Double)
        case behind(Double)
    }

    static func spot(_ p: Plan, _ z: Double, _ y: Double) -> Spot {
        let u = you(p, z) - y
        if u < 0 { return .behind(-u / p.under.at(z)) }
        let ups = p.ahead.map { $0.at.at(z) }
        guard let i = ups.firstIndex(where: { $0 > u }) else { return .ahead(i: ups.count, f: u - (ups.last ?? 0)) }
        let from = i > 0 ? ups[i - 1] : 0
        return .ahead(i: i, f: (u - from) / (ups[i] - from))
    }

    static func height(_ p: Plan, _ z: Double, of s: Spot) -> Double {
        let you = you(p, z)
        func up(_ i: Int) -> Double { i > 0 ? p.ahead[min(i, p.ahead.count) - 1].at.at(z) : 0 }
        switch s {
        case .behind(let f): return you + f * p.under.at(z)
        case .ahead(let i, let f): return i >= p.ahead.count ? you - up(p.ahead.count) - f : you - mix(up(i), up(i + 1), f)
        }
    }

    /// How near to come for the way to one of the things ahead to fit in `room` points over you (0 to 1).
    static func fitting(_ p: Plan, _ i: Int, room: Double) -> Double {
        let a = p.ahead[i].at.far, b = p.ahead[i].at.near
        return b <= a ? 1 : between((room - a) / (b - a), 0, 1)
    }

    /// All of the way to one of the goals ahead in the window, `foot` points of it covered from below: how near that is, and
    /// how far down the window you stand.
    static func framing(_ p: Plan, _ key: String, foot: Double) -> (i: Int, z: Double, down: Double)? {
        guard let i = p.ahead.firstIndex(where: { $0.key == key }) else { return nil }
        let down = min(p.you, p.F.H - foot - p.F.ring - 28)
        return (i, fitting(p, i, room: down - (p.F.phone ? 30 : 48)), down)
    }
}
