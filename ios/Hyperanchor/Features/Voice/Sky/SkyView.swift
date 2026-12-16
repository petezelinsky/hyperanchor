import QuartzCore
import SwiftUI

/// The starry sky (`SkyEngine`) as a view that fills the box it is given; the stars come out as it appears (Sky.tsx).
/// `mode` is what it does, `size` makes the circle smaller (the dots keep theirs), `shown` false folds the stars back
/// into the middle, `paused` holds them still. While it listens it asks `listen` once a frame for the voice's 16 bands.
///
/// It paints only while something changes: at the display's pace (60 frames a second at most) while it moves, 30 at rest
/// when only the twinkle moves, and none at all once that too has slowed to a stop or nothing is left to change, until
/// something new comes. It doesn't paint while it is off screen or the app isn't in front. The colors follow the theme
/// (night ink on paper in light, starlight with a blue light in dark), and with Reduce Motion nothing drifts, sparkles
/// or flies: the stars only brighten and dim. Decorative: VoiceOver hears the screen's words instead.
struct SkyView: View {
    var mode: SkyMode
    var size: Double
    var shown: Bool
    var paused: Bool
    var listen: @MainActor () -> SIMD16<Float>?

    @State private var sky: SkyDriver
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// UI tests read how the sky draws from the sky itself (`speak.sky`).
    private static let measured = ProcessInfo.processInfo.arguments.contains("-uitest")

    init(mode: SkyMode, size: Double = 1, shown: Bool = true, paused: Bool = false,
         listen: @escaping @MainActor () -> SIMD16<Float>? = { nil }) {
        self.mode = mode
        self.size = size
        self.shown = shown
        self.paused = paused
        self.listen = listen
        // (made again each time the view is, and only the first is kept: it does nothing until its first frame)
        _sky = State(initialValue: SkyDriver(SkyDriver.Props(mode: mode, size: size, shown: shown, paused: paused),
                                             measuring: Self.measured))
    }

    private var props: SkyDriver.Props {
        SkyDriver.Props(mode: mode, size: size, shown: shown, paused: paused)
    }

    var body: some View {
        let still = sky.asleep || !sky.visible || scenePhase != .active
        let canvas = TimelineView(.animation(minimumInterval: sky.resting ? 1.0 / 30 : 1.0 / 60, paused: still)) { timeline in
            Canvas { context, canvasSize in
                sky.frame(at: timeline.date, size: canvasSize, props: props, dark: colorScheme == .dark, slow: reduceMotion,
                          listen: listen, in: &context)
            }
        }
        .onAppear { sky.visible = true }
        .onDisappear { sky.visible = false }
        .onChange(of: props) { _, props in sky.set(props) }
        .onChange(of: colorScheme) { sky.wake() }
        .onChange(of: reduceMotion) { sky.wake() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { sky.wake() }
        }
        if Self.measured {
            canvas
                .accessibilityElement()
                .accessibilityLabel("Sky")
                .accessibilityValue(sky.report)
                .accessibilityIdentifier("speak.sky")
        } else {
            canvas.accessibilityHidden(true)
        }
    }
}

/// What drives a `SkyView`: the engine, the clock it runs on, and whether frames are needed at all (`resting`: 30 a
/// second will do; `asleep`: none until something new). The engine says so after each frame; that is passed on to the
/// timeline once the frame is drawn, never while it is. The engine is made at the first frame.
@MainActor
@Observable
final class SkyDriver {
    /// What the sky is asked to do.
    struct Props: Equatable {
        var mode: SkyMode
        var size: Double
        var shown: Bool
        var paused: Bool
    }

    /// Only the twinkle moves: 30 frames a second.
    private(set) var resting = false
    /// Nothing moves: no frames until something new.
    private(set) var asleep = false
    /// On screen (it doesn't paint while it isn't).
    var visible = false {
        didSet {
            if visible != oldValue { wake() }
        }
    }
    /// For the UI tests: how it has been drawing, once a second ("60 fps, 1.8 ms a frame, 2043 dots").
    private(set) var report = ""

