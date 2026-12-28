import QuartzCore
import SwiftUI
import UIKit

/// The map of the Roadmap as it is on the screen (RoadmapView.tsx, useCamera.ts and useShift.ts on the web): what stands on
/// the road, how near it is looked at from, what is open, and every way from one of these to the next. Two fingers, the −
/// and +, a double tap come nearer and go further off; when a step is done or a goal opened, the road goes from the old plan
/// to the new one in one soft move, and you stay where you are in the window.
///
/// Everything that moves is worked out here for one frame at a time and drawn by the canvas in one go (the roads, the words
/// and where the page is scrolled to), so nothing drifts apart. All in the map's own points (`RoadmapScene.k` of the screen's).
@MainActor
@Observable
final class RoadmapMap {
    typealias Layout = RoadmapLayout
    typealias Plan = RoadmapLayout.Plan
    typealias Placed = RoadmapLayout.Placed
    typealias Seen = RoadmapLayout.Seen
    typealias Spot = RoadmapLayout.Spot

    /// What the panel shows: a goal, ahead or reached, or (iPad) a week behind you, by its first day.
    enum Open: Hashable {
        case goal(String)
        case week(Int)
    }

    /// How high the sheet stands (iPhone): low over the screen's foot while the map is a goal's route, half way up, or all
    /// of the way.
    enum Lift: Hashable { case low, half, tall }

    /// What a step being written says so far, and its day.
    struct Draft: Equatable {
        var text = ""
        var day: Int
    }

    // MARK: What the page around it reads

    private(set) var world: RoadmapWorld?
    /// The weeks behind you, this one first.
    private(set) var weeks: [RoadmapCast.Week] = []
    private(set) var open: Open?
    /// A phone with a goal ahead open: the map is that goal's route and nothing else, as a navigator shows one. The road
    /// goes up its middle, a banner over it says what to do next, and the sheet keeps low under it.
    private(set) var route = false
    /// Whether what the sheet shows is a route: also while it is on its way out, when the map is a route no more.
    private(set) var routed = false
    private(set) var lift = Lift.half
    /// The sheet has gone back half way by itself: it is being sent up again (`edge(at:)`).
    private(set) var fell = false
    @ObservationIgnored private var edge = 0.0
    /// What was tapped on the way to the open goal: the panel opens at it.
    private(set) var at: String?
    /// The next step of the open goal is to be written: its line takes the keyboard.
    var writing = false
    /// With the sheet low under a route, that line rides on the keyboard over the page, as in Tasks: the road the step goes
    /// onto stays in sight.
    private(set) var riding = false
    /// It is there until the keyboard has gone: they go down together, behind the sheet.
    private(set) var afloat = false
    /// The day of what is written there is being picked, in the sheet: a page that has one can't show another.
    var picking = false
    var picked: Int?
    /// The step the person has just added: its line in the panel comes into sight.
    var added: String?
    /// Ticked a moment ago, here or in the panel: the ring is full, and stays so a moment before the road goes on.
    private(set) var ticked: Set<String> = []
    /// Steps being written, by goal: one left half written is there again.
    @ObservationIgnored var drafts: [String: Draft] = [:]
    /// You are out of the window: over it (-1), or under it (1).
    private(set) var away = 0
    /// It can come nearer, and go further off.
    private(set) var nearer = true
    private(set) var further = false

    var openGoal: String? { if case .goal(let id)? = open { id } else { nil } }
    /// A goal looked for on the whole road: its way is in ink for a moment, and nothing is open.
    private var pointed: String?
    /// The one whose way stands out.
    private var marked: String? { openGoal ?? pointed }
    /// What the panel says.
    var opened: RoadmapOpened? {
        guard let world, let open else { return nil }
        let what: RoadmapOpened.What
        switch open {
        case .goal(let id):
            switch world.line(id) {
            case .ahead(let g)?: what = .goal(g, place: (world.goals.firstIndex { $0.id == id } ?? 0) + 1, of: world.goals.count)
            case .reached(let r)?: what = .reached(r)
            case nil: return nil
            }
        case .week(let first):
            let days = (first...max(first, min(first + 6, world.now))).reversed().map { RoadmapOpened.Day(n: $0, tasks: world.doneOn($0)) }
            what = .week(RoadmapCast.week(world, first), days: days.filter { !$0.tasks.isEmpty })
        }
        return RoadmapOpened(id: open, what: what, now: world.now, at: at, after: canStep(1), before: canStep(-1))
    }

    // MARK: What a tap on it does (the page says)

    @ObservationIgnored var onTick: (TaskItem) -> Void = { _ in }
    @ObservationIgnored var onCatchUp: ([TaskItem]) -> Void = { _ in }
    @ObservationIgnored var onNewGoal: () -> Void = {}
    /// A goal that is ticked day by day: its own card comes up, with all its days.
    @ObservationIgnored var onDaily: (Goal) -> Void = { _ in }
    /// The page goes: how far down its window you stood, in the map's points (nil: in your place, or with something open).
    @ObservationIgnored var onLeave: (Double?) -> Void = { _ in }
    /// The menu of a step's task (a long press).
    @ObservationIgnored var menu: ((TaskItem) -> TaskMenuItems)?

    // MARK: Where it is

    /// As near as it was left, while the app is open.
    private static var kept = 0.0

    /// How near it is looked at from: 0 from afar, 1 with a line for everything, 2 close by.
    @ObservationIgnored private(set) var z = RoadmapMap.kept
    /// Whether the person has chosen how near by hand since something was last opened.
    @ObservationIgnored private var hands = false
    /// The map's room on the screen, over the screen's foot; and how much larger than usual the text on it is.
    @ObservationIgnored private var area = CGSize.zero
    @ObservationIgnored private var k = 1.0
    /// What the pages' row takes of the window's foot (iPhone): the map goes on under it, and all of it stands over it. A
    /// sheet stands in the row's place.
    @ObservationIgnored private var row = 0.0
    /// The panel comes up in a sheet (iPhone), or stands beside the map, this wide (iPad).
    @ObservationIgnored private(set) var sheet = true
    @ObservationIgnored private var side = 0.0
    /// As high as the sheet stands at first over the screen's foot (the home indicator's room), in the screen's points;
    /// under a route, where it keeps low: its bar and the line for a new step.
    private(set) var half = 330.0
    private(set) var low = 132.0
    /// How high over the screen's foot the tools stand (or over the pages' row there), in the screen's points: with the sheet
    /// up on one line with you.
    private(set) var rise = 8.0
    /// A finger has a route's sheet: the road and the tools go with its edge.
    private(set) var gripped = false
    /// How much of the window's top the banner over a route takes, in the screen's points.
    @ObservationIgnored private var shade = 60.0
    /// As high as the sheet is under a finger, in the screen's points, while that isn't where it stands. And what the finger
    /// has asked for since the last frame; how far behind it the road was when it was caught.
    @ObservationIgnored private var grip: Double?
    @ObservationIgnored private var pull: Double?
    @ObservationIgnored private var slack = 0.0
    /// The same of a sheet over the whole map, which stays as it is: what was under the sheet's edge is seen meanwhile.
    @ObservationIgnored private var pulled = false

    @ObservationIgnored private var cast: RoadmapCast?
    /// The plan of what there is now; and the way it stands on the screen, which may be on its way there.
    @ObservationIgnored private var plan: Plan?
    @ObservationIgnored private var drawn: Plan?
    @ObservationIgnored private var tasks: [String: TaskItem] = [:]
    /// Which goals have (or had, when they were last on the road ahead) a step planned: their road is filled.
    @ObservationIgnored private var planned: [String: Bool] = [:]
    /// How much of everything showed in the last frame, by its key; and the lines that were drawn.
    @ObservationIgnored private var seen: [String: Seen] = [:]
    @ObservationIgnored private var lines: [RoadmapRow] = []
    /// Where the page was scrolled to when the words around the window were last set.
    @ObservationIgnored private var set = 0.0
    /// How many of the lines the sheet lay over then.
    @ObservationIgnored private var under = [0, 0]
    /// Where it was looked at from before the panel opened; `home`: you stood in your place.
    @ObservationIgnored private var before: (z: Double, down: Double, home: Bool)?
    /// The goal the route goes to, or went to a moment ago: the road ends at its sign, which goes with the route.
    @ObservationIgnored private var ended: String?

    @ObservationIgnored weak var canvas: RoadmapCanvasController? {
        didSet {
            guard canvas !== oldValue, let plan, let drawn else { return }
            draw(top: Layout.you(drawn, z) - begins(plan))
        }
    }

    // MARK: Opened as it was left

    /// How far down the window you stood when the page was left, until it is drawn like that again.
    @ObservationIgnored private var left: Double?

    func comesBack(down: Double) { left = down }

    /// Where you stand as the page opens: in your place, or where you were left.
    private func begins(_ plan: Plan) -> Double {
        defer { if canvas != nil { left = nil } }
        return left ?? plan.you
    }

    func leaves() {
        guard drawn != nil, canvas != nil else { return }
        onLeave(open == nil && abs(standing - home) > 3 ? standing : nil)
    }

    // MARK: What moves

    private struct Flight {
        var z: (from: Double, to: Double)
        var spot: Spot
        var down: (from: Double, to: Double)
        var pace: Pace
        /// It sets off so much later.
        var wait = 0.0
        var start: CFTimeInterval?
        /// Whose words don't show where it ends: they go on the way, and none come up only to go again.
        var passed: Set<String>
    }

    /// How long a move takes, and how it sets off and lands.
    private struct Pace {
        let time: Double
        let ease: (Double) -> Double
    }

    private struct Shift {
        var from: Plan
        var pace: Pace
        /// The whole map becomes a route, or a route the whole map; or you drive on past the step just done.
        var turns = false
        var drives = false
        /// The lines as they stood: what leaves goes as it was, and what stays has its words from there on.
        var was: [String: RoadmapRow]
        var start: CFTimeInterval?
        /// How far along it is (0 to 1), and how long it has been on its way.
        var t = 0.0
        var at = 0.0
        /// How much shows of what leaves, and of what is new.
        var going = 1.0
        var coming = 0.0
        /// It goes to a slightly other place than when it set off (the banner over the route is higher, or lower): the plan it
        /// went to until then, and since when.
        var aim: (was: Plan, start: CFTimeInterval?)?
    }

