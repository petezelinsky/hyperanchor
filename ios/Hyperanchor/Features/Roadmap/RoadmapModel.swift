import QuartzCore
import SwiftUI

/// The Roadmap on screen (the board's `Component`): the road, the view of it and how it moves, what is pointed at and
/// what is open, and the motion that tells what just happened. The canvas, the scroller, the marker and the panel read
/// it; the page feeds it the stores and the sizes of what lies over the map.
@MainActor
@Observable
final class RoadmapModel {
    /// The panel on iPad: 340 points and its margin (the board's `DRAWER`).
    static let drawer = 352.0

    // MARK: The road

    /// Built off the main thread from what the stores hold; nil until the first one is ready.
    private(set) var world: RoadmapWorld?
    /// A new number for each new world.
    private(set) var worldID = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var building: Task<Void, Never>?

    // MARK: The map, and what lies over it

    /// The map: under the page's bars, down to the bottom edge.
    private(set) var size: CGSize = .zero
    private(set) var view: RoadmapView?
    /// The next step with its pill, and the period switch, where they stand on the map.
    private(set) var stack: CGRect = .zero
    private(set) var switcher: CGRect = .zero
    /// iPhone: how much of the map the panel's sheet covers, from the bottom.
    private(set) var sheet: Double = 0
    /// A narrow iPad: how far the road has moved over (0…1) to stay in sight beside the open panel.
    private(set) var room: Double = 0
    /// iPhone (and a narrow window): the panel is a sheet; names are fitted; a finger reaches further.
    var phone = false
    /// The map's words against the board's size (Dynamic Type).
    var textScale = 1.0
    var reduceMotion = false
    var weekStart = 1

    // MARK: What is pointed at, and what is open

    private(set) var hover: RoadmapPick?
    private(set) var hoverFromRule = false
    private(set) var selected: RoadmapPick?

    // MARK: Motion

    /// Arriving: the road grows up from where you are, 0…1 (nil: grown).
    private(set) var grow: Double?
    /// After a step is done: where you stand on your way to your new place.
    private(set) var moving: Double?
    /// The light running up a strand: now and then from you to your next step's goal; brighter after a step is done.
    private(set) var lit: RoadmapScene.Lit?
    /// Counts the steps done here: the marker's ripple and the card's new words follow it.
    private(set) var bump = 0
    /// The period the zoom shows (the switch's thumb): 1 a week, 2 a month, 3 a year.
    private(set) var band = 3
    /// The map is being dragged, or is still moving after it.
    private(set) var dragging = false

    /// The view hasn't been moved since it was framed: a new road frames it again.
    @ObservationIgnored private var framed = true
    @ObservationIgnored private var flight: Flight?
    @ObservationIgnored private var growStart: CFTimeInterval?
    @ObservationIgnored private var hopping: Hop?
    @ObservationIgnored private var pendingHop: (from: Double, goal: String?)?
    @ObservationIgnored private var flowing: (start: CFTimeInterval, goal: String?)?
    @ObservationIgnored private var roomShift: (from: Double, to: Double, start: CFTimeInterval)?
    @ObservationIgnored private var pinchAnchor: (t: Double, z: Double)?
    @ObservationIgnored private lazy var ticker = RoadmapTicker { [weak self] time in self?.frame(time) }
    @ObservationIgnored private var cachedScene: (key: SceneKey, scene: RoadmapScene)?
    @ObservationIgnored private var placed: (span: String, away: Bool)?

    /// The scroll view the map moves with.
    @ObservationIgnored weak var scroller: RoadmapScrollView?
    /// Tells the bar the days in view and whether today is among them.
    @ObservationIgnored var onPlace: ((String, Bool) -> Void)?

    private struct Flight {
        var from: RoadmapView
        var to: RoadmapView
        var start: CFTimeInterval
        var duration: Double
    }

    private struct Hop {
        var from: Double
        var to: Double
        var goal: String?
        var start: CFTimeInterval
    }

    // MARK: Building the road

    /// Builds the road from what the stores hold, off the main thread; the newest build wins.
    func rebuild(_ source: RoadmapWorld.Source) {
        generation += 1
        let number = generation
        building?.cancel()
        building = Task.detached(priority: .userInitiated) { [weak self] in
            let next = RoadmapWorld(source)
            guard !Task.isCancelled else { return }
            await self?.arrive(next, number)
        }
    }

