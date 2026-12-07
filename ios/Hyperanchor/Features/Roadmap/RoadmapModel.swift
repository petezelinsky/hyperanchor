import QuartzCore
import SwiftUI

/// The Roadmap on screen (the web's `MapEngine`, with what `RoadmapView` keeps): the road, the view of it and how it
/// moves, what is pointed at and what is open, and the motion that tells what just happened. The canvas, the scroller,
/// the marker and the panel read it; the screen feeds it the stores and the sizes of what lies over the map.
@MainActor
@Observable
final class RoadmapModel {
    /// The panel on iPad: 340 points and its margin (`DRAWER`).
    static let drawer = 352.0
    /// About how tall the card for a stretch under the pointer is (`CARD_H`).
    static let cardHeight = 86.0

    // MARK: The road

    /// Built off the main thread from what the stores hold; nil until the first one is ready.
    private(set) var world: RoadmapWorld?
    @ObservationIgnored private var worldID = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var building: Task<Void, Never>?

    // MARK: The map, and what lies over it

    /// The map: under the page's bars, down to the bottom edge.
    private(set) var size: CGSize = .zero
    private(set) var view: RoadmapView?
    /// The next step with its pill, where they stand on the map.
    private(set) var stack: CGRect = .zero
    /// iPhone: how much of the map the panel's sheet covers from the bottom edge at its first height (pulled up, it covers
    /// the whole map; what it covered before is kept). 0 until the sheet has shown.
    private(set) var sheet: Double = 0
    /// The panel is a sheet (iPhone, a narrow window) rather than a side of the map.
    private(set) var compact = false
    /// The map's words against the web's sizes (Dynamic Type).
    private(set) var textScale = 1.0
    var reduceMotion = false

    // MARK: What is pointed at, and what is open

    private(set) var hover: RoadmapPick?
    /// What the pointer is on is a word of the ruler.
    private(set) var hoverFromRule = false
    private(set) var selected: RoadmapPick?

    // MARK: Motion

    /// Arriving: the road grows up from where you are, 0…1 (nil: grown).
    private(set) var grow: Double?
    /// After a step of today is done (or undone): where you stand on your way to your new place.
    private(set) var moving: Double?
    /// The light running up a strand: now and then from you to your next step's goal; brighter after a step is done.
    private(set) var lit: RoadmapScene.Lit?

    /// The scale the map is at, as the bar last heard it (`told`).
    private(set) var scale: RoadmapCamera.Scale = .year

    /// The person has moved the map since it was framed: a new size keeps the moment in the middle, not the frame.
    @ObservationIgnored private var touched = false
    @ObservationIgnored private var dragging = false
    @ObservationIgnored private var pinch: (t: Double, z: Double)?
    @ObservationIgnored private var flight: Flight?
    @ObservationIgnored private var growStart: CFTimeInterval?
    @ObservationIgnored private var hop: Hop?
    @ObservationIgnored private var flow: (start: CFTimeInterval, goal: String?)?
    @ObservationIgnored private var beat: Task<Void, Never>?
    @ObservationIgnored private lazy var ticker = RoadmapTicker { [weak self] time in self?.frame(time) }
    @ObservationIgnored private var cachedScene: (key: SceneKey, scene: RoadmapScene)?
    @ObservationIgnored private var said: (span: String, away: Bool)?

    /// The scroll view the map moves with.
    @ObservationIgnored weak var scroller: RoadmapScrollView?
    /// Tells the bar the days in view, and whether today is out of sight.
    @ObservationIgnored var onSpan: (@MainActor (String, Bool) -> Void)?
    /// Tells the bar's switch the scale a zoom of the person's own came nearest.
    @ObservationIgnored var onScale: (@MainActor (RoadmapCamera.Scale) -> Void)?

    private struct Flight {
        var from: RoadmapView
        var to: RoadmapView
        var start: CFTimeInterval
        var duration: Double
    }

    private struct Hop {
        var from: Double
        var to: Double
        var done: Bool
        var goal: String?
        var start: CFTimeInterval
    }

    init(scale: RoadmapCamera.Scale) {
        self.scale = scale
    }