    private struct Pinch {
        var z: Double
        var spot: Spot
        var down: Double
    }

    /// A way in ink: coming in, there, or on its way out.
    private struct Ink {
        var key: RoadmapDrawing.Way
        var on: Bool
        var since: CFTimeInterval?
        var from: Double
        /// How much of it shows.
        var o: Double
        /// So much of it is laid, from you on; and was, when it was last told to come or to go.
        var share = 1.0
        var had = 1.0
        /// Its goal is not on the map any more: there is nothing to lay it to.
        var lost = false
        /// As it was last drawn, and where you stood then: once its goal is no longer there it goes as it was, along with you.
        var last: (edge: [RoadmapRoad.Shape], ink: [RoadmapRoad.Shape]) = ([], [])
        var you = (x: 0.0, y: 0.0)
        /// There is no room for its goal on the way to another one: it goes along with the name.
        var aside = false

        mutating func go(_ now: CFTimeInterval) {
            if since == nil { since = now }
            let t = now - since!
            if !key.came, !aside {
                // It is laid from you to its goal; and goes back the way it came.
                if on {
                    o = 1
                    share = had + (1 - had) * RoadmapMap.lays(min(1, t / 0.6))
                } else if lost {
                    o = from * (1 - min(1, t / 0.16))
                } else {
                    share = had * (1 - RoadmapMap.leaves(min(1, t / 0.42)))
                }
                return
            }
            if on {
                let e = min(1, t / 0.15)
                o = from + (1 - from) * (1 - (1 - e) * (1 - e))
            } else if key.came || aside {
                o = from * (1 - min(1, t / 0.12))
            } else {
                // (It goes only once the other one is there.)
                let e = min(1, max(0, t - 0.11) / 0.2)
                o = from * (1 - e * e)
            }
        }

        var done: Bool { on ? o >= 1 && share >= 1 : o <= 0 || share <= 0.001 }
    }

    @ObservationIgnored private var flight: Flight?
    @ObservationIgnored private var shift: Shift?
    @ObservationIgnored private var pinch: Pinch?
    @ObservationIgnored private var inks: [Ink] = []
    @ObservationIgnored private var clock: FrameClock?

    /// The page opens: the road draws itself from you on, so far by now; and how far that goes.
    @ObservationIgnored private var growth: (start: CFTimeInterval?, to: Double)?
    @ObservationIgnored private var grown = Double.infinity
    /// The page is being turned to from the goals: so much of the road is laid by now, 0 to 1 (nil: all of it).
    @ObservationIgnored private var laid: Double?
    /// A route gets to its goal: since when (its sign springs up, and a ripple goes out from it), and for how long by now.
    @ObservationIgnored private var landing: (start: CFTimeInterval?, at: Double, lands: Double)?
    /// You lean into a turn: by how much, and where you were a frame ago.
    @ObservationIgnored private var lean = 0.0
    @ObservationIgnored private var steered: (x: Double, now: CFTimeInterval)?

    @ObservationIgnored private var held: Task<Void, Never>?
    @ObservationIgnored private var waiting: RoadmapWorld.Source?