    private func arrive(_ next: RoadmapWorld, _ number: Int) {
        guard number == generation else { return }
        let old = world
        world = next
        worldID += 1
        cachedScene = nil
        if let camera {
            if let old, let view {
                if framed, old.last != next.last || old.T0 != next.T0 {
                    fly(camera.frame(.year), seconds: grow == nil ? 0.42 : 0, keepFramed: true)
                } else if old.T0 != next.T0 {
                    // The road starts elsewhere: everything stays where it was on the map.
                    setView(RoadmapView(z: view.z, cy: view.cy + Double(next.T0 - old.T0)), push: true)
                }
            } else if view == nil {
                setView(camera.frame(.year), push: true)
                sprout()
            }
        }
        if let hop = pendingHop {
            pendingHop = nil
            if !reduceMotion {
                hopping = Hop(from: hop.from, to: next.nowT, goal: hop.goal, start: CACurrentMediaTime())
                ticker.run(ambient: false)
            }
        }
        if case .goal(let id)? = selected, next.goals[id] == nil { close() }      // the goal is gone
    }

    // MARK: Sizes

    func setSize(_ new: CGSize) {
        guard new.width > 0, new.height > 0, new != size else { return }
        let before = camera
        size = new
        cachedScene = nil
        guard let camera else { return }
        if let view, let before, !framed {
            // The moment in the middle stays in the middle.
            setView(camera.put(before.t(atY: before.vh / 2, in: view), atY: new.height / 2, z: view.z), push: true)
        } else {
            let first = view == nil
            setView(camera.frame(.year), push: true)
            if first { sprout() }
        }
    }

    func setStack(_ rect: CGRect) {
        guard abs(rect.minX - stack.minX) > 0.5 || abs(rect.maxY - stack.maxY) > 0.5 || abs(rect.width - stack.width) > 0.5 else { return }
        let first = stack == .zero
        stack = rect
        if first, framed, let camera { setView(camera.frame(.year), push: true) }      // the road's end goes under it
    }

    func setSwitcher(_ rect: CGRect) {
        guard abs(rect.minY - switcher.minY) > 0.5 || abs(rect.maxX - switcher.maxX) > 0.5 else { return }
        switcher = rect
    }

    func setSheet(_ height: Double) {
        guard abs(height - sheet) > 0.5 else { return }
        sheet = height
    }

    // MARK: The camera

    /// The views of the road at this size.
    var camera: RoadmapCamera? {
        guard let world, size.height > 0 else { return nil }
        var c = RoadmapCamera(world: world, vh: size.height)
        // The road's far end stays below the next step and its pill.
        c.top = stack == .zero ? 178 : max(120, stack.maxY + 46)
        if phone {
            // A phone's map is short: you stand lower, and the year comes as close as it must for the goals to show.
            c.below = RoadmapWorld.clamp(size.height * 0.28, 140, 250)
            c.yearMin = RoadmapWorld.clamp(1.6 * (size.height - c.below - c.top) / 416, 0.8, 1.6)
        }
        return c
    }

    /// The width the road is drawn in: the map's, less the panel when it has to make room for it.
    var sceneWidth: Double { size.width - Self.drawer * room }

    /// The open panel covers the right side of the map (iPad, where it leaves the road in sight).
    private var sceneInset: Double { !phone && selected != nil && !needsRoom ? Self.drawer : 0 }

    /// A narrow iPad: the panel would cover the road where it stands, so the road moves over.
    private var needsRoom: Bool { !phone && (size.width - Self.drawer) - RoadmapScene.trunkX(size.width) < 200 }

    // MARK: The frame

    private struct SceneKey: Equatable {
        var world: Int
        var size: CGSize
        var width: Double
        var view: RoadmapView
        var hover: RoadmapPick?
        var hoverFromRule: Bool
        var selected: RoadmapPick?
        var stack: CGRect
        var switcher: CGRect
        var inset: Double
        var sheet: Double
        var moving: Double?
        var grow: Double?
        var lit: RoadmapScene.Lit?
        var phone: Bool
        var textScale: Double
        var weekStart: Int
    }

