import Foundation

/// A view of the road: how many points a day takes (`z`) and the moment in the middle of the map, counted in days before
/// the start, upward (`cy`). The web's `View`.
struct RoadmapView: Equatable, Sendable {
    var z: Double
    var cy: Double
}

/// Where a moment stands on the map for a view, and the views the map moves between (src/components/roadmap/engine.ts:
/// `ys`, `ty`, `put`, `aim`, `frame`, `zMin`, `hold`, `preset`, `step`, `today`, `zoomAt`, `zoomBy`, `reveal`, `fly`).
struct RoadmapCamera {
    /// As close as it goes, in points a day; the week's and the month's views (`ZMAX`, `Z_WEEK`, `Z_MONTH`).
    static let zMax = 230.0, zWeek = 144.0, zMonth = 26.0

    /// How much time the map shows at once: about a week, a month or a year to a screen (`Scale`).
    enum Scale: String, CaseIterable, Sendable {
        case week, month, year

        /// The scale a zoom is nearest to (`scaleOf`).
        static func of(_ z: Double) -> Scale { z >= 60 ? .week : z >= 9 ? .month : .year }
    }

    let world: RoadmapWorld
    /// The map's height.
    let vh: Double
    /// How far down the next step and its pill reach, with a margin: the road's far end stays clear of them (`topClear`).
    var top = 178.0

    private var T0: Double { Double(world.T0) }
    private var END: Double { Double(world.END) }

    // MARK: Moments and heights

    func y(_ t: Double, in v: RoadmapView) -> Double {
        vh / 2 + (T0 - world.stretch(t, world.warp(v.z)) - v.cy) * v.z
    }

    func t(atY y: Double, in v: RoadmapView) -> Double {
        world.unstretch(T0 - v.cy - (y - vh / 2) / v.z, world.warp(v.z))
    }

    /// A moment at a height of the map, at a zoom.
    func put(_ t: Double, atY y: Double, z: Double) -> RoadmapView {
        hold(RoadmapView(z: z, cy: T0 - world.stretch(t, world.warp(z)) - (y - vh / 2) / z))
    }

    /// A moment at a zoom. `ahead`: you stand low on the map and the path runs on from you.
    func aim(_ t: Double, z: Double, ahead: Bool) -> RoadmapView {
        put(RoadmapWorld.clamp(t, T0, END), atY: vh * (ahead ? 0.66 : 0.5), z: z)
    }

    enum Frame: Sendable { case week, month, year, all }

    func frame(_ f: Frame) -> RoadmapView {
        switch f {
        case .week: return aim(world.nowT, z: Self.zWeek, ahead: true)
        case .month: return aim(world.nowT, z: Self.zMonth, ahead: true)
        case .all: return put(T0, atY: vh - 62, z: max(0.2, (vh - 62 - top) / max(1, Double(world.last - world.T0))))
        case .year:
            // The goals ahead, and the last months behind you. Goals far ahead pull the view back (down to about three
            // years on a screen), so the first look shows all of them; the ruler then names fewer months.
            let below = min(250, Double(RoadmapWorld.jsRound(vh * 0.3)))
            return put(world.nowT, atY: vh - below, z: RoadmapWorld.clamp((vh - below - top) / max(1, Double(world.last) - world.nowT), 0.45, 4.4))
        }
    }

    func frame(_ s: Scale) -> RoadmapView {
        switch s {
        case .week: frame(Frame.week)
        case .month: frame(Frame.month)
        case .year: frame(Frame.year)
        }
    }

    /// As far as zooming out goes: about the whole path.
    var zMin: Double { min(1.6, max(0.2, (vh - 62 - top) / max(1, Double(world.last - world.T0)))) }

    /// The path never leaves the view altogether.
    func hold(_ v: RoadmapView) -> RoadmapView {
        let m = vh * 0.42 / v.z
        return RoadmapView(z: v.z, cy: RoadmapWorld.clamp(v.cy, -(END - T0) - m, m))
    }

    /// Where you stand on the map, when it shows you. `now`: where you stand while you move.
    func seesNow(_ v: RoadmapView, now: Double? = nil) -> Double? {
        let y = y(now ?? world.nowT, in: v)
        return y > 30 && y < vh - 30 ? y : nil
    }