    @ObservationIgnored private var props: Props
    @ObservationIgnored private let measuring: Bool
    @ObservationIgnored private var made: SkyEngine?
    @ObservationIgnored private var painter: SkyPainter?
    @ObservationIgnored private var last: Double?
    @ObservationIgnored private var toldResting = false
    @ObservationIgnored private var toldAsleep = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var dark: Bool?
    // how it has been drawing over the last second
    @ObservationIgnored private var since: Double?
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var work = 0.0

    init(_ props: Props, measuring: Bool = false) {
        self.props = props
        self.measuring = measuring
    }

    /// The engine, made at the first frame.
    private var skyEngine: SkyEngine {
        if let made { return made }
        let fresh = SkyEngine(mode: props.mode, size: props.size, shown: props.shown, paused: props.paused)
        made = fresh
        return fresh
    }

    /// Something new: what it does, its size, whether it's out or paused.
    func set(_ props: Props) {
        self.props = props
        made?.set(mode: props.mode, size: props.size, shown: props.shown, paused: props.paused)
        wake()
    }

    /// The next frames are drawn (the timeline runs at full pace until a frame says it can rest).
    func wake() {
        generation += 1
        last = nil
        made?.wake()
        toldResting = false
        toldAsleep = false
        if resting { resting = false }
        if asleep { asleep = false }
    }

    /// One frame at `date`: the engine moves on, works out its dots and they are painted.
    func frame(at date: Date, size: CGSize, props: Props, dark: Bool, slow: Bool, listen: @MainActor () -> SIMD16<Float>?,
               in context: inout GraphicsContext) {
        let engine = skyEngine
        // (a change that comes with this frame, before it was reported)
        if props != self.props {
            self.props = props
            engine.set(mode: props.mode, size: props.size, shown: props.shown, paused: props.paused)
        }
        if dark != self.dark {
            self.dark = dark
            engine.set(palette: dark ? .dark : .light)
        }
        engine.set(slow: slow)
        let now = date.timeIntervalSinceReferenceDate
        let dt = last.map { SkyMath.clamp(now - $0, 0, 0.05) } ?? 1.0 / 60
        let begun = CACurrentMediaTime()
        if dt > 0 {
            // (asked only while it listens)
            let bands = engine.mode == .voice && !engine.paused ? listen() : nil
            engine.advance(dt) { bands }
        }
        last = now
        engine.compute(width: Double(size.width), height: Double(size.height))
        let brush = painter ?? SkyPainter()
        painter = brush
        brush.paint(engine, in: &context)
        if dt > 0, measuring { measure(CACurrentMediaTime() - begun, at: now, dots: engine.quietCount + engine.litCount) }
        tell(resting: engine.twinkling, asleep: engine.settled)
    }

    /// Passes on whether the timeline can slow down or stop, once the frame is drawn.
    private func tell(resting: Bool, asleep: Bool) {
        guard resting != toldResting || asleep != toldAsleep else { return }
        toldResting = resting
        toldAsleep = asleep
        let generation = self.generation
        Task { @MainActor [weak self] in
            guard let self, self.generation == generation else { return }
            if self.resting != resting { self.resting = resting }
            if self.asleep != asleep { self.asleep = asleep }
        }
    }

    private func measure(_ seconds: Double, at now: Double, dots: Int) {
        guard let since else {
            self.since = now
            frames = 0
            work = 0
            return
        }
        frames += 1
        work += seconds
        guard now - since >= 1 else { return }
        let fps = Double(frames) / (now - since)
        let ms = work / Double(frames) * 1000
        let line = "\(Int(fps.rounded())) fps, \(String(format: "%.1f", ms)) ms a frame, \(dots) dots"
        self.since = now
        frames = 0
        work = 0
        Task { @MainActor [weak self] in self?.report = line }
    }
}

/// Paints a frame of the engine's: the lit dots batched by color and strength (64 steps), the quiet ones by the
/// engine's own 256 steps of strength, so a frame is a few hundred fills at most, never one per dot.
final class SkyPainter {
    private static let levels = 64
    private static let keys = SkyPalette.takeSteps * SkyPalette.heatSteps * levels