    /// What the map shows now: made once for each change of the view or of what is on it.
    var scene: RoadmapScene {
        guard let world, let view, size.width > 0 else { return RoadmapScene() }
        let key = SceneKey(world: worldID, size: size, width: sceneWidth, view: view, hover: hover, hoverFromRule: hoverFromRule,
                           selected: selected, stack: stack, switcher: switcher, inset: sceneInset, sheet: sheet, moving: moving, grow: grow,
                           lit: lit, phone: phone, textScale: textScale, weekStart: weekStart)
        if let cachedScene, cachedScene.key == key { return cachedScene.scene }
        var blocks: [CGRect] = []
        if stack != .zero { blocks.append(CGRect(x: stack.minX - 14, y: 0, width: stack.width + 28, height: stack.maxY + 10)) }
        if switcher != .zero { blocks.append(CGRect(x: 0, y: switcher.minY - 10, width: switcher.maxX + 14, height: size.height)) }
        if key.inset > 1 { blocks.append(CGRect(x: key.width - key.inset - 4, y: 0, width: key.inset + 4, height: size.height)) }
        let reachScale = phone ? RoadmapWorld.clamp((key.width - 200) / 270, 0.55, 1) : 1
        let switchTop = switcher == .zero ? size.height - 52 : switcher.minY
        let made = RoadmapScene(RoadmapScene.Input(
            world: world, width: key.width, height: size.height, view: view, hover: hover, hoverFromRule: hoverFromRule,
            selected: selected, blocks: blocks, inset: key.inset, now: moving, grow: grow, lit: lit, reachScale: reachScale,
            ruleTop: max(60, stack.maxY + 18), ruleBottom: max(80, size.height - switchTop + 28, phone ? sheet + 40 : 0),
            textScale: textScale, fitNames: phone, measure: { RoadmapText.shared.width($0, $1) }))
        cachedScene = (key, made)
        return made
    }

    // MARK: Moving

    /// The map moved with the finger (or is still moving after it): `cy` straight from the scroll view.
    func scrolled(toCY cy: Double) {
        guard let view else { return }
        setView(RoadmapView(z: view.z, cy: cy), push: false)
    }

    func dragBegan() {
        stopFlight()
        framed = false
        dragging = true
        setHover(nil)
    }

    func dragEnded() { dragging = false }

    /// A finger came down on the map: whatever was flying stops where it is (the board's `stop`).
    func touched() {
        stopFlight()
    }

    func pinchBegan(atY y: Double) {
        guard let view, let camera else { return }
        stopFlight()
        framed = false
        setHover(nil)
        pinchAnchor = (camera.t(atY: y, in: view), view.z)
    }

    /// Closer or further, around the fingers: the moment under them stays under them.
    func pinched(_ scale: Double, atY y: Double) {
        guard let anchor = pinchAnchor, let camera else { return }
        let z = RoadmapWorld.clamp(anchor.z * scale, camera.zMin, RoadmapCamera.zMax)
        setView(camera.put(anchor.t, atY: y, z: z), push: true)
    }

    func pinchEnded() { pinchAnchor = nil }

    /// The switch: Week, Month or Year.
    func preset(_ p: RoadmapCamera.Preset) {
        guard let view, let camera else { return }
        fly(camera.preset(p, from: view), keepFramed: p == .year)
    }

    /// The bar's arrows: earlier or later, by what the zoom shows.
    func step(_ direction: Int) {
        guard let view, let camera else { return }
        fly(camera.step(direction, from: view), seconds: 0.42)
    }

    /// Back to today: the year ahead.
    func backToToday() {
        guard let camera else { return }
        fly(camera.frame(.year), keepFramed: true)
    }

    /// The next step's card: close up around today.
    func comeNear() {
        guard let camera else { return }
        fly(camera.frame(.week))
    }

    /// Two fingers tapped: further out, as far as the whole path (the board's `zoomBy(0.5)`).
    func zoomOut() {
        guard let view, let camera else { return }
        let z = view.z * 0.5
        if z <= camera.zMin * 1.02 { fly(camera.frame(.all), seconds: 0.42); return }
        fly(camera.zoom(to: z, atY: camera.seesNow(view) ?? size.height / 2, from: view), seconds: 0.32)
    }

    /// A double tap off the road: closer, around it (the board's `twice`).
    func zoomIn(at p: CGPoint) {
        guard let view, let camera, pick(at: p, finger: true) == nil else { return }
        fly(camera.zoom(to: view.z * 2, atY: p.y, from: view), seconds: 0.32)
    }

    private func fly(_ target: RoadmapView, seconds: Double = 0.56, keepFramed: Bool = false) {
        guard let view, let camera else { return }
        framed = keepFramed
        stopFlight()
        setHover(nil)
        let to = camera.hold(target)
        if reduceMotion || seconds == 0 || to == view {
            setView(to, push: true)
            return
        }
        scroller?.halt()
        flight = Flight(from: view, to: to, start: CACurrentMediaTime(), duration: seconds)
        ticker.run(ambient: false)
    }

    private func stopFlight() {
        flight = nil
    }

    private func setView(_ v: RoadmapView, push: Bool) {
        if v != view { view = v }
        let b = RoadmapCamera.band(v.z)
        if b != band { band = b }
        if push { scroller?.show() }
        tellBar()
    }

