import SwiftUI

/// The Roadmap on screen (the web's `MapEngine`, with what `RoadmapView` keeps): the goals' lines, the view of them and
/// how it moves, what the pointer is on, what is open, and Claude's steps on offer. Nothing on the map moves by itself:
/// a view changes at once. The canvas, the scroller, the arrow and the panel read it; the screen feeds it the stores and
/// the sizes of what lies over the map.
@MainActor
@Observable
final class RoadmapController {
    typealias Geo = RoadmapGeometry.Geo
    typealias Viewport = RoadmapGeometry.Viewport
    typealias Frame = RoadmapGeometry.Frame
    typealias Sel = RoadmapGeometry.Sel
    typealias Scale = RoadmapGeometry.Scale

    /// The panel on iPad, at the map's right.
    static let panelWidth = 352.0
    /// The card beside what the pointer is on.
    static let cardWidth = 290.0
    /// On a phone the map's foot is under the next step: today's line stands this far over its top.
    static let overChip = 42.0
    /// A finger reaches further than a pointer.
    static let fingerReach = 8.0

    // MARK: The map, and what lies over it

    private(set) var world: RoadmapWorld?
    @ObservationIgnored private var worldID = 0
    @ObservationIgnored private var source: RoadmapWorld.Source?
    /// The map: under the page's bars, down to the bottom edge.
    private(set) var size: CGSize = .zero
    /// A phone's map (or a narrow window's): the panel is a sheet, the zoom is in the bar, nothing hovers.
    private(set) var phone = true
    private(set) var view: Viewport?
    /// The next step's chip and the zoom, where they stand on the map.
    private(set) var chip: CGRect = .zero
    private(set) var zoomBox: CGRect = .zero
    /// A phone's sheet: how much of the map it covers from the bottom edge (0 until it has said).
    private(set) var sheet = 0.0

    // MARK: What is pointed at, and what is open

    private(set) var hover: RoadmapMark?
    /// Where the pointer is, for the card beside what it is on.
    @ObservationIgnored private var hoverPoint: CGPoint?
    private(set) var sel: Sel?
    /// The row of the panel to show (a step or an obstacle tapped on the map), and whether it came from the keyboard.
    private(set) var row: String?
    /// Claude's steps for where a goal's plan runs out, by goal.
    private(set) var plans: [String: RoadmapPlan] = [:]

    /// The scale the map is at; nil after a zoom of the person's own.
    @ObservationIgnored private(set) var scale: Scale? = .year
    /// The view before something opened: closing goes back to it, unless the person moved the map since.
    @ObservationIgnored private var back: Viewport?
    /// The person moved or zoomed the map themselves: a new size or new data keeps what they look at.
    @ObservationIgnored private var touched = false
    @ObservationIgnored private var dragging = false
    @ObservationIgnored private var pinch: (t: Double, z: Double)?
    @ObservationIgnored private var said = ""
    @ObservationIgnored private var cached: (key: SceneKey, scene: RoadmapScene)?

    /// The scroll view the map moves with.
    @ObservationIgnored weak var scroller: RoadmapScrollView?
    /// Tells the bar the days in view, whether the map can go further back or on, and whether today is out of sight.
    @ObservationIgnored var onSpan: (@MainActor (_ label: String, _ start: Bool, _ end: Bool, _ away: Bool) -> Void)?
    /// Tells the bar the scale the map is at (nil after a zoom of the person's own).
    @ObservationIgnored var onScale: (@MainActor (Scale?) -> Void)?
    /// Asks Claude for a few steps for a goal's open stretch (`POST /api/goals/:id/plan`).
    @ObservationIgnored var planner: (@MainActor (_ goal: String, _ from: DayKey, _ to: DayKey) async throws -> [PlanIdea])?
    /// How wide the map's words are.
    @ObservationIgnored var measure: (String, RoadmapScene.Font) -> Double = { s, f in Double(s.count) * f.size * 0.55 }

    init(scale: Scale?) {
        self.scale = scale
    }

    // MARK: What the screen tells the map

    /// The world from what the stores hold, with Claude's steps on offer.
    func rebuild(_ next: RoadmapWorld.Source) {
        source = next
        rebuild()
    }

