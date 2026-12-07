import Foundation

/// A view of the road: how many points a day takes (`z`) and the moment in the middle of the map, counted in days before
/// the start, upward (`cy`). The board's `view`.
struct RoadmapView: Equatable, Sendable {
    var z: Double
    var cy: Double
}

/// Where a moment stands on the map for a view, and the views the page moves between (the board's `ys`, `ty`, `put`,
/// `aim`, `frame`, `hold`, `step`, `zoomAt`, `fly`).
struct RoadmapCamera {
    /// As close as pinching goes; the Day, Week and Month views (the board's `ZMAX`, `Z_DAY`, `Z_WEEK`, `Z_MONTH`).
    static let zMax = 230.0, zDay = 520.0, zWeek = 144.0, zMonth = 26.0

    let world: RoadmapWorld
    /// The map's height.
    let vh: Double
    /// The road's far end stays this far down, clear of what lies over the top of the map (the board's `TOP`).
    var top = 178.0
    /// The year view: you stand this far above the bottom.
    var below = 250.0
    /// The year view comes at least this close.
    var yearMin = 1.6
    /// The whole path: its start stands this far above the bottom.
    var floor = 62.0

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

    enum Frame: Sendable { case day, week, month, year, all }

    func frame(_ f: Frame) -> RoadmapView {
        switch f {
        case .day: aim(world.nowT, z: Self.zDay, ahead: true)
        case .week: aim(world.nowT, z: Self.zWeek, ahead: true)
        case .month: aim(world.nowT, z: Self.zMonth, ahead: true)
        case .all: put(T0, atY: vh - floor, z: zMin)
        // The goals ahead, and the last months behind you.
        case .year: put(world.nowT, atY: vh - below,
                        z: RoadmapWorld.clamp((vh - below - top) / max(1, Double(world.last) - world.nowT), yearMin, 4.4))
        }
    }

    /// As far as zooming out goes: the whole path.
    var zMin: Double { (vh - floor - top) / max(1, Double(world.last - world.T0)) }

    /// The path never leaves the view altogether.
    func hold(_ v: RoadmapView) -> RoadmapView {
        let m = vh * 0.42 / v.z
        return RoadmapView(z: v.z, cy: RoadmapWorld.clamp(v.cy, -(END - T0) - m, m))
    }

    /// Where you stand on the map, when it shows you.
    func seesNow(_ v: RoadmapView) -> Double? {
        let y = y(world.nowT, in: v)
        return y > 30 && y < vh - 30 ? y : nil
    }

    /// The moment the view is about: you, or the middle of the map.
    func focus(_ v: RoadmapView) -> Double {
        seesNow(v) != nil ? world.nowT : RoadmapWorld.clamp(t(atY: vh / 2, in: v), T0, END)
    }

    // MARK: Moving

    enum Preset: Int, CaseIterable, Sendable {
        case week = 1, month = 2, year = 3

        var label: String {
            switch self {
            case .week: "Week"
            case .month: "Month"
            case .year: "Year"
            }
        }
    }

    /// The period switch: the year frames the goals ahead; a week or a month comes close around what the view is about.
    func preset(_ p: Preset, from v: RoadmapView) -> RoadmapView {
        if p == .year { return frame(.year) }
        let t = focus(v)
        return aim(t, z: p == .week ? Self.zWeek : Self.zMonth, ahead: t == world.nowT)
    }

    /// Earlier or later, by what the zoom shows: a day, a week, a month or a quarter.
    func step(_ dir: Int, from v: RoadmapView) -> RoadmapView {
        let z = v.z, t = RoadmapWorld.clamp(t(atY: vh / 2, in: v), T0, END)
        let by: Double = z >= 300 ? 1 : z >= 60 ? 7 : z >= 9 ? 30 : 91
        return aim(RoadmapWorld.clamp(t + Double(dir) * by, T0, END), z: z, ahead: false)
    }

    /// Closer or further: the moment at a height stays there.
    func zoom(to z: Double, atY y: Double, from v: RoadmapView) -> RoadmapView {
        put(t(atY: y, in: v), atY: y, z: RoadmapWorld.clamp(z, zMin, Self.zMax))
    }

    /// Which of the periods a zoom shows (the switch's thumb): 0 a day, 1 a week, 2 a month, 3 a year.
    static func band(_ z: Double) -> Int { z >= 300 ? 0 : z >= 60 ? 1 : z >= 9 ? 2 : 3 }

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

/// The Roadmap's words for days and stretches, word for word as the board says them.
enum RoadmapWords {
    /// "Today", "Tomorrow", "Yesterday", "In 4 days", "12 days ago" (`relDay10`).
    static func relDay(_ n: Int, today: Int) -> String {
        let d = n - today
        return d == 0 ? "Today" : d == 1 ? "Tomorrow" : d == -1 ? "Yesterday" : d > 0 ? "In \(d) days" : "\(-d) days ago"
    }

    /// "Nov 30 – Dec 6", "Dec 28 – Jan 3" (`span`).
    static func span(_ a: Int, _ b: Int) -> String {
        let x = DayKey(ordinal: a), y = DayKey(ordinal: b)
        let mon = Dates.monthsShort
        return x.month == y.month ? "\(mon[x.month - 1]) \(x.day) – \(y.day)" : "\(mon[x.month - 1]) \(x.day) – \(mon[y.month - 1]) \(y.day)"
    }

    /// The days in view, as the bar says them (`rangeLabel10`): "Nov 30 – Dec 13", "December 2026", "Oct – Dec 2026",
    /// "Jul 2026 – Jul 2027".
    static func range(_ a: Double, _ b: Double, today: Int) -> String {
        guard b > a else { return "" }
        let lo = Int(a.rounded(.down)), hi = Int(b.rounded(.up)) - 1
        let x = DayKey(ordinal: lo), y = DayKey(ordinal: hi)
        if b - a <= 45 {
            return span(lo, hi) + (x.year != DayKey(ordinal: today).year || y.year != x.year ? ", \(y.year)" : "")
        }
        let mon = Dates.monthsShort
        if x.year == y.year {
            return (x.month == y.month ? Dates.months[x.month - 1] : "\(mon[x.month - 1]) – \(mon[y.month - 1])") + " \(x.year)"
        }
        return "\(mon[x.month - 1]) \(x.year) – \(mon[y.month - 1]) \(y.year)"
    }

    /// The day of the week, 0 = Monday (the board's `dow`).
    static func dow(_ n: Int) -> Int { (DayKey(ordinal: n).dayOfWeek + 6) % 7 }

    /// The ISO week number of a day (`isoWeek`).
    static func isoWeek(_ n: Int) -> Int {
        let th = n - dow(n) + 3
        let w1 = DayKey(year: DayKey(ordinal: th).year, month: 1, day: 4).ordinal
        return 1 + Int((Double(th - (w1 - dow(w1) + 3)) / 7).rounded(.down))
    }
}