    private let count = UnsafeMutablePointer<Int32>.allocate(capacity: SkyPainter.keys)
    private let start = UnsafeMutablePointer<Int32>.allocate(capacity: SkyPainter.keys)
    private var used = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private var order = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private var keyOf = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private var capacity = 1
    private var palette: SkyPalette?
    private var colors: [(Double, Double, Double)] = []

    init() {
        count.initialize(repeating: 0, count: Self.keys)
        start.initialize(repeating: 0, count: Self.keys)
        used.initialize(to: 0)
        order.initialize(to: 0)
        keyOf.initialize(to: 0)
    }

    deinit {
        count.deallocate()
        start.deallocate()
        used.deallocate()
        order.deallocate()
        keyOf.deallocate()
    }

    func paint(_ engine: SkyEngine, in context: inout GraphicsContext) {
        if engine.palette != palette {
            palette = engine.palette
            colors = engine.palette.colors.map { (Double($0.r) / 255, Double($0.g) / 255, Double($0.b) / 255) }
        }
        guard !colors.isEmpty else { return }
        paintLit(engine, in: &context)
        // the quiet dots, a batch per strength, in the quiet ink
        let ink = colors[0]
        for q in 1..<SkyEngine.batches {
            let range = engine.quietRange(q)
            if range.isEmpty { continue }
            var path = Path()
            for z in range {
                let d = engine.quiet(z)
                let r = CGFloat(d.r)
                path.addEllipse(in: CGRect(x: CGFloat(d.x) - r, y: CGFloat(d.y) - r, width: 2 * r, height: 2 * r))
            }
            let qa = Double(q) / Double(SkyEngine.batches - 1)
            context.fill(path, with: .color(Color(.sRGB, red: ink.0, green: ink.1, blue: ink.2, opacity: qa * qa)))
        }
    }

    /// The lit dots, grouped by their color and strength: one fill for each group.
    private func paintLit(_ engine: SkyEngine, in context: inout GraphicsContext) {
        let n = engine.litCount
        guard n > 0 else { return }
        if n > capacity {
            used.deallocate()
            order.deallocate()
            keyOf.deallocate()
            used = UnsafeMutablePointer<Int32>.allocate(capacity: n)
            order = UnsafeMutablePointer<Int32>.allocate(capacity: n)
            keyOf = UnsafeMutablePointer<Int32>.allocate(capacity: n)
            used.initialize(repeating: 0, count: n)
            order.initialize(repeating: 0, count: n)
            keyOf.initialize(repeating: 0, count: n)
            capacity = n
        }
        let top = Self.levels - 1
        var groups = 0
        for z in 0..<n {
            let d = engine.lit(z)
            let level = Int((Double(d.a).squareRoot() * Double(top)).rounded())
            let key = d.color * Self.levels + (level < 1 ? 1 : level > top ? top : level)
            keyOf[z] = Int32(key)
            if count[key] == 0 {
                used[groups] = Int32(key)
                groups += 1
            }
            count[key] += 1
        }
        var sum: Int32 = 0
        for g in 0..<groups {
            let key = Int(used[g])
            start[key] = sum
            sum += count[key]
        }
        for z in 0..<n {
            let key = Int(keyOf[z])
            order[Int(start[key])] = Int32(z)
            start[key] += 1
        }
        for g in 0..<groups {
            let key = Int(used[g])
            let end = Int(start[key])
            var path = Path()
            for o in (end - Int(count[key]))..<end {
                let d = engine.lit(Int(order[o]))
                let r = CGFloat(d.r)
                path.addEllipse(in: CGRect(x: CGFloat(d.x) - r, y: CGFloat(d.y) - r, width: 2 * r, height: 2 * r))
            }
            count[key] = 0
            let rgb = colors[key / Self.levels]
            let level = Double(key % Self.levels) / Double(top)
            context.fill(path, with: .color(Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2, opacity: level * level)))
        }
    }
}