    private func rebuild() {
        guard var s = source else { return }
        var ideas: [String: [PlanIdea]] = [:]
        for (id, p) in plans { if let i = p.ideas { ideas[id] = i } }
        s.ideas = ideas
        let W = RoadmapWorld(s)
        world = W
        worldID += 1
        cached = nil
        // A goal that is gone (deleted elsewhere) closes its panel.
        if let id = sel?.goal, W.by[id] == nil { close() }
        guard let v = view else { return setup() }
        view = !touched && sel == nil && scale != nil ? RoadmapGeometry.frame(W, frame, scale!) : RoadmapGeometry.hold(W, frame, v)
        shown()
    }

    func setSize(_ new: CGSize, phone: Bool) {
        guard new.width > 0, new.height > 0, new != size || phone != self.phone else { return }
        let was = self.phone
        size = new
        self.phone = phone
        cached = nil
        if was != phone { hover = nil }
        guard let W = world else { return }
        if view == nil || !touched || was != phone { setup() } else if let v = view { view = RoadmapGeometry.hold(W, frame, v) }
        shown()
    }

    /// The first view, or the view after the size changed and the person hadn't moved the map: the scale, around today.
    private func setup() {
        guard let W = world, size.width > 0 else { return }
        var v = RoadmapGeometry.frame(W, frame, scale ?? .year)
        if let sel { v = RoadmapGeometry.fit(W, frame, v, sel) ?? v }
        view = v
        shown()
    }

    /// Where the next step's chip and the zoom stand on the map: words keep clear of them, and on a phone the map's
    /// foot is over the chip.
    func setParts(chip: CGRect, zoom: CGRect) {
        guard !Self.near(chip, self.chip) || !Self.near(zoom, zoomBox) else { return }
        let reframe = abs(chip.minY - self.chip.minY) > 0.5 && phone && !touched && sel == nil
        self.chip = chip
        zoomBox = zoom
        cached = nil
        if reframe, view != nil { setup() } else { shown() }
    }

    /// A phone's sheet, as tall as it is from the bottom edge.
    func setSheet(_ height: Double) {
        guard height > 0, height < size.height - 40, abs(height - sheet) > 0.5 else { return }
        let first = sheet == 0
        sheet = height
        cached = nil
        if first, let W = world, let v = view, let sel, let fit = RoadmapGeometry.fit(W, frame, v, sel) { view = fit }
        shown()
    }