    /// The bar says the days in view, and offers the way back when today is out of sight.
    private func tellBar() {
        guard let view, let camera, let world else { return }
        let a = RoadmapWorld.clamp(camera.t(atY: size.height, in: view), Double(world.T0), Double(world.END))
        let b = RoadmapWorld.clamp(camera.t(atY: 0, in: view), Double(world.T0), Double(world.END))
        let now = (span: RoadmapWords.range(a, b, today: world.NOW), away: camera.seesNow(view) == nil)
        if placed?.span != now.span || placed?.away != now.away {
            placed = now
            onPlace?(now.span, now.away)
        }
    }

    // MARK: Pointing and opening

    /// What a point of the map belongs to. A finger reaches further than a pointer.
    func pick(at p: CGPoint, finger: Bool) -> RoadmapPick? {
        guard let view, let camera, p.x <= sceneWidth else { return nil }
        return scene.pick(p, camera: camera, view: view, width: sceneWidth, inset: sceneInset, grown: grow == nil,
                          reach: finger ? .finger : .pointer)
    }

    /// A tap: it opens what it lands on (the board's `enter`); the same thing again closes it.
    func tap(at p: CGPoint, finger: Bool) {
        stopFlight()
        guard let h = pick(at: p, finger: finger) else { return }
        open(h)
    }

    /// A pointer over the map (iPad): what it is over steps forward.
    func pointer(at p: CGPoint?) {
        guard !dragging, pinchAnchor == nil else { return }
        guard let p, let h = pick(at: p, finger: false) else { setHover(nil); return }
        setHover(h, fromRule: scene.rules.contains { $0.rect.contains(p) })
    }

    private func setHover(_ h: RoadmapPick?, fromRule: Bool = false) {
        if hover != h { hover = h }
        if hoverFromRule != fromRule { hoverFromRule = fromRule }
    }

    func open(_ pick: RoadmapPick, quiet: Bool = false) {
        if selected == pick { close(); return }
        let wasOpen = selected != nil
        selected = pick
        setHover(nil)
        if !wasOpen && needsRoom { slideRoom(to: 1) }
        reveal(pick, quiet: quiet)
    }

    func close() {
        guard selected != nil else { return }
        selected = nil
        setHover(nil)
        if room > 0 || roomShift != nil { slideRoom(to: 0) }
    }

    /// The panel's ‹ and ›: the goal or the stretch before or after.
    func shift(_ direction: Int) {
        guard let selected, let world, let next = RoadmapPanel.shift(selected, by: direction, world: world) else { return }
        self.selected = next
        reveal(next, quiet: false)
    }

    func canShift(_ direction: Int) -> Bool {
        guard let selected, let world else { return false }
        return RoadmapPanel.canShift(selected, by: direction, world: world)
    }

    /// The panel lies over the empty side of the map (or, on iPhone, over its lower part), so the road stays where it
    /// is: only when what was opened is out of sight does the map move, at the same zoom, as far as it takes.
    private func reveal(_ pick: RoadmapPick, quiet: Bool) {
        guard let world, let view, let camera else { return }
        let top = max(150, stack.maxY + 18)
        let bottom = max(top + 80, size.height - 70 - (phone ? sheetEstimate : 0))
        var a: Double, b: Double
        switch pick {
        case .goal(let id):
            guard let tip = world.strands.first(where: { $0.goal == id })?.tip ?? world.reached.first(where: { $0.goal == id })?.tip else { return }
            a = tip
            b = tip
        case .stretch(let s):
            a = Double(max(s.a, world.T0))
            b = Double(min(s.b, world.END))
        }
        let ya = camera.y(b, in: view), yb = camera.y(a, in: view)
        var dy = 0.0
        if yb - ya > bottom - top {
            if ya > bottom - 60 || yb < top + 60 { dy = (top + bottom) / 2 - (ya + yb) / 2 }
        } else if ya < top {
            dy = top - ya
        } else if yb > bottom {
            dy = bottom - yb
        }
        guard abs(dy) >= 1 else { return }
        fly(RoadmapView(z: view.z, cy: view.cy - dy / view.z), seconds: quiet ? 0 : 0.42)
    }

    /// iPhone: the sheet comes up to half the screen first; until it has said how tall it is, count on that.
    private var sheetEstimate: Double { sheet > 0 ? min(sheet, size.height * 0.55) : size.height * 0.5 }

    // MARK: A step done

    /// The next step was ticked off on the card: you move along the line once the road has it, the circle you pass
    /// fills, and light runs on to its goal.
    func stepDone(goal: String?) {
        pendingHop = (moving ?? world?.nowT ?? 0, goal)
        bump += 1
    }

    // MARK: Motion