    /// The scale the bar is at, before the map is first drawn.
    func adopt(_ s: RoadmapCamera.Scale) {
        if view == nil { scale = s }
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

    /// A new road: the moment in the middle stays there; a step of today done (or undone) moves you along the line,
    /// and a light runs on to its goal (`setWorld`).
    private func arrive(_ next: RoadmapWorld, _ number: Int) {
        guard number == generation else { return }
        let old = world
        let keep = camera.flatMap { c in view.map { c.t(atY: c.vh / 2, in: $0) } }
        let fromNow = moving ?? old?.nowT
        world = next
        worldID += 1
        cachedScene = nil
        if case .goal(let id)? = selected, next.goals[id] == nil { selected = nil }      // the goal is gone
        guard let camera else { return }
        guard let view, let keep else { return born() }
        setView(camera.put(keep, atY: camera.vh / 2, z: view.z), push: true)
        if let old, let fromNow, old.NOW == next.NOW, abs(old.nowT - next.nowT) > 1e-6, !reduceMotion {
            let done = next.day(next.NOW).done > old.day(old.NOW).done
            let goal: String? = if case .task(let item)? = next.next { item.goal } else { next.dest?.goal }
            hop = Hop(from: fromNow, to: next.nowT, done: done, goal: goal, start: CACurrentMediaTime())
            ticker.run(ambient: false)
        }
    }

    /// The first view: the scale the bar is at, and the road growing up from you.
    private func born() {
        guard let camera else { return }
        setView(camera.frame(scale), push: true)
        if !reduceMotion {
            growStart = CACurrentMediaTime()
            grow = 0
            ticker.run(ambient: false)
        }
    }

    // MARK: Sizes

    func setSize(_ new: CGSize) {
        guard new.width > 0, new.height > 0, new != size else { return }
        let keep = camera.flatMap { c in view.map { c.t(atY: c.vh / 2, in: $0) } }
        size = new
        cachedScene = nil
        guard let camera, let world else { return }
        guard let view else { return born() }
        // untouched, the view keeps its frame; moved, it keeps the moment in the middle
        setView(touched || keep == nil ? camera.put(keep ?? world.nowT, atY: new.height / 2, z: view.z) : camera.frame(scale), push: true)
    }

    /// Where the next step and its pill stand. Before the map is moved, the road's far end makes room under them.
    func setStack(_ rect: CGRect) {
        guard abs(rect.minX - stack.minX) > 0.5 || abs(rect.minY - stack.minY) > 0.5 || abs(rect.width - stack.width) > 0.5
                || abs(rect.height - stack.height) > 0.5 else { return }
        let reframe = abs(rect.maxY - stack.maxY) > 0.5 && !touched && flight == nil
        stack = rect
        if reframe, view != nil, let camera { setView(camera.frame(scale), push: true) }
    }

    /// The sheet's height down to the screen's bottom edge, as it changes.
    func setSheet(_ height: Double) {
        guard height < size.height - 40, abs(height - sheet) > 0.5 else { return }
        sheet = height
    }

    func setLayout(compact: Bool, textScale: Double) {
        if compact != self.compact { self.compact = compact }
        if abs(textScale - self.textScale) > 0.001 { self.textScale = textScale }
    }

    // MARK: The camera

    /// How far down the next step and its pill reach, with a margin: the road's far end stays clear of them (`topClear`).
    private var topClear: Double { stack == .zero ? 178 : max(96, stack.maxY + 28) }

    /// The views of the road at this size.
    var camera: RoadmapCamera? {
        guard let world, size.height > 0 else { return nil }
        var c = RoadmapCamera(world: world, vh: size.height)
        c.top = topClear
        return c
    }

    /// The width the open panel takes at the map's right edge (iPad).
    var inset: Double { !compact && selected != nil ? Self.drawer : 0 }

    /// iPhone: how much of the map the open sheet covers; until it has said, about two thirds (half the screen, the bar
    /// taking the top of it).
    private var sheetCover: Double {
        guard compact, selected != nil else { return 0 }
        return sheet > 0 ? sheet : size.height * 2 / 3
    }

    // MARK: The frame

    private struct SceneKey: Equatable {
        var world: Int
        var size: CGSize
        var view: RoadmapView
        var hover: RoadmapPick?
        var hoverFromRule: Bool
        var selected: RoadmapPick?
        var stack: CGRect
        var inset: Double
        var cover: Double
        var moving: Double?
        var grow: Double?
        var lit: RoadmapScene.Lit?
        var textScale: Double
        var weekStart: Int
    }

    /// What the map shows now: made once for each change of the view or of what is on it.
    var scene: RoadmapScene {
        guard let world, let view, size.width > 0 else { return RoadmapScene() }
        let key = SceneKey(world: worldID, size: size, view: view, hover: hover, hoverFromRule: hoverFromRule, selected: selected,
                           stack: stack, inset: inset, cover: sheetCover, moving: moving, grow: grow, lit: lit, textScale: textScale,
                           weekStart: DayKey.weekStart)
        if let cachedScene, cachedScene.key == key { return cachedScene.scene }
        var blocks: [CGRect] = []
        if stack != .zero { blocks.append(CGRect(x: stack.minX - 14, y: 0, width: stack.width + 28, height: stack.maxY + 10)) }
        if key.inset > 1 { blocks.append(CGRect(x: size.width - key.inset - 4, y: 0, width: key.inset + 4, height: size.height)) }
        let made = RoadmapScene(RoadmapScene.Input(
            world: world, width: size.width, height: size.height, view: view, hover: hover, hoverFromRule: hoverFromRule,
            selected: selected, blocks: blocks, inset: key.inset, now: moving, grow: grow, lit: lit,
            ruleTop: max(150, stack.maxY + 18), ruleBottom: max(80, key.cover + 40), textScale: textScale,
            measure: { RoadmapText.shared.width($0, $1) }))
        cachedScene = (key, made)
        return made
    }

    // MARK: The bar

    /// What the bar asks: a step earlier or later, back to today, or a scale. A scale other than the map's goes there
    /// around you (`preset`); the one already on, picked again, brings back its own view (`home`).
    func handle(_ request: Router.RoadmapRequest) {
        switch request {
        case .step(let direction, _): step(direction)
        case .today: today()
        case .zoom(let picked, _):
            let s = RoadmapCamera.Scale(picked)
            if s != scale { preset(s) } else { home(s) }
        case .close: if selected != nil { close() }
        }
    }

    func preset(_ s: RoadmapCamera.Scale) {
        scale = s
        guard let view, let camera else { return }
        touched = true
        fly(camera.preset(s, from: view, now: moving))
    }

    /// Earlier or later, by a step that suits the scale.
    func step(_ direction: Int) {
        guard let view, let camera else { return }
        touched = true
        fly(camera.step(direction, from: view), ms: 420)
    }

    /// Back to where you stand, at the scale you are at.
    func today() {
        guard let view, let camera else { return }
        fly(camera.today(from: view))
    }

    func home(_ s: RoadmapCamera.Scale) {
        scale = s
        guard view != nil, let camera else { return }
        touched = true
        fly(camera.frame(s))
    }

    /// The days in view and whether today is among them, to the bar (only when the words change).
    private func tellBar() {
        guard let view, let camera, let world else { return }
        let a = camera.t(atY: size.height - 16, in: view), b = max(camera.t(atY: 16, in: view), a + 1)
        let now = (span: RoadmapWords.spanLabel(a, b, now: world.NOW), away: camera.seesNow(view, now: moving) == nil)
        guard said?.span != now.span || said?.away != now.away else { return }
        said = now
        onSpan?(now.span, now.away)
    }

    /// The scale after a zoom of the person's own: the bar's switch follows it.
    private func tell(_ z: Double) {
        let s = RoadmapCamera.Scale.of(z)
        guard s != scale else { return }
        scale = s
        onScale?(s)
    }

    // MARK: Moving by hand

    /// The map moved with the finger, or glides on after it: `cy` straight from the scroll view.
    func scrolled(toCY cy: Double) {
        guard let view else { return }
        setView(RoadmapView(z: view.z, cy: cy), push: false)
    }

    func dragBegan() {
        flight = nil
        touched = true
        dragging = true
        setHover(nil)
    }

    func dragEnded() { dragging = false }

    /// A finger came down on the map: whatever was flying stops where it is.
    func touchedDown() { flight = nil }

    func pinchBegan(atY y: Double) {
        guard let view, let camera else { return }
        flight = nil
        touched = true
        setHover(nil)
        pinch = (camera.t(atY: y, in: view), view.z)
    }

    /// Closer or further, around the fingers: the moment between them stays between them, and the bar's switch follows.
    func pinched(_ factor: Double, atY y: Double) {
        guard let pinch, let camera else { return }
        let z = RoadmapWorld.clamp(pinch.z * factor, camera.zMin, RoadmapCamera.zMax)
        setView(camera.put(pinch.t, atY: y, z: z), push: true)
        tell(z)
    }

    func pinchEnded() { pinch = nil }

    /// Two fingers tapped: further out, as far as the whole path (`zoomBy(0.5)`, the web's − key).
    func zoomOut() { zoom(by: 0.5) }

    /// Closer (2) or further out (0.5) around where you stand, or the middle when you're out of sight (the web's
    /// `zoomBy`: its + and − keys); the bar's switch follows.
    func zoom(by factor: Double) {
        guard let view, let camera else { return }
        touched = true
        let to = camera.zoom(by: factor, from: view, now: moving)
        fly(to, ms: 320)
        tell(to.z)
    }

    /// The web's 0 key: the year, around where you stand; the bar's switch follows.
    func year() {
        preset(.year)
        onScale?(.year)
    }

    /// A double tap off the road: closer, around it (`twice`).
    func zoomIn(at p: CGPoint) {
        guard let view, let camera, pick(at: p, finger: true) == nil else { return }
        touched = true
        let to = camera.zoom(to: view.z * 2, atY: p.y, from: view)
        fly(to, ms: 320)
        tell(to.z)
    }

    private func fly(_ target: RoadmapView, ms: Double = 560) {
        guard let view, let camera else { return }
        flight = nil
        setHover(nil)
        let to = camera.hold(target)
        if reduceMotion || ms == 0 || to == view {
            setView(to, push: true)
            return
        }
        scroller?.halt()
        flight = Flight(from: view, to: to, start: CACurrentMediaTime(), duration: ms / 1000)
        ticker.run(ambient: false)
    }

    private func setView(_ v: RoadmapView, push: Bool) {
        if v != view { view = v }
        if push { scroller?.show() }
        tellBar()
    }

    // MARK: Pointing and opening

    /// What a point of the map belongs to. A finger reaches further than a pointer.
    func pick(at p: CGPoint, finger: Bool) -> RoadmapPick? {
        guard let view, let camera else { return nil }
        return scene.pick(p, camera: camera, view: view, width: size.width, inset: inset, grown: grow == nil, now: moving,
                          reach: finger ? .finger : .pointer)
    }

    /// A tap opens what it lands on; the same thing again closes it.
    func tap(at p: CGPoint) {
        flight = nil
        guard let h = pick(at: p, finger: true) else { return }
        open(h)
    }

    /// A pointer over the map (iPad): what it is over steps forward, and a stretch shows its card.
    func pointer(at p: CGPoint?) {
        guard !dragging, pinch == nil else { return }
        guard let p, let h = pick(at: p, finger: false) else { return setHover(nil) }
        setHover(h, fromRule: scene.rules.contains { $0.rect.contains(p) })
    }

    private func setHover(_ h: RoadmapPick?, fromRule: Bool = false) {
        if hover != h { hover = h }
        if hoverFromRule != fromRule { hoverFromRule = fromRule }
    }

    func open(_ pick: RoadmapPick) {
        let closing = selected == pick
        selected = closing ? nil : pick
        if !closing { setHover(nil) }
        reveal(pick)
    }

    /// A day of the panel's bars.
    func openDay(_ n: Int) {
        let pick = RoadmapPick.stretch(.day(n))
        selected = pick
        reveal(pick)
    }

    func close() {
        guard selected != nil else { return }
        selected = nil
    }

    /// The panel's ‹ and ›: the goal or the stretch before or after.
    func shift(_ direction: Int) {
        guard let selected, let world, let next = RoadmapPanel.shifted(selected, by: direction, world: world) else { return }
        self.selected = next
        reveal(next)
    }

    func canShift(_ direction: Int) -> Bool {
        guard let selected, let world else { return false }
        return RoadmapPanel.shifted(selected, by: direction, world: world) != nil
    }

    /// The panel lies over the empty side of the map (on iPhone, over its lower part), so the road stays where it is:
    /// only when what was opened is out of sight does the map move, at the same zoom, as far as it takes. On iPhone it
    /// stops clear of the sheet's edge, the picked ring's halo and all.
    private func reveal(_ pick: RoadmapPick) {
        guard let view, let camera else { return }
        let top = topClear - 20
        let bottom = compact ? size.height - sheetCover - 28 : size.height - 70
        guard let to = camera.reveal(pick, from: view, top: top, bottom: max(top + 24, bottom)) else { return }
        fly(to, ms: 420)
    }

    /// The card for a stretch under the pointer: beside its word on the ruler, or left of the road level with the
    /// stretch; at the bottom on a narrow map (`place`).
    struct Card: Equatable {
        enum Side { case left, right, bottom }
        var stretch: RoadmapPick.Stretch
        /// Its left edge (`left`) or its right edge (`right`), and its top.
        var x: Double
        var y: Double
        var side: Side
    }

    var card: Card? {
        guard case .stretch(let s)? = hover, let world, let view, let camera else { return nil }
        let h = Self.cardHeight, vh = size.height
        if size.width < 560 { return Card(stretch: s, x: 12, y: 0, side: .bottom) }
        let seen = scene
        if hoverFromRule {
            let r = seen.rules.first { $0.stretch == s }?.rect ?? CGRect(x: 20, y: vh / 2, width: 90, height: 20)
            return Card(stretch: s, x: (r.maxX + 8).rounded(), y: RoadmapWorld.clamp(r.midY - h / 2, 12, vh - h - 12).rounded(), side: .left)
        }
        let x = seen.x0 - 56
        // under the next step, never over it
        let top = stack != .zero && x - 300 < stack.maxX + 12 ? stack.maxY + 12 : 12
        let y = camera.y((max(Double(s.a), Double(world.T0)) + min(Double(s.b), Double(world.END))) / 2, in: view)
        return Card(stretch: s, x: x.rounded(), y: RoadmapWorld.clamp(y - h / 2, top, max(top, vh - h - 12)).rounded(), side: .right)
    }

    // MARK: Motion

    /// While the page is on screen: now and then a little light runs up the line from you to your next step's goal.
    func start() {
        beat?.cancel()
        beat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5.2))
                self?.pulse()
            }
        }
    }

    /// The page went away: nothing keeps moving.
    func stop() {
        beat?.cancel()
        beat = nil
        flight = nil
        growStart = nil
        grow = nil
        hop = nil
        moving = nil
        flow = nil
        lit = nil
        ticker.stop()
    }

    private func pulse() {
        guard !reduceMotion, flow == nil, flight == nil, hop == nil, growStart == nil, !dragging, pinch == nil, hover == nil, selected == nil,
              let world, let view, let camera, camera.seesNow(view, now: moving) != nil else { return }
        flow = (CACurrentMediaTime(), world.next?.goal ?? world.dest?.goal)
        ticker.run(ambient: true)
    }

    /// One frame of whatever is moving.
    private func frame(_ time: CFTimeInterval) {
        var running = false, fast = false
        if let f = flight {
            let k = min(1, (time - f.start) / f.duration)
            if k >= 1 { flight = nil } else { running = true; fast = true }
            setView(RoadmapCamera.flight(from: f.from, to: f.to, k: k), push: true)
        }
        if let start = growStart {
            let k = min(1, (time - start) / 1.3)
            grow = k < 1 ? k : nil
            if k < 1 { running = true; fast = true } else { growStart = nil }
        }
        var light: RoadmapScene.Lit?
        if let h = hop {
            let k = min(1, (time - h.start) / 1.25)
            if k < 1 {
                // a step forward you can see from any distance, then you settle
                let e = 1 - pow(1 - min(1, k * 2.2), 3), u = min(1, k * 1.4)
                let lift = h.done ? 10 * sin(Double.pi * u) * (1 - u) * 1.6 / (view?.z ?? 1) : 0
                moving = h.from + (h.to - h.from) * e + lift
                light = RoadmapScene.Lit(goal: h.goal, k: k, strong: h.done)
                running = true
                fast = true
            } else {
                hop = nil
                moving = nil
                tellBar()
            }
        }
        if light == nil, let f = flow {
            let k = (time - f.start) / 1.7
            if k >= 1 || flight != nil || hop != nil || dragging {
                flow = nil
            } else {
                light = RoadmapScene.Lit(goal: f.goal, k: k)
                running = true
            }
        }
        if light != lit { lit = light }
        if running { ticker.run(ambient: !fast) } else { ticker.stop() }
    }
}

extension RoadmapCamera.Scale {
    init(_ scale: Router.RoadmapScale) {
        switch scale {
        case .week: self = .week
        case .month: self = .month
        case .year: self = .year
        }
    }

    var router: Router.RoadmapScale {
        switch self {
        case .week: .week
        case .month: .month
        case .year: .year
        }
    }
}

/// The page's own curve: the panel sliding in, `cubic-bezier(.22, 1, .36, 1)` over 0.38 s.
enum RoadmapMotion {
    static var panel: Animation { .timingCurve(0.22, 1, 0.36, 1, duration: 0.38) }
}

/// The display's beat for the map's motion: as fast as the screen goes while the map flies, slower for the light that
/// runs now and then. Stops when nothing moves.
@MainActor
final class RoadmapTicker: NSObject {
    private var link: CADisplayLink?
    private var ambient = false
    private let tick: @MainActor (CFTimeInterval) -> Void

    init(_ tick: @escaping @MainActor (CFTimeInterval) -> Void) {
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