    private static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }

    // MARK: Views

    /// A phone's sheet at its first height, until it has said: about three fifths of the map, 404 points at the most.
    var sheetHeight: Double { min(404, (size.height * 0.62).rounded()) }

    /// The part of the canvas the map is seen in: on a phone, over the next step or the sheet.
    var frame: Frame {
        let vh = size.height
        guard phone else { return Frame(lo: 0, span: vh, phone: false) }
        let lo = sel != nil ? (sheet > 0 ? sheet : sheetHeight) : chip != .zero ? vh - chip.minY + Self.overChip : 0
        return Frame(lo: max(0, min(lo, vh - 120)), span: vh - 10, phone: true)
    }

    /// The width the map has: on iPad, the panel takes the right of it.
    var free: Double { size.width - (!phone && sel != nil ? Self.panelWidth : 0) }

    var geo: Geo { RoadmapGeometry.geo(width: size.width, height: size.height, free: free, phone: phone) }

    /// The scroll view's range at the zoom: the earliest and latest moment the map's foot can be at.
    var range: (lo: Double, hi: Double)? {
        guard let W = world, let v = view else { return nil }
        let f = frame
        let lo = f.lo / v.z, span = f.span / v.z
        let a = Double(W.T0) - lo - (span - lo) * 0.3
        let b = W.END - span + (span - lo) * (f.phone ? 0.5 : 0.55)
        return (a, max(a, b))
    }

    /// A scale picked (or picked again): its own view, around today.
    func setScale(_ s: Scale) {
        scale = s
        reframe()
    }

    /// Back to today, at the scale the map is at (the year, after a zoom of the person's own).
    func today() {
        if scale == nil {
            scale = .year
            onScale?(.year)
        }
        reframe()
    }

    /// Earlier or later, most of a screen (the bar's arrows).
    func shift(_ dir: Int) {
        guard let W = world, let v = view else { return }
        let f = frame
        moved(RoadmapGeometry.hold(W, f, Viewport(z: v.z, t0: v.t0 + Double(dir) * 0.7 * (f.span - f.lo) / v.z)))
    }

    /// ↑ ↓: a sixth of a screen; + −: closer or further, around the middle.
    func nudge(_ dir: Int) {
        guard let W = world, let v = view else { return }
        let f = frame
        moved(RoadmapGeometry.hold(W, f, Viewport(z: v.z, t0: v.t0 + Double(dir) * (f.span - f.lo) / v.z / 6)))
    }

    func zoom(by k: Double) {
        guard let W = world, let v = view else { return }
        let f = frame
        let u = (f.lo + f.span) / 2
        zoomed(RoadmapGeometry.put(W, f, t: v.t0 + u / v.z, u: u, z: v.z * k))
    }

    private func reframe() {
        touched = false
        back = nil
        setHover(nil)
        setup()
    }

    /// The person moved the map: it stays where they put it.
    private func moved(_ v: Viewport) {
        view = v
        touched = true
        back = nil
        setHover(nil)
        shown()
    }

    /// A zoom of the person's own: the map is at no scale of the three now.
    private func zoomed(_ v: Viewport) {
        moved(v)
        if scale != nil {
            scale = nil
            onScale?(nil)
        }
    }

    /// After the view changed: the scroll view follows, and the bar hears the days in view.
    private func shown() {
        if !dragging { scroller?.show() }
        report()
    }

    /// The days in view, to the bar, when they change.
    private func report() {
        guard let W = world, let v = view, size.height > 0 else { return }
        let f = frame
        let a = max(v.t0 + f.lo / v.z, Double(W.T0) - 30)
        let b = v.t0 + f.span / v.z
        let start = RoadmapGeometry.hold(W, f, Viewport(z: v.z, t0: v.t0 - 1)).t0 >= v.t0 - 1e-6
        let end = RoadmapGeometry.hold(W, f, Viewport(z: v.z, t0: v.t0 + 1)).t0 <= v.t0 + 1e-6
        let uYou = (W.nowT - v.t0) * v.z
        let away = uYou < f.lo || uYou > f.span
        let label = RoadmapWords.spanLabel(a, b, now: W.NOW)
        let key = "\(label)|\(start)|\(end)|\(away)"
        guard key != said else { return }
        said = key
        onSpan?(label, start, end, away)
    }

    // MARK: The scene

    private struct SceneKey: Equatable {
        var world: Int
        var size: CGSize
        var phone: Bool
        var view: Viewport
        var hover: RoadmapMark?
        var sel: Sel?
        var chip: CGRect
        var zoom: CGRect
        var sheet: Double
        var weekStart: Int
    }

    /// What the map shows now: made once for each change of the view or of what is on it.
    var scene: RoadmapScene? {
        guard let W = world, let v = view, size.width > 0 else { return nil }
        let key = SceneKey(world: worldID, size: size, phone: phone, view: v, hover: hover, sel: sel, chip: chip, zoom: zoomBox,
                           sheet: sheet, weekStart: DayKey.weekStart)
        if let cached, cached.key == key { return cached.scene }
        let made = RoadmapScene(W, geo, v, RoadmapScene.Paint(hover: hover, sel: sel?.goal, week: sel?.week, blocks: blocks), measure: measure)
        cached = (key, made)
        return made
    }

    /// What lies over the map, where its words must not go.
    private var blocks: [CGRect] {
        var out: [CGRect] = []
        let chipShown = !(phone && sel != nil)
        if chipShown && chip != .zero { out.append(chip.insetBy(dx: -6, dy: -6)) }
        if !phone && zoomBox != .zero { out.append(zoomBox.insetBy(dx: -6, dy: -6)) }
        if sel != nil {
            if phone { out.append(CGRect(x: 0, y: size.height - frame.lo - 6, width: size.width, height: size.height)) }
            else { out.append(CGRect(x: size.width - Self.panelWidth - 6, y: 0, width: Self.panelWidth + 6, height: size.height)) }
        }
        return out
    }

    /// You: the arrow on today's line, on the way you are on, while today is in sight.
    var you: CGPoint? {
        guard let s = scene else { return nil }
        let f = frame
        let u = s.seen.lo.uYou
        return u > f.lo - 20 && u < f.span + 20 && s.seen.you.x < free ? s.seen.you : nil
    }

    // MARK: Moving by hand

    /// The map moved with the finger, or glides on after it: the moment at its foot, straight from the scroll view.
    func scrolled(toT0 t0: Double) {
        guard let v = view, abs(v.t0 - t0) > 1e-9 else { return }
        view = Viewport(z: v.z, t0: t0)
        if dragging { touched = true }
        back = nil
        report()
    }

    func dragBegan() {
        dragging = true
        touched = true
        back = nil
        setHover(nil)
    }

    func dragEnded() {
        dragging = false
        if let W = world, let v = view {
            let held = RoadmapGeometry.hold(W, frame, v)
            if held != v { view = held }
        }
        shown()
    }

    func pinchBegan(atY y: Double) {
        guard let v = view else { return }
        touched = true
        setHover(nil)
        pinch = (v.t0 + (size.height - y) / v.z, v.z)
    }

    /// Closer or further, around the fingers: the moment between them stays between them.
    func pinched(_ k: Double, atY y: Double) {
        guard let W = world, let p = pinch else { return }
        zoomed(RoadmapGeometry.put(W, frame, t: p.t, u: size.height - y, z: p.z * k))
    }

    func pinchEnded() { pinch = nil }

    /// A double tap off everything: closer, around it.
    func zoomIn(at p: CGPoint) {
        guard let W = world, let v = view, pick(p, finger: true) == nil else { return }
        let u = size.height - p.y
        zoomed(RoadmapGeometry.put(W, frame, t: v.t0 + u / v.z, u: u, z: v.z * 2.4))
    }

    /// Two fingers tapped: further out, around the middle.
    func zoomOut() { zoom(by: 1 / 1.8) }

    // MARK: Pointing and opening

    /// What is under a point of the map (the panel covers the right of it).
    func pick(_ p: CGPoint, finger: Bool) -> RoadmapMark? {
        guard p.x <= free, let s = scene else { return nil }
        return RoadmapScene.hit(s.seen, geo, p.x, p.y, reach: finger ? Self.fingerReach : 0)
    }

    /// A tap opens what is under it; off everything, it closes what is open.
    func tap(at p: CGPoint) {
        guard let m = pick(p, finger: true) else {
            if sel != nil { close() }
            return
        }
        setHover(nil)
        switch m {
        case .week(let a, _): open(.week(a))
        case .step(let g, let s, _, _): open(.goal(g), row: "s:\(s.key)")
        case .obstacle(let g, let h, _, _): open(.goal(g), row: "o:\(h.id)")
        default: open(.goal(m.goal ?? ""))
        }
    }

    /// A pointer over the map (iPad): what it is over, with its card.
    func pointer(at p: CGPoint?) {
        guard !phone, !dragging, pinch == nil else { return }
        guard let p else { return setHover(nil) }
        hoverPoint = p
        setHover(pick(p, finger: false))
    }

    private func setHover(_ m: RoadmapMark?) {
        if m?.same(hover) == true || (m == nil && hover == nil) { return }
        hover = m
    }

    /// A card beside what is pointed at: its left (or right) edge, its top, and the side of `x` it stands on.
    struct Card: Equatable {
        var mark: RoadmapMark
        var x: Double
        var y: Double
        var right: Bool
    }

    /// Where the card for what is pointed at stands: beside a goal's name, else beside the thing itself.
    var card: Card? {
        guard !phone, let m = hover, let s = scene else { return nil }
        let G = geo
        var x = hoverPoint?.x ?? 0, y = hoverPoint?.y ?? 0
        let ring: Bool = switch m {
        case .goal(_, let at, _, _), .reached(_, let at, _, _): at == .ring || hoverPoint == nil
        case .step, .obstacle: true
        case .week: false
        }
        if ring {
            x = G.cross + m.w
            y = G.VH - m.u
        }
        let isGoal: Bool = if case .goal = m { true } else if case .reached = m { true } else { false }
        if isGoal, let box = s.seen.boxes.first(where: { $0.g == m.goal }), box.rect.maxX + 10 + Self.cardWidth < G.FW - 8 {
            return Card(mark: m, x: (box.rect.maxX + 10).rounded(), y: (box.rect.minY - 8).rounded(), right: true)
        }
        let right = x + 16 + Self.cardWidth < G.FW - 8
        return Card(mark: m, x: (right ? x + 16 : x - 16).rounded(), y: (y + 14).rounded(), right: right)
    }

    /// Opens a goal or a week (another one in place of what was open). The map makes room for it, so a goal's whole
    /// line is in sight beside the panel (on a phone, over the sheet); closing goes back to where the map was.
    func open(_ next: Sel, row: String? = nil) {
        guard let W = world else { return }
        let was = sel
        sel = next
        self.row = row
        setHover(nil)
        cached = nil
        guard let v = view else { return }
        if was == nil { back = v }
        if let fit = RoadmapGeometry.fit(W, frame, v, next) { view = fit }
        shown()
    }

    func close() {
        guard sel != nil else { return }
        sel = nil
        row = nil
        cached = nil
        if let W = world, let b = back { view = RoadmapGeometry.hold(W, frame, b) }
        back = nil
        sheet = 0
        shown()
    }

    /// The panel's arrows: the goal (or the week) before or after the one open; with nothing open, the first goal.
    func step(_ dir: Int) {
        guard let W = world else { return }
        let order = RoadmapPanel.goalOrder(W)
        switch sel {
        case nil:
            if let first = order.first { open(.goal(first)) }
        case .week(let a)?:
            let next = a + dir * 7
            if next >= RoadmapWorld.weekOf(W.T0) && next <= RoadmapWorld.weekOf(W.NOW) { open(.week(next)) }
        case .goal(let id)?:
            if let i = order.firstIndex(of: id), order.indices.contains(i + dir) { open(.goal(order[i + dir])) }
        }
    }

    func canStep(_ dir: Int) -> Bool {
        guard let W = world else { return false }
        switch sel {
        case nil: return false
        case .week(let a)?: return dir < 0 ? a - 7 >= RoadmapWorld.weekOf(W.T0) : a + 7 <= RoadmapWorld.weekOf(W.NOW)
        case .goal(let id)?:
            let order = RoadmapPanel.goalOrder(W)
            guard let i = order.firstIndex(of: id) else { return false }
            return order.indices.contains(i + dir)
        }
    }

    /// What the panel says about what is open.
    func panel(today: DayKey) -> RoadmapPanel? {
        guard let W = world, let sel else { return nil }
        return RoadmapPanel.of(W, sel, today: today, plan: sel.goal.flatMap { plans[$0] })
    }

    // MARK: Claude's steps for where a plan runs out

    /// Asks Claude for a few steps for the stretch of a goal with nothing planned, from the day after its last step.
    func plan(_ id: String) {
        guard let g = world?.ahead(id), let from = g.gapFrom, let planner else { return }
        setPlan(id, .think)
        Task {
            do {
                let ideas = try await planner(id, DayKey(ordinal: from + 1), DayKey(ordinal: Int((g.tip - 1).rounded(.down))))
                setPlan(id, ideas.isEmpty ? .error(RoadmapPlan.problem(.failed)) : .offer(ideas))
            } catch let f as AIFailure {
                setPlan(id, .error(RoadmapPlan.problem(f)))
            } catch APIError.offline {
                setPlan(id, .error(RoadmapPlan.problem(.offline)))
            } catch {
                setPlan(id, .error(RoadmapPlan.problem(.failed)))
            }
        }
    }

    /// The offer taken (its steps are tasks now) or waved away.
    func drop(_ id: String) { setPlan(id, nil) }

    private func setPlan(_ id: String, _ p: RoadmapPlan?) {
        let had = plans[id]?.ideas != nil
        plans[id] = p
        // The map shows the steps on offer: a new world when they come or go.
        if had || p?.ideas != nil { rebuild() }
    }
}