    /// Arriving: the road grows up from where you are.
    private func sprout() {
        guard !reduceMotion else { return }
        growStart = CACurrentMediaTime()
        grow = 0
        ticker.run(ambient: false)
    }

    /// Now and then a little light runs up the line from you to the goal of your next step: where you are going.
    func pulse() {
        guard !reduceMotion, flight == nil, hopping == nil, growStart == nil, flowing == nil, !dragging, pinchAnchor == nil, hover == nil,
              let world, let view, let camera, camera.seesNow(view) != nil else { return }
        flowing = (CACurrentMediaTime(), world.nextStep()?.goal)
        ticker.run(ambient: true)
    }

    private func slideRoom(to target: Double) {
        if reduceMotion {
            roomShift = nil
            room = target
            return
        }
        roomShift = (room, target, CACurrentMediaTime())
        ticker.run(ambient: false)
    }

    /// One frame of whatever is moving.
    private func frame(_ time: CFTimeInterval) {
        var running = false, fast = false
        if let f = flight {
            let k = min(1, (time - f.start) / f.duration)
            if k >= 1 { flight = nil }
            setView(RoadmapCamera.flight(from: f.from, to: f.to, k: k), push: true)
            if k < 1 { running = true; fast = true }
        }
        if let start = growStart {
            let k = min(1, (time - start) / 1.3)
            grow = k < 1 ? k : nil
            if k < 1 { running = true; fast = true } else { growStart = nil }
        }
        if let shift = roomShift {
            let k = min(1, (time - shift.start) / 0.38)
            room = shift.from + (shift.to - shift.from) * RoadmapMotion.panel(k)
            if k < 1 { running = true; fast = true } else { roomShift = nil }
        }
        var hopLight: RoadmapScene.Lit?
        if let h = hopping {
            let k = min(1, (time - h.start) / 1.25)
            if k < 1 {
                // A step forward you can see from any distance, then you settle.
                let e = 1 - pow(1 - min(1, k * 2.2), 3), u = min(1, k * 1.4)
                let hop = 10 * sin(Double.pi * u) * (1 - u) * 1.6 / (view?.z ?? 1)
                moving = h.from + (h.to - h.from) * e + hop
                hopLight = RoadmapScene.Lit(goal: h.goal, k: k, strong: true)
                running = true
                fast = true
            } else {
                hopping = nil
                moving = nil
            }
        }
        var flowLight: RoadmapScene.Lit?
        if let f = flowing {
            let k = (time - f.start) / 1.7
            if k >= 1 || flight != nil || hopping != nil || dragging {
                flowing = nil
            } else {
                flowLight = RoadmapScene.Lit(goal: f.goal, k: k)
                running = true
            }
        }
        let light = hopLight ?? flowLight
        if light != lit { lit = light }
        if running { ticker.run(ambient: !fast) } else { ticker.stop() }
    }

    /// The page went away: nothing keeps moving.
    func stop() {
        flight = nil
        growStart = nil
        grow = nil
        hopping = nil
        moving = nil
        flowing = nil
        lit = nil
        if let shift = roomShift { room = shift.to }
        roomShift = nil
        ticker.stop()
    }
}

/// The page's own curves.
enum RoadmapMotion {
    /// The panel sliding in: `cubic-bezier(.22, 1, .36, 1)`.
    static func panel(_ k: Double) -> Double { CubicCurve(x1: 0.22, y1: 1, x2: 0.36, y2: 1).value(at: k) }
    static var panelAnimation: Animation { .timingCurve(0.22, 1, 0.36, 1, duration: 0.38) }
}

extension CubicCurve {
    /// The curve's progress at `x` (0…1) of the time, as CSS's `cubic-bezier` gives it.
    func value(at x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        func bez(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
        }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 {
            t = (lo + hi) / 2
            if bez(t, Double(x1), Double(x2)) < x { lo = t } else { hi = t }
        }
        return bez(t, Double(y1), Double(y2))
    }
}

/// The display's beat for the map's motion: as fast as the screen goes while the map flies, slower for the light that
/// runs now and then. Stops when nothing moves.
@MainActor
final class RoadmapTicker: NSObject {
    private var link: CADisplayLink?
    private var ambient = false
    private let tick: (CFTimeInterval) -> Void

    init(_ tick: @escaping (CFTimeInterval) -> Void) {
        self.tick = tick
    }

    func run(ambient: Bool) {
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(step(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
            self.ambient = !ambient
        }
        if self.ambient != ambient {
            self.ambient = ambient
            link?.preferredFrameRateRange = ambient ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                                                    : CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        tick(link.targetTimestamp)
    }
}