    /// The tools over the window's foot on a phone, with half a button's height and some air over them.
    private static let tools = 80.0
    /// How long a move takes (`MOVE`); one from a plan to the next, or with the sheet (`SHIFT`); and one with the keyboard,
    /// which the system moves like a spring of a quarter of a second.
    private static let move = Pace(time: 0.58, ease: soft)
    private static let shift = Pace(time: 0.46, ease: landing)
    /// A route opens or closes, as the system's own springs go: off softly but at once, and a long soft landing.
    /// And you drive on, as a car does.
    private static let opens = Pace(time: 0.72) { t in
        func x(_ t: Double) -> Double { 1 - (1 + 8.4 * t) * exp(-8.4 * t) }
        return x(t) / x(1)
    }
    private static let drive = Pace(time: 0.86, ease: SkyMath.bezier(0.42, 0, 0.16, 1))
    fileprivate nonisolated static let lays = SkyMath.bezier(0.3, 0, 0.12, 1)
    fileprivate nonisolated static let leaves = SkyMath.bezier(0.4, 0, 0.3, 1)
    private static let draws = SkyMath.bezier(0.22, 0.2, 0.14, 1)
    private static let keys = Pace(time: 0.42) { t in
        let x = t * 0.42 * 2 * .pi / 0.25
        return 1 - (1 + x) * exp(-x)
    }
    /// Twice as far apart under two fingers comes so much nearer.
    private static let pinchBy = 1.05
    private nonisolated static func soft(_ t: Double) -> Double { mix(t * t * (3 - 2 * t), landing(t), 0.55) }
    private nonisolated static func landing(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    private nonisolated static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    private nonisolated static func between(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, v)) }

    /// 0 up to `a`, 1 from `b` on, softly between.
    private nonisolated static func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
        let x = between((x - a) / (b - a), 0, 1)
        return x * x * (3 - 2 * x)
    }
    /// Springs up from nothing, a little past its size, and settles.
    private nonisolated static func springs(_ t: Double) -> Double {
        t <= 0 ? 0 : 1 - exp(-11 * t) * (cos(17 * t) + 0.35 * sin(17 * t))
    }

    private var still: Bool { UIAccessibility.isReduceMotionEnabled }
    private var moving: Bool { flight != nil || shift != nil || pinch != nil || growth != nil }
    /// On its way from a phone's layout to the one with a column of days, or back.
    private var turned: Bool { shift.map { $0.from.F.phone != plan?.F.phone || $0.from.F.mid != plan?.F.mid } ?? false }
    /// A sheet is up over the window's foot.
    private var tray: Bool { open != nil && sheet }
    /// The window: its width beside the panel, its height, how much of that the sheet (or the pages' row) covers, and what is
    /// left over it.
    private var W: Double { (area.width - (open != nil && !sheet ? side : 0)) / k }
    private var H: Double { area.height / k }
    private var foot: Double { (tray ? rest : row) / k }
    private var free: Double { H - foot }
    private var top: Double { canvas?.top ?? 0 }
    /// As high as the sheet stands now, or is under a finger (all of the way up, the map is laid out as for half).
    private var rest: Double { grip ?? stands }
    private var stands: Double { route && lift == .low ? low : half }
    /// The banner's part of the window's top.
    private var roof: Double { route ? shade / k : 0 }

    // MARK: What there is

    /// The road is built anew from what the stores hold; it goes there softly. (Just after a step is ticked it waits a
    /// moment, for the tick to be seen.)
    func update(_ source: RoadmapWorld.Source) {
        if held != nil {
            waiting = source
            return
        }
        let next = RoadmapWorld(source), wasAhead = world?.line(openGoal)?.ahead != nil
        // (The next step has just been ticked off: you go on up the road, past it.)
        let drives = plan.map { $0.ahead.indices.contains($0.next) && ticked.contains($0.ahead[$0.next].key) } == true
        world = next
        reroute()
        weeks = RoadmapCast.weeks(next)
        if !ticked.isEmpty { ticked = [] }
        tasks = [:]
        for line in next.lines {
            for s in line.done + (line.ahead.map { $0.ahead + $0.missed } ?? []) { tasks[s.key] = s.task }
        }
        for goal in next.goals { planned[goal.id] = !goal.ahead.isEmpty }
        guard let id = openGoal else { return recast(drives: drives) }
        // (It may be gone by now, or ticked off day by day from now on.)
        guard let line = next.line(id), line.ahead?.daily != true else { return show(nil) }
        recast(drives: drives)
        // Reached, it goes behind you, and the map after it; open again, all of the way to it is there once more.
        if (line.ahead != nil) != wasAhead { bring(id, rising: false) }
    }

    /// The window's room, how much larger than usual its text is, and where the panel goes. With `side` pulled by its edge the
    /// map goes along with it; `softly`, it glides after.
    func fit(_ area: CGSize, scale: Double, sheet: Bool, side: Double, row: Double = 0, softly: Bool = false) {
        guard area.width > 0, area.height > 0 else { return }
        // (On a small phone the largest text would leave the road too little room.)
        let scale = min(scale, max(1, area.height / 460))
        guard area != self.area || scale != k || sheet != self.sheet || side != self.side || row != self.row else { return }
        let was = (W, H, foot), pulled = area == self.area && scale == k && sheet == self.sheet
        self.area = area
        k = scale
        self.sheet = sheet
        self.side = side
        self.row = row
        half = min(440, area.height * 0.56).rounded()
        reroute()
        if was != (W, H, foot) || plan == nil { replan(softly: softly && plan != nil, pulled: pulled) }
    }

    /// The sheet says how high it stands when it keeps low: it knows the line at its foot, and the screen's own.
    func tray(low: Double) {
        guard abs(low - self.low) > 0.5 else { return }
        let was = foot
        self.low = low
        if was != foot { replan(softly: plan != nil) }
    }

    /// The sheet goes with a finger, and is so high now: a route's road goes along with its edge, as in a navigator.
    func tray(at height: Double) {
        guard open != nil, plan != nil else { return }
        if route {
            pull = height
            run()
        } else if pulled != (abs(height - half) > 3) {
            pulled.toggle()
            draw()
        }
    }

    /// One frame of that. Let go, the sheet finds its place, and the road finds it with it.
    private func follow(_ height: Double) {
        // (On the keyboard the line stands higher than a sheet half way up, on a small phone: some of the road stays over it.)
        let height = Self.between(height, low, riding ? max(half, area.height - shade - 120) : half), held = abs(height - stands) > 2.5
        guard route, held || grip != nil, height != grip else { return }
        let wasHome = abs(standing - home) < 3
        guard held, !riding else {
            // (Let go, or sent by the keyboard: all of the way at once. A step is written with its place on the road in sight.)
            let pace = afloat ? Self.keys : Self.shift
            (grip, slack) = (held ? height : nil, 0)
            replan(softly: true, pace: pace)
            if wasHome || held { fly(to: flight?.z.to ?? z, .ahead(i: 0, f: 0), down: home, pace: pace) }
            return
        }
        // (Caught in the middle of a move, the road comes to the finger softly.)
        if moving, wasHome, let drawn { slack = height - rest - (home - Layout.you(drawn, z) + top) * k }
        slack = abs(slack) < 1 ? 0 : slack * 0.8
        (flight, shift) = (nil, nil)
        grip = Self.between(height - slack, low, max(half, height))
        replan(softly: false, atHome: wasHome)
        if slack != 0 { pull = height }
    }

    /// The banner says how much of the window's top it takes: the farthest thing on the route stands under it.
    func banner(takes: Double) {
        guard abs(takes - shade) > 0.5 else { return }
        shade = takes
        if route { replan(softly: plan != nil) }
    }

    /// Whether the map is a route now; without one the sheet never keeps low.
    private func reroute() {
        let now = sheet && world?.line(openGoal)?.ahead != nil
        if now != route { route = now }
        if now { ended = openGoal }
        guard open != nil else { return }
        if now != routed { routed = now }
        if !now, lift == .low { lift = .half }
    }

    private func recast(drives: Bool = false) {
        guard let world else { return }
        var cast = RoadmapCast(world, weeks: weeks.count, only: openGoal, alone: route)
        if sheet, !route {
            // (On the whole map a goal says how far it is, as a road sign does.)
            for i in cast.ahead.indices where cast.ahead[i].kind == .goal {
                if let g = world.line(cast.ahead[i].key)?.ahead, g.due != nil { cast.ahead[i].far = RoadmapWords.farOf(g, now: world.now).text }
            }
        }
        self.cast = cast
        // (The one you had just passed is opened again: you go back to where you were.)
        let next = cast.ahead.first { $0.kind == .next }?.key
        let back = plan?.behind.contains { $0.kind == .done && $0.key == next } == true
        replan(softly: true, drives: drives || back)
    }

    /// How far over the sheet's edge you stand, in the map's points: on one line with the tools. On a route with the sheet
    /// low, higher, as in a navigator: the last thing you did shows behind you, or the step you left there.
    private var perch: Double {
        let usual = Self.over / k
        guard route, let first = cast?.behind.first else { return usual }
        let high = max(usual, first.kind == .done ? 78 : 86)
        guard let grip else { return lift == .low ? high : usual }
        return Self.mix(high, usual, Self.between((grip - low) / max(1, half - low), 0, 1))
    }

    /// How far down the window you stand with the sheet up, on a route that has every line in it from `need` on. On a small
    /// phone that may be lower than usual: all of the way ahead of you matters more there than the last step behind you.
    private var stand: (_ need: Double) -> Double {
        let usual = free - perch, lowest = free - Self.over / k, most = route ? H - (low + Self.over) / k : 0
        return { $0 <= most ? Self.between($0, usual, lowest) : usual }
    }

    /// `pulled`: it is the panel's edge that goes, under a finger; `atHome`: it is the sheet's, and you stay in your place.
    private func replan(softly: Bool, pulled: Bool = false, atHome: Bool = false, pace: Pace = RoadmapMap.shift, drives: Bool = false) {
        guard let cast, W > 0, H > 0 else { return }
        var room = Layout.frame(W, free, lead: RoadmapFont.lead, mid: route)
        if route { room.deep = 1 }
        // (With the sheet up, the road is laid out for the room over it: the way to the open goal draws together with it.)
        let next = Layout.plan(room, ahead: cast.ahead, behind: cast.behind, lines: cast.lines,
                               last: cast.last, weeks: cast.weeks, snug: true, clear: sheet && !tray ? Self.tools / k : 0, pill: 130,
                               open: tray ? (openGoal ?? "", stand) : nil, head: roof) {
            RoadmapFont.shared.width($0, $1, $2)
        }
        let old = plan, rest = (z: flight?.z.to ?? z, down: standing)
        plan = next
        let down = drawn.map { Layout.you($0, z) - top } ?? next.you
        // With the way to the open goal just in the window (or on its way there), it stays all in it, also when it gets longer.
        var framed: (z: Double, down: Double)?
        if pinch == nil, grip == nil, let old, let key = openGoal, let was = framing(old, key), let to = framing(next, key),
           abs(was.z - rest.z) < 0.001, abs(was.down - rest.down) < 2 {
            framed = (to.z, to.down)
        }
        guard let now = drawn, let old, softly || old.F.phone == next.F.phone else {
            // The first time, or on a window laid out another way: you stand in your place.
            if pulled, drawn != nil { canvas?.dissolve() }
            stop()
            let first = drawn == nil
            drawn = next
            if let framed { z = framed.z }
            let top = Layout.you(next, z) - (framed?.down ?? begins(next))
            if laid != nil { spread(next, top: top) } else if first, !still, !cast.ahead.isEmpty { grow(next, top: top) }
            draw(top: top)
            return
        }
        // (The same things in the same places may have another room around them: the panel comes up under the only goal. On an
        // iPad the road goes over to make room for it, or to take it back.)
        let same = Layout.sameWay(now, next) && now.over.same(next.over) && now.under.same(next.under) && now.F.X == next.F.X && now.F.mid == next.F.mid
        // (The page has only just opened, and older tasks came in: the road goes on drawing itself, with them on it.)
        if growth != nil, softly, !still, !same, shift == nil, flight == nil, !drives, now.F.mid == next.F.mid {
            drawn = next
            draw(top: Layout.you(next, z) - down)
            return run()
        }
        if softly, !still, !same {
            let turns = now.F.mid != next.F.mid
            if !turns, !drives, let on = shift, on.turns || on.drives {
                // (The same move goes on, to where everything stands now.)
                shift?.aim = (aimed(on, old), nil)
                if let framed { fly(to: framed.z, .ahead(i: 0, f: 0), down: framed.down, pace: Pace(time: pace.time, ease: Self.soft)) }
                return run()
            }
            shift = Shift(from: now, pace: turns ? Self.opens : drives ? Self.drive : pace, turns: turns, drives: drives && !turns,
                          was: Dictionary(lines.map { ($0.id, $0) }) { $1 })
            // (The way there is in ink already when it is the one you are on: there is nothing to wait for.)
            if turns { landing = next.F.mid ? (nil, 0, inks.contains { $0.on && $0.key.goal == openGoal && $0.share >= 1 } ? 0.28 : 0.42) : nil }
            (growth, grown) = (nil, .infinity)
            if let framed { fly(to: framed.z, .ahead(i: 0, f: 0), down: framed.down, pace: Pace(time: pace.time, ease: Self.soft)) }
            run()
            return
        }
        if softly, still, !same { canvas?.dissolve() }
        shift = nil
        drawn = next
        if let framed { (flight, z) = (nil, framed.z) }
        let you = atHome ? next.you : framed?.down ?? (abs(down - old.you) < 3 && old.F.H != next.F.H ? next.you : down)
        draw(top: Layout.you(next, z) - you)
    }

    // MARK: The panel

    /// Opens a goal in the panel, at one of the things on its way (`key`), or to write its next step.
    func open(goal id: String, at key: String? = nil, writing: Bool = false) {
        // (It has no steps to show here, and none to write.)
        if let g = world?.line(id)?.ahead, g.daily { return onDaily(g.goal) }
        self.writing = writing
        at = key
        show(.goal(id))
    }

    func open(week first: Int) {
        writing = false
        at = nil
        show(.week(first))
    }

    func close() {
        writing = false
        at = nil
        show(nil)
    }

    private func show(_ next: Open?) {
        // (Under a route the sheet keeps low, also for a new step: the road it goes onto stays in sight over the keyboard. For a
        // line that was tapped it comes half way up.)
        let want: Lift = at != nil ? .half : .low
        guard next != open else {
            if route, want == .half, lift == .low { lifted(.half) }
            if writing { write() }
            return
        }
        let old = openGoal, wide = W
        if open == nil, let drawn {
            let down = Layout.you(drawn, z) - top
            before = (z, down, abs(down - home) < 3)
            hands = false
        }
        open = next
        (grip, pull, slack, pulled) = (nil, nil, 0, false)
        (riding, afloat, picking) = (false, false, false)
        reroute()
        if next != nil { lift = route ? want : .half }
        if route, writing, let id = openGoal {
            // (Once the sheet is there: coming up it would take the keyboard away again.)
            writing = false
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                if let self, self.openGoal == id { self.write() }
            }
        }
        let id = openGoal, rising = old == nil && sheet
        if id != old || wide != W { recast() } else { draw() }
        // Closed again, it is looked at from where it was before, unless the person has come nearer or gone further off meanwhile.
        if next == nil, let from = before {
            before = nil
            // (The sheet goes first: on its heels, you never get under it.)
            if !hands {
                fly(to: from.z, .ahead(i: 0, f: 0), down: from.home ? home : from.down, pace: shift?.turns == true ? Self.opens : Self.move,
                    wait: old != nil && sheet ? 0.034 : 0)
            }
        }
        if let id, id != old { bring(id, rising: rising) }
    }

    /// The sheet stands that high now: pulled there by hand, or sent. The map makes room for it, or takes the room back:
    /// you stay on your line over its edge, and what was tapped comes out from under it.
    func lifted(_ to: Lift) {
        guard to != lift else { return }
        let was = (rest: rest, home: abs(standing - home) < 3)
        lift = to
        (grip, pull, slack) = (nil, nil, 0)
        // (Low again, the list is out of sight: nothing of it is open any more.)
        if to == .low { (at, writing) = (nil, false) }
        guard rest != was.rest, plan != nil, open != nil else { return }
        replan(softly: true)
        let near = flight?.z.to ?? z
        guard let at, let x = line(at, from: near) else {
            // (Low again, with you in sight: you go all of the way back to your place, nearly there would look like a slip.)
            if was.home || (to == .low && standing > roof && standing < free) { fly(to: near, .ahead(i: 0, f: 0), down: home, pace: Self.shift) }
            return
        }
        // What the list is open at stays in sight: with you in your place if it shows from there, else where it is, or just
        // out from under the sheet or the banner.
        let sight = self.sight
        if shows(at, from: near), was.home || !sight.contains(x.now) {
            fly(to: near, .ahead(i: 0, f: 0), down: home, pace: Self.shift)
        } else if was.home || !sight.contains(x.now) {
            fly(to: near, x.spot, down: Self.between(x.now, sight.lowerBound, sight.upperBound), from: x.now, pace: Self.shift)
        }
    }

    /// Where the sheet's upper edge is. (iOS 27: pulled all of the way up soon after a tap had sent it half way, the sheet jumps
    /// back there and tells nobody; a finger takes it down step by step. Up again, a frame later: asked for in the same one,
    /// nothing would have changed for it.)
    func edge(at top: Double) {
        let jumped = lift == .tall && !fell && top - edge > 200
        edge = top
        guard jumped else { return }
        fell = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(20))
            self?.fell = false
        }
    }

    /// Where in the window a line of a route shows: clear of the banner over it and of the sheet under it.
    private var sight: ClosedRange<Double> {
        let top = roof + 44
        return top...max(top, free - 60)
    }

    /// Whether a line shows with you standing in your place, looked at from so near.
    private func shows(_ key: String, from near: Double) -> Bool {
        guard let plan else { return false }
        let up = plan.ahead.first { $0.key == key }.map { $0.at.at(near) } ?? plan.behind.first { $0.key == key }.map { -$0.at.at(near) }
        return up.map { sight.contains(home - $0) } ?? false
    }

    /// The line for a new step of the open goal takes the keyboard: over the page while the sheet keeps low, else in the panel.
    func write() {
        guard openGoal != nil else { return }
        if route, lift == .low { ride(true) } else { writing = true }
    }

    func ride(_ on: Bool) {
        guard on != riding else { return }
        riding = on
        if on {
            (writing, afloat) = (false, true)
        } else {
            picking = false
            pull = low
            run()
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                if let self, !self.riding { self.afloat = false }
            }
        }
    }

    /// The line on the keyboard stands there on the screen: the road has the room over it.
    func keyboard(at y: Double) {
        guard riding, let canvas else { return }
        tray(at: canvas.foot - y)
    }

    /// The open goal comes into the window, with its way.
    private func bring(_ id: String, rising: Bool) {
        if world?.line(id)?.ahead != nil { frameWay(id, rising: rising) } else { reveal(id, rising: rising) }
    }

    /// All of the road, from afar, and on it that goal: its way takes the ink, until it has been seen.
    func point(at id: String) {
        guard let line = world?.line(id) else { return }
        if open != nil { close() }
        pointed = id
        draw()
        if line.ahead != nil { all() } else { reveal(id, rising: false) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard let self, self.pointed == id else { return }
            self.pointed = nil
            self.draw()
        }
    }

    /// The goal you are on the way to.
    func openLead() {
        if let world, let id = RoadmapCast.lead(world).goal?.id ?? world.reached.first?.id { open(goal: id) }
    }

    /// On to the next one: a goal further up the road (those reached are behind you), or the week after.
    private var order: [String] { (world?.reached.map(\.id).reversed() ?? []) + (world?.goals.filter { !$0.daily }.map(\.id) ?? []) }

    func canStep(_ way: Int) -> Bool {
        if let id = openGoal, let i = order.firstIndex(of: id) { return order.indices.contains(i + way) }
        guard case .week(let first)? = open, let world else { return false }
        return way > 0 ? first < RoadmapWorld.weekOf(world.now) : first > (weeks.last?.first ?? RoadmapWorld.weekOf(world.now))
    }

    func step(_ way: Int) {
        guard canStep(way) else { return }
        if let id = openGoal, let i = order.firstIndex(of: id) { open(goal: order[i + way]) }
        else if case .week(let first)? = open { open(week: RoadmapWorld.weekOf(first + 3 + way * 7)) }
    }

    // MARK: Taps on the map

    /// Where there is nothing: the open goal goes, as on any map. A route stays until it is put away: the sheet only gets
    /// out of the map's way.
    func tapNothing() {
        if route {
            if riding { ride(false) } else if lift != .low { lifted(.low) }
        } else if open != nil {
            close()
        }
    }

    func tapWeek(_ i: Int) {
        guard weeks.indices.contains(i) else { return }
        Haptics.select()
        open(week: weeks[i].first)
    }

    /// A line of the map is tapped: what it is opens.
    func tap(_ x: Placed) {
        switch x.kind {
        case .next:
            if tasks[x.key] != nil, let id = x.cast.goal { open(goal: id, at: x.key) } else { write(x.cast.goal) }
        // (The end of the route: what there is to know about the goal comes up.)
        case .goal where route && x.key == openGoal: if lift == .low { lifted(.half) }
        case .goal, .won: open(goal: x.key)
        case .fold: unfold()
        case .step, .idea, .snag, .done, .late: if let id = x.cast.goal { open(goal: id, at: x.key) }
        }
    }

    /// The ring of a step: ticks it off, or opens it again. Where there is no step yet, one is written.
    func ring(_ x: Placed) {
        if let task = tasks[x.key] { tick(task) } else if x.kind == .next { write(x.cast.goal) }
    }

    /// A step ticked off (or opened again), on the map or in the panel: its ring is full in both, and a moment later the road
    /// goes on.
    func tick(_ task: TaskItem) {
        // (The next step takes the place of the one just ticked: a second tap in the same moment is no word about it.)
        guard ticked.insert(task.id).inserted else { return }
        draw()
        held?.cancel()
        held = Task { [weak self] in
            try? await Task.sleep(for: .seconds(UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.3))
            guard let self, !Task.isCancelled else { return }
            self.held = nil
            if let source = self.waiting {
                self.waiting = nil
                self.update(source)
            } else {
                self.ticked = []
                self.draw()
            }
        }
        onTick(task)
    }

    private func write(_ goal: String?) {
        if let goal { open(goal: goal, writing: true) } else { onNewGoal() }
    }

    /// The steps left behind, those of this line, go to today.
    func catchUp(_ x: Placed) {
        guard let drawn else { return }
        let late = x.kind == .fold ? drawn.behind.filter { $0.kind == .late } : [x]
        onCatchUp(late.compactMap { tasks[$0.key] })
    }

    // MARK: The camera

    /// Goes there: so near, and that place so far down the window. `from`: where in the window it is now, if that is known
    /// better (the road may be on its way to another plan, which counts its lines anew).
    private func fly(to: Double, _ spot: Spot, down want: Double, from now: Double? = nil, pace: Pace = RoadmapMap.move, wait: Double = 0) {
        guard let drawn, let plan else { return }
        let from = now ?? Layout.height(drawn, z, of: spot) - top
        // (Where the page ends short of that place, it lands softly at its end instead of running into it.)
        let y = Layout.height(plan, to, of: spot), down = y - Self.between(y - want, 0, most(plan, to))
        canvas?.halt()
        // (There already: but while the road is on its way to another plan, that place is held to all the while.)
        if still || (shift == nil && abs(to - z) < 0.001 && abs(down - from) < 1) {
            // (Without motion it is there at once, one picture fading into the other.)
            if still { canvas?.dissolve() }
            flight = nil
            z = to
            keep()
            draw(top: Layout.height(drawn, z, of: spot) - down)
            return
        }
        flight = Flight(z: (z, to), spot: spot, down: (from, down), pace: pace, wait: wait, passed: passed(to: to))
        run()
    }

    /// Those whose words don't show from there.
    private func passed(to z: Double) -> Set<String> {
        guard let plan else { return [] }
        let there = shows(plan, Layout.look(plan, z, still: true), still: true)
        func silent(_ all: [Placed], _ s: [Seen]) -> [String] { zip(all, s).filter { $1.words <= 0.03 }.map(\.0.key) }
        return Set(silent(plan.ahead, there.ahead) + silent(plan.behind, there.behind))
    }

    private func keep() { if hands { Self.kept = min(Layout.nearest, max(0, z)) } }

    /// The place in the middle of the window, as something that is the same from every distance.
    private var middle: Double { free / 2 }

    /// A step nearer (1) or further off (-1): round you, or round the middle of the window when you are out of sight; or round
    /// a point of the page that was tapped (in the screen's points).
    func nudge(_ way: Int, at tapped: Double? = nil) {
        guard let drawn else { return }
        let point = tapped.map { $0 / k - top }
        let now = flight?.z.to ?? z
        let to = Self.between(way > 0 ? (now + 0.02).rounded(.down) + 1 : (now - 0.02).rounded(.up) - 1, 0, Layout.nearest)
        guard to != now || flight != nil else { return }
        hands = true
        // From afar all of it is in the window, and you in your place.
        if to == 0 { return fly(to: 0, .ahead(i: 0, f: 0), down: home) }
        let you = Layout.you(drawn, z) - top
        let inSight = you > 0 && you < free
        let down = point ?? (inSight ? you : middle)
        fly(to: to, point == nil && inSight ? .ahead(i: 0, f: 0) : Layout.spot(drawn, z, top + down), down: down)
    }

    /// Where you stand in the window when nothing else is said: with the sheet up right over it, on one line with the tools.
    private var home: Double {
        guard let plan else { return 0 }
        return tray ? plan.you : min(plan.you, free - plan.F.ring - 24)
    }
    /// How far over the sheet's edge the middle of that line is.
    static let over = 34.0

    /// All of it, from afar.
    func all() {
        hands = true
        fly(to: 0, .ahead(i: 0, f: 0), down: home)
    }

    /// Back to where you are; there already, all of the way from afar.
    func today() {
        guard let drawn else { return }
        hands = true
        let there = abs(Layout.you(drawn, z) - top - home) < 6
        fly(to: there ? 0 : z, .ahead(i: 0, f: 0), down: home)
    }

    /// How near all of the way to one of the goals ahead fits in the window from, and how far down it you stand then.
    private func framing(_ p: Plan, _ key: String) -> (i: Int, z: Double, down: Double)? {
        guard sheet, let i = p.ahead.firstIndex(where: { $0.key == key }) else { return Layout.framing(p, key, foot: 0) }
        return (i, Layout.fitting(p, i, room: home - 30 - roof), home)
    }

    /// A line of the plan as a place to go to, looked at from so near; and how far down the window it is now.
    private func line(_ key: String, from near: Double) -> (spot: Spot, now: Double)? {
        guard let drawn, let plan else { return nil }
        func up(_ p: Plan) -> Double? {
            p.ahead.first { $0.key == key }.map { $0.at.at(z) } ?? p.behind.first { $0.key == key }.map { -$0.at.at(z) }
        }
        let spot: Spot
        if let i = plan.ahead.firstIndex(where: { $0.key == key }) {
            spot = .ahead(i: i + 1, f: 0)
        } else if let x = plan.behind.first(where: { $0.key == key }) {
            spot = .behind(x.at.at(near) / max(1, plan.under.at(near)))
        } else {
            return nil
        }
        return (up(drawn) ?? up(plan)).map { (spot, Layout.you(drawn, z) - top - $0) }
    }

    /// The way to one of the goals ahead, all of it in the window: from you up to its name. The person has come nearer than
    /// that: what was tapped on its way stays where the finger found it (or comes out from under the sheet), else the goal
    /// comes into sight. `rising`: the sheet comes up from below at the same time, and pushes the map up.
    private func frameWay(_ key: String, rising: Bool) {
        guard let plan, let all = framing(plan, key) else { return }
        // (From goal to goal it doesn't stay as near as the last one asked for: only the person's own distance is kept.)
        let own = hands ? z : min(z, before?.z ?? z)
        if route {
            // A route is looked at from near enough for every step to have its line, and you stand in your place, as in a
            // navigator. What was tapped stays where the finger found it, or comes out from under the sheet or the banner.
            let near = max(own, 1)
            guard let at, !shows(at, from: near), let x = line(at, from: near) else {
                return go(to: near, .ahead(i: 0, f: 0), down: home, rising: rising)
            }
            return go(to: near, x.spot, down: Self.between(x.now, sight.lowerBound, sight.upperBound), from: x.now, rising: rising)
        }
        let to = max(own, all.z), way = plan.ahead[all.i].at.at(to)
        // (Looked at from afar, you stand in your place even where there isn't room for all of it: large text, a small phone.)
        if own < all.z || way <= all.down - (plan.F.phone ? 29 : 47) || (sheet && own < 0.001) {
            return go(to: to, .ahead(i: 0, f: 0), down: all.down, rising: rising)
        }
        if let at, let x = line(at, from: own) {
            return go(to: own, x.spot, down: Self.between(x.now, 60, free - 60), from: x.now, rising: rising)
        }
        // (Over the sheet as much of the way shows as there is room for.)
        guard let sign = line(key, from: own) else { return }
        if sheet || sign.now < 24 || sign.now > free - 40 || own != z {
            go(to: own, sign.spot, down: sheet ? 40 : Self.between(sign.now, 60, free * 0.4), from: sign.now, rising: rising)
        }
    }

    /// Something behind you comes into sight, from as near as it is looked at.
    private func reveal(_ key: String, rising: Bool) {
        guard let drawn, let plan, let x = plan.behind.first(where: { $0.key == key }) else { return }
        let under = x.at.at(z), down = Layout.you(drawn, z) - top + under
        if down < 40 || down > free - 40 { go(to: z, .ahead(i: 0, f: 0), down: free * 0.6 - under, rising: rising) }
    }

    /// Goes there: together with the sheet as that comes up, which starts at once and lands softly; else as it always goes.
    private func go(to: Double, _ spot: Spot, down: Double, from: Double? = nil, rising: Bool) {
        if rising {
            fly(to: to, spot, down: down, from: from, pace: shift?.turns == true ? Self.opens : Self.shift)
        } else {
            fly(to: to, spot, down: down, from: from)
        }
    }

    /// The lines right behind you open under you: near enough for each to have its words, and you step up for them.
    private func unfold() {
        guard let plan else { return }
        hands = true
        Haptics.select()
        fly(to: max(z, 1), .ahead(i: 0, f: 0), down: min(plan.you, free * 0.36))
    }

    // MARK: Fingers

    /// Two fingers came down with that point of the window between them (in the screen's points).
    func pinchBegan(at y: Double) {
        guard let drawn else { return }
        flight = nil
        hands = true
        pinch = Pinch(z: z, spot: Layout.spot(drawn, z, top + y / k), down: y / k)
    }

    /// They are `scale` times as far apart now: what was between them stays there. Past the ends it gives a little.
    func pinched(_ scale: Double, at y: Double) {
        guard let pinch, let drawn else { return }
        let want = pinch.z + log2(max(0.05, scale)) * Self.pinchBy
        let was = z
        z = want < 0 ? -Self.give(-want) : want > Layout.nearest ? Layout.nearest + Self.give(want - Layout.nearest) : want
        // Each of the three distances is felt as it goes by.
        if [0, 1, 2].contains(where: { (was - $0) * (z - $0) < 0 || (was != $0 && z == $0) }) { Haptics.step() }
        draw(top: Layout.height(drawn, z, of: pinch.spot) - y / k)
        self.pinch?.down = y / k
    }

    /// As a scroll view gives past its end: less and less.
    private static func give(_ x: Double) -> Double { 0.12 * (1 - 1 / (x * 0.55 / 0.12 + 1)) }

    /// They let go: it goes on a little the way they went, and comes to rest at one of the three distances when it is near one.
    func pinchEnded(velocity: Double, scale: Double) {
        guard let was = pinch else { return }
        pinch = nil
        let speed = velocity / max(0.05, scale) / log(2) * Self.pinchBy
        var to = Self.between(z + speed * 0.1, 0, Layout.nearest)
        if abs(to - to.rounded()) < 0.16 { to = to.rounded() }
        guard abs(to - z) > 0.001 else {
            keep()
            return draw()
        }
        fly(to: to, was.spot, down: was.down, pace: Pace(time: 0.34, ease: Self.landing))
        if flight == nil { keep() }
    }

    /// The page is scrolled by hand: what is far from the window isn't set, and the way back shows once you are out of sight.
    func scrolled() {
        guard clock == nil, pinch == nil else { return }
        look()
        if abs(top - set) > H * 0.35 || covered(top) != under { draw() }
    }

    /// How many lines are under the sheet with the page scrolled there, and how many of them well under its edge.
    private func covered(_ top: Double) -> [Int] {
        guard tray else { return [0, 0] }
        let edge = top + free
        return [lines.count { $0.y > edge + 4 }, lines.count { $0.y > edge + 30 }]
    }

    /// A finger takes hold of the page: it stays with the finger.
    func caught() {
        guard flight != nil else { return }
        flight = nil
        keep()
        if shift == nil { draw() }
    }

    // MARK: Frame by frame

    private func run() {
        guard clock == nil else { return }
        clock = FrameClock { [weak self] now in self?.frame(now) }
    }

    /// Everything that moves stands where it goes at once.
    private func stop() {
        clock?.stop()
        clock = nil
        flight = nil
        shift = nil
        pinch = nil
        (growth, grown, landing, lean, steered) = (nil, .infinity, nil, 0, nil)
        inks.removeAll { !$0.on }
        for i in inks.indices { (inks[i].o, inks[i].share) = (1, 1) }
    }

    /// The page opens: you are there first, and the road draws itself from you on, as far as the window shows it.
    private func grow(_ plan: Plan, top: Double) {
        growth = (nil, reach(plan, top))
        grown = plan.F.ring
        run()
    }

    /// From you to past the window's further edge.
    private func reach(_ plan: Plan, _ top: Double) -> Double {
        let you = Layout.you(plan, z)
        return max(you - max(0, top), top + H - you) + 70
    }

    /// Under a finger that turns to this page the road is laid from you on as the page comes, and taken up again as it goes. `share`: how
    /// far that is, 0 to 1; nil: the page is there.
    func lay(_ share: Double?) {
        let share = still ? nil : share
        guard share != laid else { return }
        laid = share
        guard let drawn, flight == nil, shift == nil, pinch == nil else { return }
        growth = nil
        spread(drawn, top: top)
        draw()
    }

    private func spread(_ plan: Plan, top: Double) {
        grown = laid.map { plan.F.ring + (reach(plan, top) - plan.F.ring) * $0 } ?? .infinity
    }

    /// How much shows of what stands that far from you, as the road gets there: a goal's name comes once its way has.
    private func there(_ far: Double, _ x: Placed? = nil) -> Double {
        guard grown < .infinity else { return 1 }
        let way = x.map { $0.kind == .goal || $0.kind == .won ? 30.0 : 0 } ?? 0
        return Self.smooth(grown - abs(far) - way, -16, 40)
    }

    /// How much shows of what leaves with the plan that was, and of what is new in the one that comes.
    private static func passes(_ s: Shift, _ at: Double, _ e: Double) -> (going: Double, coming: Double) {
        if s.drives { return (1 - smooth(at, 0, 0.18), smooth(at, 0.34, 0.66)) }
        if s.turns { return (1 - smooth(at, 0, 0.3), smooth(at, 0.14, 0.44)) }
        return (between(1 - e / 0.5, 0, 1), between((e - 0.3) / 0.6, 0, 1))
    }

    /// The same of one thing on a route that opens, or on the map that comes back: from you on, one after another.
    private func comes(_ far: Double, _ usual: Double) -> Double {
        guard let shift, shift.turns, free > 0 else { return usual }
        let late = 0.24 * Self.between(abs(far) / free, 0, 1)
        return Self.smooth(shift.at, 0.12 + late, 0.4 + late)
    }

    /// Going over to the side you lean into it, as the road does.
    private func steer(_ x: Double, _ now: CFTimeInterval) {
        if let was = steered, now > was.now {
            let speed = (x - was.x) / (now - was.now)
            lean += (Self.between(speed / 900, -1, 1) * 0.42 - lean) * (1 - exp(-(now - was.now) / 0.07))
            if abs(speed) < 0.5, abs(lean) < 0.004 { lean = 0 }
        }
        steered = (x, now)
    }

    /// Where a move goes right now: it may be on its way to another place itself.
    private func aimed(_ s: Shift, _ plan: Plan, _ now: CFTimeInterval? = nil) -> Plan {
        guard let aim = s.aim, let start = aim.start, let now = now ?? steered?.now else { return s.aim?.was ?? plan }
        let t = Self.smooth(now - start, 0, 0.3)
        guard t < 1 else { return plan }
        var to = Layout.blend(aim.was, plan, t)
        to.shift = nil
        return to
    }

    private func frame(_ now: CFTimeInterval) {
        if let height = pull {
            pull = nil
            follow(height)
        }
        guard let plan, let was = drawn else { return stop() }
        var place: Double?
        if var s = shift {
            if s.start == nil { s.start = now }
            if s.aim != nil, s.aim!.start == nil { s.aim!.start = now }
            shift = s
            let to = aimed(s, plan, now)
            let down = Layout.you(was, z) - top
            let at = now - s.start!, t = min(1, at / s.pace.time), e = s.pace.ease(t)
            let (going, coming) = Self.passes(s, at, e)
            var next = t < 1 ? Layout.blend(s.from, to, e, going: going, coming: coming, drives: s.drives ? z : nil, turns: s.turns) : plan
            if t < 1 { next.F = s.from.F.going(to: plan.F, e) }
            drawn = next
            shift?.t = e
            shift?.at = at
            shift?.going = going
            shift?.coming = coming
            if t >= 1 { shift = nil }
            place = Layout.you(next, z) - down
        }
        if var f = flight, let drawn {
            if f.start == nil {
                f.start = now + f.wait
                flight = f
            }
            let t = Self.between((now - f.start!) / f.pace.time, 0, 1), e = f.pace.ease(t)
            z = t < 1 ? Self.mix(f.z.from, f.z.to, e) : f.z.to
            place = Layout.height(drawn, z, of: f.spot) - Self.mix(f.down.from, f.down.to, e)
            keep()
            if t >= 1 { flight = nil }
        }
        for i in inks.indices { inks[i].go(now) }
        inks.removeAll { !$0.on && $0.done }
        if let g = growth {
            if g.start == nil { growth?.start = now }
            let t = min(1, (now - (g.start ?? now)) / 0.78)
            grown = plan.F.ring + (g.to - plan.F.ring) * Self.draws(t)
            if t >= 1 { (growth, grown) = (nil, .infinity) }
        }
        if let l = landing {
            if l.start == nil { landing?.start = now }
            let at = now - (l.start ?? now)
            if l.at < l.lands, at >= l.lands { Haptics.open() }
            landing?.at = at
            if landing!.at > 1.2 { landing = nil }
        }
        if let drawn { steer(drawn.F.X, now) }
        draw(top: place)
        if flight == nil, shift == nil, pull == nil, growth == nil, landing == nil, lean == 0, inks.allSatisfy(\.done) {
            steered = nil
            clock?.stop()
            clock = nil
        }
    }

    // MARK: Drawing

    /// How far down the window you stand, or will once the map has come to rest: the way back neither comes up nor goes for
    /// what only passes by.
    private var standing: Double {
        guard let drawn, let plan else { return 0 }
        guard let f = flight else { return Layout.you(drawn, z) - top }
        return Layout.you(plan, f.z.to) - Self.between(Layout.height(plan, f.z.to, of: f.spot) - f.down.to, 0, most(plan, f.z.to))
    }

    /// As far as the page can be scrolled down, looked at from there.
    private func most(_ p: Plan, _ z: Double) -> Double { max(0, Layout.height(p, z) + foot - H) }

    private func look() {
        guard let drawn else { return }
        let you = standing
        let now = you < roof - drawn.F.ring ? -1 : you > free + drawn.F.ring ? 1 : 0
        // (Between two fingers the road runs far and comes back: the way back waits until they let go.)
        if now != away, now == 0 || pinch == nil { away = now }
        let to = flight?.z.to ?? z
        if nearer != (to < Layout.nearest - 0.001) { nearer.toggle() }
        if further != (to > 0.001) { further.toggle() }
        if gripped != (grip != nil && !riding) { gripped.toggle() }
        let high = tray ? ((H - home) * k).rounded() - 22 : 8
        if rise != high { rise = high }
    }

    /// One frame: the roads, the words, and the page scrolled to `place` (nil: it stays where it is).
    private func draw(top place: Double? = nil) {
        guard let canvas, let drawn, let world else { return }
        let height = Layout.height(drawn, z)
        // (On its way it may be past the page's end for a moment: it lands inside it.)
        let top = place.map { flight == nil ? Self.between($0, 0, most(drawn, z)) : $0 } ?? canvas.top
        var view = Layout.look(drawn, z, still: !moving)
        view.grown = grown
        var shows = shows(drawn, view, still: !moving)
        if let shift {
            settle(&shows.ahead, drawn.ahead, shift, drawn, view.ahead.map { $0 - view.you })
            settle(&shows.behind, drawn.behind, shift, drawn, view.behind.map { $0 - view.you })
        }
        if let passed = flight?.passed, !passed.isEmpty {
            for (i, x) in drawn.ahead.enumerated() where passed.contains(x.key) { shows.ahead[i].hush(after: seen[x.key]) }
            for (i, x) in drawn.behind.enumerated() where passed.contains(x.key) { shows.behind[i].hush(after: seen[x.key]) }
        }
        view.bends = bends(drawn, view, shows.ahead)
        seen.removeAll(keepingCapacity: true)
        for (i, x) in drawn.ahead.enumerated() { seen[x.key] = shows.ahead[i] }
        for (i, x) in drawn.behind.enumerated() { seen[x.key] = shows.behind[i] }
        set = top
        var scene = RoadmapScene(F: drawn.F, k: k, moving: moving, rows: rows(drawn, view, shows, world, top: top), height: height,
                                 roads: roads(drawn, view, world))
        if !drawn.F.phone, !weeks.isEmpty, z < 0.05, openGoal == nil {
            scene.weeks = .init(top: RoadmapRoad.weekY(drawn, view, ago: 0), count: weeks.count)
        }
        lines = scene.rows
        under = covered(top)
        canvas.show(scene, top: place == nil ? nil : top, foot: foot)
        look()
    }

    /// Where a route steps aside: round everything in its way, as far as that shows. What comes or goes does so with its bend.
    private func bends(_ p: Plan, _ v: Layout.Look, _ s: [Seen]) -> [Layout.Bend] {
        let share = p.F.route
        guard share > 0.01 else { return [] }
        let fresh = p.shift?.fresh ?? [:]
        /// How far the road is bare from there, up and down: as far as to the nearest sign on it.
        func room(_ y: Double) -> Double {
            p.ahead.indices.reduce(v.you - p.F.ring - y) { room, j in
                let x = p.ahead[j]
                guard x.kind != .snag, s[j].dot > 0.05 else { return room }
                let sign = x.kind == .next ? p.F.ring : x.kind == .goal ? RoadmapRow.end : Layout.dot * s[j].dot
                return min(room, abs(v.ahead[j] - y) - sign)
            }
        }
        func bend(_ y: Double, _ size: Double) -> Layout.Bend? { .init(y: y, size: share * min(1, size), room: room(y)) }
        return p.ahead.indices.filter { p.ahead[$0].kind == .snag }.compactMap { bend(v.ahead[$0], s[$0].dot * (fresh[p.ahead[$0].key] ?? 1)) }
            + (p.shift?.gone ?? []).filter { $0.x.kind == .snag }.compactMap { g in
                // (One that wasn't seen has no bend to take away with it.)
                bend(v.you - g.up.at(z), g.o * (shift?.was[Self.id(g.x)]?.face.seen.dot ?? 0))
            }
    }

    /// A line that stays comes to its words, or loses them, along with the road, as one does that comes or goes: once what
    /// was in their place has gone.
    private func settle(_ shows: inout [Seen], _ lines: [Placed], _ shift: Shift, _ p: Plan, _ far: [Double]) {
        for (i, x) in lines.enumerated() where p.shift?.fresh[x.key] == nil {
            let going = shift.going, coming = comes(far[i], shift.coming)
            func soft(_ was: Double, _ now: Double) -> Double { now > was ? Self.mix(was, now, coming) : Self.mix(now, was, going) }
            let now = shows[i]
            var was = (shift.was[Self.id(x)] ?? (p.shift?.turns[x.key] == nil ? before(x) : shift.was["\(x.kind == .next ? "step" : "next"):\(x.key)"]))?.face.seen
                ?? Seen(dot: 0, words: 0)
            // (Laid out another way, its day comes up in its new place.)
            if turned { was.date = 0 }
            shows[i].dot = Self.mix(was.dot, now.dot, shift.t)
            // (Set another way, its name goes as it was, and comes up anew.)
            shows[i].words = anew(x) == nil ? soft(was.words, now.words)
                : turnedOver ? now.words * coming : was.words * (shift.turns ? Self.between(going * 2 - 1, 0, 1) : 1 - shift.t / Self.turning)
            shows[i].small = soft(was.small, now.small)
            shows[i].date = soft(was.date, now.date)
            shows[i].some = now.some || shows[i].words > 0
        }
    }

    /// A route has less room for names than the whole map, or more: how a line's was set before, if that was another way.
    private func anew(_ x: Placed) -> Placed? {
        guard turned, let old = (shift?.was[Self.id(x)] ?? before(x))?.face.x, old.name != x.name else { return nil }
        return old
    }
    /// The ring over you stays as another goal's way opens: the step it was for until then.
    private func before(_ x: Placed) -> RoadmapRow? {
        guard let shift, shift.turns, x.kind == .next else { return nil }
        return shift.was.values.first { $0.face.x?.kind == .next && !$0.face.leaving }
    }
    /// So far into the turn its name is still the one that was there.
    private static let turning = 0.3
    private var turnedOver: Bool { shift.map { $0.turns ? $0.at >= 0.15 : $0.t >= Self.turning } ?? true }

    private func shows(_ p: Plan, _ v: Layout.Look, still: Bool) -> (ahead: [Seen], behind: [Seen]) {
        Layout.seen(p, v, lit: world?.line(marked)?.ahead?.id, last: cast?.last, still: still)
    }

    private static func id(_ x: Placed) -> String { "\(x.kind.rawValue):\(x.key)" }

    /// The lines of the map, from the farthest ahead of you down to the first one behind.
    private func rows(_ p: Plan, _ v: Layout.Look, _ s: (ahead: [Seen], behind: [Seen]), _ world: RoadmapWorld, top: Double) -> [RoadmapRow] {
        // (As far as the window goes also under the sheet: as that comes up, or is pulled down, the lines there are seen.)
        let sight = (top - free * 0.9)...(top + max(free * 1.9, H * 1.35))
        let signs = p.ahead.indices.filter { p.ahead[$0].kind == .goal && shows(s.ahead[$0]) }
        let main = world.line(marked)?.ahead?.id ?? RoadmapCast.lead(world).goal?.id
        let late = p.behind.count { $0.kind == .late }
        let fresh = p.shift?.fresh ?? [:]
        let edge = top + free
        /// How large what has just come is: it springs up out of the road.
        func up(_ o: Double) -> Double { o < 1 ? 0.86 + 0.14 * o : 1 }
        func row(_ x: Placed, _ y: Double, _ what: RoadmapRow.What, _ seen: Seen, o: Double = 1) -> RoadmapRow {
            var set = x, seen = seen
            if !turnedOver, let old = anew(x) { (set.name, set.small) = (old.name, old.small) }
            let come = fresh[x.key].map { comes(y - v.you, $0) } ?? 1, there = there(y - v.you, x)
            var row = RoadmapRow(id: Self.id(x), y: y, o: o * come * there, size: up(min(come, there)),
                       face: .init(x: set, what: what, seen: seen, task: tasks[x.key], ticked: ticked.contains(x.key), lit: at == x.key,
                                   under: tray && y > edge + 4, cut: tray && !pulled && y > edge + 4 && y <= edge + 30, moving: moving,
                                   end: x.kind == .goal && x.key == ended))
            if let landing, row.face.end { row.face.sign = Self.springs(landing.at - landing.lands) }
            // (Back on the whole map its sign has gone into the road again.)
            if let shift, shift.turns, !p.F.mid, row.face.end { row.face.sign = shift.going }
            guard let shift, shift.drives else { return row }
            // (You drive on: the one done comes out behind you, and says so a moment later; the one after it grows on its way.)
            if fresh[x.key] != nil {
                if x.kind == .done { (row.size, seen.words) = (1, seen.words * shift.coming) }
                if x.kind == .next { (row.size, row.face.said, seen.date) = (1, shift.coming, shift.coming) }
            }
            row.face.seen = seen
            if x.kind == .next, let turn = p.shift?.turns[x.key] {
                let was = shift.was["step:\(x.key)"], same = was?.face.x?.name.lines == x.name.lines, dot = was?.face.seen.dot ?? 0
                row.face.turn = turn
                row.face.least = 9 / p.F.ring * dot
                row.face.said = same ? Self.mix(was?.face.seen.words ?? 0, 1, shift.coming) : shift.coming
                row.face.seen.date = Self.mix(was?.face.seen.date ?? 0, 1, shift.coming)
            }
            return row
        }
        func shows(_ s: Seen) -> Bool { s.dot >= 0.05 || s.words > 0.03 || s.some }
        // Every line there is, from the top of the map down: a step's answers as far as half way to the next ones, a finger's
        // height at the most.
        let heights = (p.ahead.indices.filter { shows(s.ahead[$0]) }.map { v.ahead[$0] } + [v.you]
            + p.behind.indices.filter { shows(s.behind[$0]) }.map { v.behind[$0] }).sorted()
        func room(_ y: Double) -> (Double, Double) {
            let over = heights.last { $0 < y }, under = heights.first { $0 > y }
            return (min(26, over.map { (y - $0) / 2 } ?? 26), min(26, under.map { ($0 - y) / 2 } ?? 26))
        }
        func step(_ x: Placed, _ y: Double, _ seen: Seen) -> RoadmapRow? {
            guard shows(seen) else { return nil }
            let (up, low) = room(y)
            // (What stands under its name is its too, as far as where the next line's room begins.)
            let gap = heights.first { $0 > y }.map { $0 - y } ?? .infinity
            let more = Double(x.name.lines.count - 1) * x.name.size * p.F.lead + (seen.small > 0.5 ? Double(x.small.count) * Layout.smallLead : 0)
            return row(x, y, .step(many: x.kind == .late && late > 1, up: up, low: low, words: min(low + more, gap - min(26, gap / 2))), seen)
        }
        var out: [RoadmapRow] = []
        for i in p.ahead.indices.reversed() {
            let x = p.ahead[i], y = v.ahead[i]
            switch x.kind {
            case .next:
                out.append(row(x, y, .next(tick: tasks[x.key] != nil), s.ahead[i]))
            case .goal:
                guard sight.contains(y), let me = signs.firstIndex(of: i) else { continue }
                let above = y - (me + 1 < signs.count ? v.ahead[signs[me + 1]] : -1e4), below = (me > 0 ? v.ahead[signs[me - 1]] : v.next) - y
                // From afar one goal's room begins where the last one's ends; nearer, the steps between them have theirs.
                let reach = Self.mix(64, 21, Self.between(z / 0.5, 0, 1))
                let mine = x.key == main
                out.append(row(x, y, .goal(tone: mine ? .ink : marked != nil ? .quiet : .soft, bold: mine,
                                           up: min(above / 2, reach), low: min(below / 2, reach + (p.F.phone ? 14 : 0))), s.ahead[i],
                               o: x.aside ? s.ahead[i].words : 1))
            default:
                guard sight.contains(y) else { continue }
                let turn = x.kind == .step ? p.shift?.turns[x.key] : nil
                if var line = step(x, y, s.ahead[i]) {
                    if turn != nil { line.o *= shift?.coming ?? 1 }
                    out.append(line)
                }
                // (It was the next one until you went back: its ring gets small again on the way to its place.)
                if let turn, let shift, var was = shift.was["next:\(x.key)"] {
                    was.y = y
                    was.face.turn = turn
                    was.face.least = 9 / p.F.ring * s.ahead[i].dot
                    (was.face.said, was.face.seen.date) = (shift.going, shift.going)
                    (was.face.moving, was.face.leaving) = (true, true)
                    out.append(was)
                }
            }
        }
        out.append(RoadmapRow(id: "you", y: v.you, o: there(p.F.ring), face: .init(what: .you, seen: Seen(words: 1, date: turned ? comes(0, shift!.coming) : 1))))
        for (i, m) in marks(p, v, world).enumerated() where sight.contains(m.y) && m.o > 0.02 {
            out.append(RoadmapRow(id: "mark:\(i)", y: m.y, o: m.o * 0.8, face: .init(what: .mark(m.name), seen: Seen(words: 1))))
        }
        for i in p.behind.indices {
            let x = p.behind[i], y = v.behind[i], seen = s.behind[i]
            guard sight.contains(y) else { continue }
            switch x.kind {
            case .won: out.append(row(x, y, .won(open: x.key == openGoal), seen))
            case .fold: if seen.words > 0.03 { out.append(row(x, y, .fold, seen, o: seen.words)) }
            default:
                guard let line = step(x, y, seen) else { continue }
                out.append(line)
            }
        }
        // What has just left its line goes as it was; ticked, or opened again, if that is why.
        for g in p.shift?.gone ?? [] {
            guard var gone = shift?.was[Self.id(g.x)], !out.contains(where: { $0.id == gone.id }) else { continue }
            gone.y = v.you - g.up.at(z)
            if let shift, shift.drives, g.x.kind == .next { (gone.face.said, gone.face.seen.date) = (shift.going, shift.going) }
            if let shift, shift.drives, g.x.kind == .done, fresh[g.x.key] != nil { (gone.face.seen.words, gone.face.seen.date) = (gone.face.seen.words * shift.going, shift.going) }
            gone.size = up(g.o)
            guard sight.contains(gone.y) else { continue }
            gone.o = g.x.kind == .fold || g.x.aside ? g.o * gone.face.seen.words : g.o
            gone.face.ticked = tasks[g.x.key].map { $0.done != (g.x.kind == .done) } ?? false
            // (Its day goes first: laid out another way, its place would be among the words.)
            if turned { gone.face.seen.date = 0 }
            gone.face.leaving = true
            gone.face.moving = true
            out.append(gone)
        }
        return out
    }

    /// The roads: every goal's in gray, the way you are on (or the one that is open) in ink over them, and what is behind you.
    private func roads(_ p: Plan, _ v: Layout.Look, _ world: RoadmapWorld) -> RoadmapDrawing {
        let signs = p.ahead.indices.filter { p.ahead[$0].kind == .goal }
        let wons = p.behind.indices.filter { p.behind[$0].kind == .won }
        /// How much of a goal's road shows: as much as of its name.
        func share(_ x: Placed) -> Double { x.aside ? seen[x.key]?.words ?? 0 : 1 }
        let ends = signs.map { RoadmapRoad.Sign(y: v.ahead[$0], planned: planned[p.ahead[$0].key] == true, o: share(p.ahead[$0])) }
        let fresh = p.shift?.fresh ?? [:], gone = p.shift?.gone ?? []
        func left(_ g: Layout.Shift.Gone) -> Double { v.you - g.up.at(z) }
        var out = RoadmapDrawing()
        // What stays has its road; what comes or goes does so with its own.
        out.behind = RoadmapRoad.behind(v, won: wons.filter { fresh[p.behind[$0].key] == nil }.map { v.behind[$0] }, tuck: true)
        let old = signs.indices.filter { fresh[p.ahead[signs[$0]].key] == nil }.map { ends[$0] }
        out.gray = RoadmapRoad.ahead(v, old, tuck: true)
        if p.shift != nil {
            let stay = old.filter { $0.o >= 1 }
            /// (A way goes back into the road it comes from, and comes out of it again.)
            func laid(_ o: Double) -> (o: Double, share: Double) { (min(1, o * 8), o) }
            for (i, sign) in zip(signs, ends) {
                guard let o = fresh[p.ahead[i].key] else { continue }
                let way = laid(comes(v.ahead[i] - v.you, o) * sign.o)
                out.gray += RoadmapRoad.ahead(v, sign, o: way.o, over: stay, tuck: true, share: way.share)
            }
            for i in wons {
                guard let o = fresh[p.behind[i].key] else { continue }
                let way = laid(comes(v.behind[i] - v.you, o))
                out.behind += RoadmapRoad.behind(v, won: v.behind[i], o: way.o, tuck: true, share: way.share)
            }
            for g in gone where g.x.kind == .goal {
                let way = laid(g.x.aside ? g.o * (shift?.was[Self.id(g.x)]?.face.seen.words ?? 0) : g.o)
                out.gray += RoadmapRoad.ahead(v, .init(y: left(g), planned: planned[g.x.key] == true), o: way.o, over: stay, tuck: true, share: way.share)
            }
            for g in gone where g.x.kind == .won {
                let way = laid(g.o)
                out.behind += RoadmapRoad.behind(v, won: left(g), o: way.o, tuck: true, share: way.share)
            }
        }
        /// Where a step done stands on the way it was done for: by its week from afar, on its own line from nearer.
        func stood(_ i: Int) -> Double {
            let x = p.behind[i]
            guard z < 1, x.key != cast?.last, let week = x.cast.week else { return v.behind[i] }
            return Self.mix(RoadmapRoad.weekY(p, v, ago: week), v.you + x.at.near, z)
        }
        /// A way in ink as it goes now (nil: its goal isn't there any more).
        func way(_ key: RoadmapDrawing.Way, _ part: Double) -> (edge: [RoadmapRoad.Shape], ink: [RoadmapRoad.Shape])? {
            let id: String, full: Bool
            switch key {
            case .lead(nil): return RoadmapRoad.to(v, ends, nil, share: part)
            case .came(let id):
                guard let i = wons.first(where: { p.behind[$0].key == id }) else { return nil }
                let steps = p.behind.indices.filter { p.behind[$0].kind == .done && p.behind[$0].cast.goal == id }
                return ([], RoadmapRoad.came(v, y: v.behind[i], steps: steps.map(stood), apart: true))
            // (Open, all of the way shows; else only the piece you are on, as long as it is looked at from afar.)
            case .lead(let one?): (id, full) = (one, false)
            case .open(let one): (id, full) = (one, !sheet || one == pointed)
            }
            guard let g = world.line(id)?.ahead, let me = signs.firstIndex(where: { p.ahead[$0].key == id }), share(p.ahead[signs[me]]) > 0.03 else { return nil }
            let own = p.ahead.indices.filter { p.ahead[$0].cast.goal == id && (p.ahead[$0].kind == .step || (p.ahead[$0].kind == .next && !g.ahead.isEmpty)) }
            return RoadmapRoad.to(v, ends, .init(
                i: me, own: own.map { .init(days: p.ahead[$0].cast.days ?? 0, y: v.ahead[$0]) },
                first: p.ahead[p.next].cast.goal == id && !g.ahead.isEmpty,
                empty: g.empty.map { .init(from: $0.from - world.now, to: $0.to.map { $0 - world.now }) },
                later: full ? 1 : min(1, max(0, v.z) * 2.5)), share: part)
        }
        ink(world)
        out.inks = inks.indices.map { i in
            let goal = inks[i].key.goal
            if let now = way(inks[i].key, inks[i].share) { (inks[i].last, inks[i].you) = (now, (p.F.X, v.you)) } else { inks[i].lost = true }
            inks[i].aside = goal.map { id in p.ahead.contains { $0.key == id && $0.aside } } ?? false
            let one = inks[i]
            // (It comes with the name of its goal, and goes with it.)
            let come = one.aside ? 1 : goal.map { id in
                fresh[id] ?? gone.first { $0.x.key == id }?.o ?? ((p.ahead + p.behind).contains { $0.key == id } ? 1 : 0)
            } ?? 1
            return .init(key: one.key, o: one.o * come, edge: one.last.edge, ink: one.last.ink, over: p.F.X - one.you.x, down: v.you - one.you.y)
        }
        if case .week(let first)? = open, v.z < 0.3, let ago = weeks.firstIndex(where: { $0.first == first }) {
            let y = RoadmapRoad.weekY(p, v, ago: ago)
            out.week = (CGPoint(x: p.F.X, y: y), v.gone(y) / 2 + 1)
        }
        func won(_ id: String, _ y: Double, _ o: Double) -> RoadmapDrawing.Won {
            .init(at: CGPoint(x: RoadmapRoad.wonAt(p.F), y: y), o: o, open: id == openGoal)
        }
        out.won = wons.map { i in
            let y = v.behind[i]
            return won(p.behind[i].key, y, (fresh[p.behind[i].key].map { comes(y - v.you, $0) } ?? 1) * there(y - v.you, p.behind[i]))
        } + gone.filter { $0.x.kind == .won }.map { won($0.x.key, left($0), $0.o) }
        out.wonSize = p.F.phone ? 8 : 8.5
        out.you = CGPoint(x: p.F.X, y: v.you)
        out.ring = p.F.ring
        out.marks = marks(p, v, world).map { (CGPoint(x: p.F.X + v.aside($0.y) - v.road($0.y) / 2 - 5, y: $0.y), $0.o) }
        out.lean = lean
        // (Driving off you are a little ahead of the road under you, and let it catch up.)
        if let shift, shift.drives { out.lift = -7 * sin(.pi * Self.between(shift.at / shift.pace.time, 0, 1)) }
        if let growth, let start = growth.start, let clock = steered?.now { out.size = Self.springs(clock - start + 0.06) } else if growth != nil { out.size = 0.3 }
        if let landing, let i = signs.first(where: { p.ahead[$0].key == ended }) {
            // (From under the sign, once that is there.)
            let t = (landing.at - landing.lands - 0.09) / 0.66
            if t > 0, t < 1 { out.ripple = (CGPoint(x: p.F.X, y: v.ahead[i]), RoadmapRow.end * (0.8 + 2 * (1 - pow(1 - t, 3))), 0.17 * pow(1 - t, 1.6)) }
        }
        return out
    }

    /// The months along a route, as a road has its stones: the height where each begins, and its name. Between two of them the
    /// road is as long as it is for its days; where a line stands, none does.
    private func marks(_ p: Plan, _ v: Layout.Look, _ world: RoadmapWorld) -> [(y: Double, o: Double, name: String)] {
        guard p.F.route > 0.02, let goal = p.ahead.last(where: { $0.kind == .goal }) else { return [] }
        var lines = [(day: 0, y: v.you)]
        for (i, x) in p.ahead.enumerated() { if let day = x.cast.days, day >= lines.last!.day { lines.append((day, v.ahead[i])) } }
        guard let end = lines.last, end.day > 20 else { return [] }
        let signs = [v.you] + v.ahead
        var months: [(n: Int, y: Double, month: Int, year: Int)] = []
        var day = DayKey(ordinal: world.now).startOfMonth
        while true {
            day = day.addingMonths(1)
            let n = day.ordinal - world.now
            guard n < end.day, months.count < 120 else { break }
            guard n > 0, let b = lines.firstIndex(where: { $0.day >= n }), b > 0 else { continue }
            let (from, to) = (lines[b - 1], lines[b]), (a, z) = (Layout.reach(from.day), Layout.reach(to.day))
            months.append((n, Self.mix(from.y, to.y, z > a ? (Layout.reach(n) - a) / (z - a) : 0), day.month, day.year))
        }
        // (As many of them as there is room for: every one, else every second, third or sixth, or the years.)
        let step = [1, 2, 3, 6, 12].first { step in
            let some = months.filter { ($0.month - 1) % step == 0 }
            return zip(some, some.dropFirst()).allSatisfy { $0.y - $1.y >= 40 }
        } ?? 12
        return months.filter { ($0.month - 1) % step == 0 }.map { m in
            let name = Dates.months[m.month - 1] + (m.month == 1 && m.n > 60 ? " \(m.year)" : "")
            let air = signs.reduce(Double.infinity) { min($0, abs($1 - m.y)) }
            let here = name == goal.cast.date ? 0 : Self.smooth(air, 26, 29) * p.F.route
            return (m.y, here * comes(m.y - v.you, 1) * there(m.y - v.you), name)
        }
    }

    /// Which ways are in ink now; another one fades in over the last, which goes once it is there.
    private func ink(_ world: RoadmapWorld) {
        let lead = RoadmapDrawing.Way.lead(RoadmapCast.lead(world).goal?.id)
        let want: [RoadmapDrawing.Way] = switch world.line(marked) {
        case .ahead(let g)?: [.open(g.id)]
        case .reached(let r)?: [lead, .came(r.id)]
        case nil: [lead]
        }
        let first = inks.isEmpty
        var changed = false
        // (The way to the goal that is opened is in ink already when it is the one you are on. It stays.)
        if let key = want.first, let goal = key.goal, !inks.contains(where: { $0.key == key }),
           let i = inks.firstIndex(where: { $0.on && $0.key.goal == goal }) { inks[i].key = key }
        for i in inks.indices where inks[i].on != want.contains(inks[i].key) {
            inks[i].on.toggle()
            inks[i].since = nil
            (inks[i].from, inks[i].had, inks[i].lost) = (inks[i].o, inks[i].share, false)
            changed = true
        }
        for key in want where !inks.contains(where: { $0.key == key }) {
            let there = first || still
            inks.append(Ink(key: key, on: true, from: there ? 1 : 0, o: there ? 1 : 0, share: there ? 1 : 0, had: there ? 1 : 0))
            changed = changed || !there
        }
        if still { inks.removeAll { !$0.on } } else if changed { run() }
    }
}