    /// The moment the view is about: you, when you are in it.
    func focus(_ v: RoadmapView, now: Double? = nil) -> Double {
        seesNow(v, now: now) != nil ? world.nowT : RoadmapWorld.clamp(t(atY: vh / 2, in: v), T0, END)
    }

    // MARK: Moving

    /// The page picked a scale: the map goes there, around you when you are in view.
    func preset(_ s: Scale, from v: RoadmapView, now: Double? = nil) -> RoadmapView {
        if s == .year { return frame(Frame.year) }
        let t = focus(v, now: now)
        return aim(t, z: s == .week ? Self.zWeek : Self.zMonth, ahead: t == world.nowT)
    }

    /// Earlier or later, by a step that suits the scale: a day, a week, a month or a season.
    func step(_ dir: Int, from v: RoadmapView) -> RoadmapView {
        let z = v.z, t = RoadmapWorld.clamp(t(atY: vh / 2, in: v), T0, END)
        let by: Double = z >= 300 ? 1 : z >= 60 ? 7 : z >= 9 ? 30 : 91
        return aim(RoadmapWorld.clamp(t + Double(dir) * by, T0, END), z: z, ahead: false)
    }

    /// Back to where you stand, at the scale you are at.
    func today(from v: RoadmapView) -> RoadmapView { frame(Scale.of(v.z)) }

    /// Closer or further: the moment at a height stays there (`zoomAt`).
    func zoom(to z: Double, atY y: Double, from v: RoadmapView) -> RoadmapView {
        put(t(atY: y, in: v), atY: y, z: RoadmapWorld.clamp(z, zMin, Self.zMax))
    }

    /// Closer or further by a factor, around you when you are in view; out as far as it goes, the whole path (`zoomBy`).
    func zoom(by f: Double, from v: RoadmapView, now: Double? = nil) -> RoadmapView {
        let z = v.z * f
        if f < 1 && z <= zMin * 1.02 { return frame(.all) }
        return zoom(to: z, atY: seesNow(v, now: now) ?? vh / 2, from: v)
    }

    /// The panel lies over the empty side of the map, so the road stays where it is: only when what was opened is out of
    /// sight does the map move, at the same zoom, as far as it takes to see it. `top` and `bottom`: what is in sight.
    func reveal(_ pick: RoadmapPick, from v: RoadmapView, top: Double, bottom: Double) -> RoadmapView? {
        var a: Double, b: Double
        switch pick {
        case .goal(let id):
            guard let tip = world.strands.first(where: { $0.goal == id })?.tip ?? world.reached.first(where: { $0.goal == id })?.tip else { return nil }
            a = tip
            b = tip
        case .stretch(let s):
            a = max(Double(s.a), T0)
            b = min(Double(s.b), END)
        }
        let ya = y(b, in: v), yb = y(a, in: v)
        var dy = 0.0
        if yb - ya > bottom - top {
            if ya > bottom - 60 || yb < top + 60 { dy = (top + bottom) / 2 - (ya + yb) / 2 }      // taller than the screen: enough that it shows
        } else if ya < top {
            dy = top - ya
        } else if yb > bottom {
            dy = bottom - yb
        }
        guard abs(dy) >= 1 else { return nil }
        return RoadmapView(z: v.z, cy: v.cy - dy / v.z)
    }

    /// On the way from one view to another, `k` (0…1) of the time in: eased out, the zoom changes evenly in scale, and the
    /// moment aimed at moves straight across the map.
    static func flight(from: RoadmapView, to: RoadmapView, k: Double) -> RoadmapView {
        if k >= 1 { return to }
        let e = 1 - pow(1 - k, 3)
        let z = from.z * pow(to.z / from.z, e)
        let zoomed = abs(log(to.z / from.z)) > 0.02
        let u = zoomed ? (1 / from.z - 1 / z) / (1 / from.z - 1 / to.z) : e
        return RoadmapView(z: z, cy: from.cy + (to.cy - from.cy) * u)
    }
}
