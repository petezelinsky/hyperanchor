import Metal
import os
import QuartzCore
import UIKit

/// All that is to be drawn in one frame of the night, as `Night.metal` reads it (the same things in the same order).
struct NightNow: Sendable {
    var window = SIMD2<Float>.zero, button = SIMD2<Float>.zero, sky = SIMD2<Float>.zero
    var fine: Float = 4.6, wide: Float = 8, radius: Float = 1, own: Float = 60
    var front: Float = 0, crest: Float = 1, run: Float = 0, soft: Float = 0
    var speed: Float = 0
    var leaves: Float = 0, leaving: Float = 1
    var lit: Float = 0, pixel: Float = 1 / 3
    var far: Float = 1, dawn: Float = -1, spreads: Float = 0, lifts: Float = 1, rises: Float = 0
    var pressed = SIMD2<Float>.zero
    var shown: Float = 1
    var glow: Float = 0
    var parts: Float = 0, pull: Float = 0
    var wave: Float = 0, held: Float = 0, beam: Float = 1, near: Float = 1
    var dark = SIMD4<Float>(0, 0, 0, 1), light = SIMD4<Float>(1, 1, 1, 1)
    var first = SIMD2<Int32>.zero, count = SIMD2<Int32>.zero
}

/// Speak is dark, whatever the page is. Only to be looked at, `-speakLight` shows what it would be like on paper, with its stars in ink.
enum SpeakGround {
    #if DEBUG
    static let isLight = ProcessInfo.processInfo.arguments.contains("-speakLight")
    #else
    static let isLight = false
    #endif
    static let ink = SIMD4(Float(Tokens.ink.light.red), Float(Tokens.ink.light.green), Float(Tokens.ink.light.blue), 1)
}

/// A star as it stands in one frame: its middle, its radius, its color with its strength in it; and `ink`, that strength in the ink
/// of the app's words.
struct NightStar: Sendable {
    var at = SIMD2<Float>.zero
    var radius: Float = 0
    var ink: Float = 0
    var color = SIMD4<Float>.zero
}

/// Draws Speak's night: its coming, its sky, its going, and the sky's stars on their way into the list. All of it is drawn on a
/// thread of its own, by the graphics chip, into a layer over the page. So it sets off at the very touch and never waits for the
/// app: whatever the page, the microphone or the list have to do meanwhile, not one frame of it is late.
///
/// What is asked of it is carried out on that thread, in order; all that is kept here belongs to it (but for what is under `told`).
final class NightCore: NSObject, @unchecked Sendable {
    /// nil: no graphics chip, or a build without the shaders.
    static let shared: NightCore? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary(),
              library.functionNames.contains("nightCover") else { return nil }
        return NightCore(device, queue, library)
    }()

    /// What it lets the app know, on the main thread.
    struct Tells: Sendable {
        /// The night has come over the clock, which has to turn with it; and it is light again there.
        var clock: @MainActor @Sendable (_ dark: Bool) -> Void = { _ in }
        /// The light has gone by the foot of the page: the buttons can come.
        var foot: @MainActor @Sendable () -> Void = {}
        /// It is light, and nothing is left of it.
        var over: @MainActor @Sendable () -> Void = {}
    }

    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let library: any MTLLibrary
    private var cover, grain, wave, star, flying: (any MTLRenderPipelineState)?
    /// The stars of the frames on their way to the screen.
    private var buffers: [any MTLBuffer] = []
    private var turn = 0
    private let free = DispatchSemaphore(value: 3)
    private static let most = 8192

    private var loop: CFRunLoop?
    private var link: CADisplayLink?
    private let started = DispatchSemaphore(value: 0)

    // What is on
    private var layer: CAMetalLayer?
    private var night: Night?
    private var foot = CGPoint.zero
    private var slow = false
    private var dawn: Dawn?
    private var flight: Flight?
    private var tells = Tells()
    private var toldClock = false, toldFoot = false, toldLight = false
    private let sky = SkyEngine()
    private var source: (any HeardSource)?
    private var speaking = false
    private var asleep = false

    // Its clocks
    /// A frame that takes long is waited for: what moves goes on from where it was, and nothing of the way is left out.
    private var last: CFTimeInterval?
    private var waited = 0.0
    private var opened: CFTimeInterval?, lifted: CFTimeInterval?
    private var pace = Pace.still
    private var away = false

    private enum Pace { case still, calm, voice, moves }
    /// (A Metal layer may be drawn into from any thread, one at a time.)
    private struct Paper: @unchecked Sendable { let layer: CAMetalLayer }

    /// The stars as they stood in the last frame (room for all there can be: a frame makes nothing anew).
    private let told = OSAllocatedUnfairLock(uncheckedState: (stars: UnsafeMutablePointer<NightStar>.allocate(capacity: NightCore.most), count: 0))

    private init(_ device: any MTLDevice, _ queue: any MTLCommandQueue, _ library: any MTLLibrary) {
        self.device = device
        self.queue = queue
        self.library = library
        super.init()
        let thread = Thread { [unowned self] in run() }
        thread.name = "app.hyperanchor.night"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
        // (Out of sight nothing may be drawn.)
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [unowned self] _ in leave(true) }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [unowned self] _ in leave(false) }
    }

    // MARK: What is asked of it

    /// The night comes, out of Speak's sign. `slow`: Reduce Motion, it is just there after a moment.
    @MainActor
    func open(_ night: Night, foot: CGPoint, slow: Bool, on view: NightView, tells: Tells) {
        let paper = Paper(layer: view.metal)
        on { core in
            core.layer = paper.layer
            core.night = night
            core.foot = foot
            core.slow = slow
            core.tells = tells
            (core.toldClock, core.toldFoot, core.toldLight) = (false, false, false)
            (core.dawn, core.flight, core.opened, core.lifted) = (nil, nil, nil, nil)
            (core.last, core.waited) = (nil, 0)
            (core.source, core.speaking, core.asleep) = (nil, false, false)
            core.sky.begin(slow: slow, lands: night.lands)
            core.link?.isPaused = core.away
            // (Its first frame doesn't wait for the screen's next turn.)
            core.draw(at: CACurrentMediaTime())
        }
    }

    /// The sky moves (large words under it, another window).
    func place(_ night: Night) { on { if $0.dawn == nil, $0.night != nil { $0.night = night } } }

    /// What the sky is doing; not `shown`, its stars fold back into its middle.
    func sky(_ mode: SkyMode, shown: Bool) {
        on { core in
            core.sky.set(mode: mode, shown: shown)
            core.wake()
        }
    }

    /// The stars flare: a task has come out of the sky.
    func flare(_ bright: Double) {
        on { core in
            core.sky.flare(bright)
            core.wake()
        }
    }

    /// What it listens to; `speaking`: words come, and there is no microphone to read.
    func hear(_ source: (any HeardSource)?) { on { $0.source = source } }
    func hear(speaking: Bool) { on { $0.speaking = speaking } }

    /// It gets light. `flight`: the sky's stars go into the list meanwhile.
    func lift(_ dawn: Dawn, flight: Flight?) {
        on { core in
            core.dawn = dawn
            core.flight = flight
            core.lifted = nil
            core.wake()
        }
    }

    /// The stars as they stand, in the window.
    var stars: [SkyEngine.Dot] {
        told.withLockUnchecked { Array(UnsafeBufferPointer(start: $0.stars, count: $0.count)) }.map { SkyEngine.Dot(x: Double($0.at.x), y: Double($0.at.y), r: Double($0.radius), a: Double($0.ink)) }
    }

    /// The app is out of sight: nothing may be drawn.
    func leave(_ away: Bool) {
        on { core in
            core.away = away
            core.last = nil
            if core.layer != nil { core.link?.isPaused = away || core.asleep }
        }
    }

    private func on(_ work: @escaping @Sendable (NightCore) -> Void) {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { work(self) }
        CFRunLoopWakeUp(loop)
    }

    private func tell(_ what: @escaping @MainActor @Sendable () -> Void) { DispatchQueue.main.async { MainActor.assumeIsolated(what) } }

    // MARK: Its thread

    private func run() {
        loop = CFRunLoopGetCurrent()
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.isPaused = true
        link.add(to: .current, forMode: .common)
        self.link = link
        started.signal()
        // (Made at the start of the app, long before they are needed.)
        make()
        while true { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } }
    }

    private func make() {
        func pipeline(_ vertex: String, _ fragment: String, brightest: Bool = false) -> (any MTLRenderPipelineState)? {
            let what = MTLRenderPipelineDescriptor()
            what.vertexFunction = library.makeFunction(name: vertex)
            what.fragmentFunction = library.makeFunction(name: fragment)
            guard what.vertexFunction != nil, what.fragmentFunction != nil, let color = what.colorAttachments[0] else { return nil }
            color.pixelFormat = NightView.pixels
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            if brightest { (color.rgbBlendOperation, color.alphaBlendOperation) = (.max, .max) }
            return try? device.makeRenderPipelineState(descriptor: what)
        }
        cover = pipeline("nightCover", "nightCoverFragment")
        grain = pipeline("nightGrain", "nightDotFragment")
        wave = pipeline("nightWave", "nightDotFragment", brightest: !SpeakGround.isLight)
        star = pipeline("nightStar", "nightDotFragment")
        flying = pipeline("nightFlying", "nightDotFragment")
        buffers = (0..<3).compactMap { _ in device.makeBuffer(length: Self.most * MemoryLayout<NightStar>.stride, options: .storageModeShared) }
        sky.paint(dark: !SpeakGround.isLight)
    }

    private func wake() {
        guard layer != nil else { return }
        if asleep { last = nil }
        asleep = false
        link?.isPaused = away
    }

    /// As often as there is something to see: every frame the screen has while it moves, sixty a second with a voice, thirty at rest.
    private func go(_ pace: Pace) {
        guard pace != self.pace else { return }
        self.pace = pace
        link?.preferredFrameRateRange = switch pace {
        case .moves: CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        case .voice: CAFrameRateRange(minimum: 40, maximum: 60, preferred: 60)
        case .calm, .still: CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
        }
    }

    // MARK: A frame

    @objc private func frame(_ link: CADisplayLink) { draw(at: link.targetTimestamp) }

    private func draw(at now: CFTimeInterval) {
        guard !away, let layer, let night, !buffers.isEmpty else { return }
        let before = last ?? now - 1 / 60
        // (Its first frames are the button's sign beginning to swell, and the screen takes a moment to show the very first: none of them
        // is passed over, or it would be off with a jump.)
        let first = opened.map { before - waited - $0 < 0.07 } ?? true
        waited += max(0, now - before - (first ? 1 / 60 : 1 / 30))
        last = now
        let clock = now - waited, dt = min(0.05, max(0, now - before))
        // (Both ways it is off with the first frame.)
        let begun = opened ?? clock - 1 / 60
        opened = begun
        let time = clock - begun
        var light: Double?
        if dawn != nil {
            let from = lifted ?? clock - 1 / 60
            lifted = from
            light = clock - from
        }

        var frame = NightNow()
        frame.pixel = Float(1 / max(1, layer.contentsScale))
        frame.dark = Self.dark
        if SpeakGround.isLight { frame.light = SpeakGround.ink }
        night.write(&frame, at: slow ? Night.comes : min(time, Night.comes))
        let coming = !slow && time < Night.comes
        if slow {
            frame.shown = Float(SkyMath.smooth(0, 1, time / Self.fades))
            if let light { frame.shown *= Float(1 - SkyMath.smooth(0, 1, light / Self.fades)) }
        } else if let dawn, let light {
            dawn.write(&frame, at: light)
        }
        let over = light.map { $0 >= (slow ? Self.fades : Dawn.lasts) } ?? false
        let landed = flight.map { $0.isOver(after: light ?? 0) } ?? true

        // The stars: the sky's, or the same ones on their way.
        turn = (turn + 1) % buffers.count
        free.wait()
        let buffer = buffers[turn], paper = buffer.contents().bindMemory(to: NightStar.self, capacity: Self.most)
        var count = 0
        if let flight {
            count = flight.write(paper, most: Self.most, at: light ?? 0)
        } else if !over {
            sky.wave = !slow && time < Night.rests ? night.wave(at: time) : nil
            sky.voice = heard()
            let corner = CGPoint(x: night.sky.x - night.skyRadius, y: night.sky.y - night.skyRadius)
            count = sky.write(paper, most: Self.most, dt: dt, corner: corner, side: 2 * night.skyRadius)
            told.withLockUnchecked {
                $0.stars.update(from: paper, count: count)
                $0.count = count
            }
        }

        guard let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else {
            free.signal()
            return
        }
        encode(&frame, stars: count, from: buffer, on: drawable.texture, with: commands, coming: coming, over: over, lit: night.lit, flying: flight != nil)
        commands.addCompletedHandler { [free] _ in free.signal() }
        commands.present(drawable)
        commands.commit()

        report(night, time: time, light: light)
        if over, landed { return end() }
        go(coming || light != nil || sky.gathers ? .moves : sky.hears ? .voice : .calm)
        if light == nil, !coming, sky.settled {
            asleep = true
            link?.isPaused = true
        }
    }

    /// One frame, all of it, onto `paper`.
    private func encode(_ frame: inout NightNow, stars count: Int, from buffer: any MTLBuffer, on paper: any MTLTexture, with commands: any MTLCommandBuffer,
                        coming: Bool, over: Bool, lit: Bool, flying isFlying: Bool) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = paper
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&frame, length: MemoryLayout<NightNow>.stride, index: 0)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<NightNow>.stride, index: 0)
        let dots = Int(frame.count.x) * Int(frame.count.y)
        if !over, let cover {
            encoder.setRenderPipelineState(cover)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if coming, !over, let grain, let wave {
            if !lit {
                encoder.setRenderPipelineState(grain)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: dots)
            }
            encoder.setRenderPipelineState(wave)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: dots)
        }
        if count > 0, let stars = isFlying ? flying : star {
            encoder.setRenderPipelineState(stars)
            encoder.setVertexBuffer(buffer, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        encoder.endEncoding()
    }

    /// How long it takes where it only fades (seconds).
    private static let fades = 0.2
    private static let dark = {
        let c = SpeakGround.isLight ? Tokens.surface.light : Tokens.surface.dark
        return SIMD4(Float(c.red), Float(c.green), Float(c.blue), 1)
    }()

    private func heard() -> SIMD16<Float>? {
        if let heard = source?.heard(at: CACurrentMediaTime()), heard.level > 0 || heard.bands.max() > 0 { return heard.bands }
        return speaking ? SkyMath.murmur(CACurrentMediaTime()) : nil
    }

    private func report(_ night: Night, time: Double, light: Double?) {
        let tells = tells
        if !toldClock, slow ? time > Self.fades / 2 : night.isOver(Night.clock, at: time) {
            toldClock = true
            tell { tells.clock(true) }
        }
        if !toldFoot, slow ? time > Self.fades / 2 : night.isPast(foot, at: time) {
            toldFoot = true
            tell { tells.foot() }
        }
        if !toldLight, let light, slow ? light > Self.fades / 2 : dawn?.light(at: Night.clock.x, Night.clock.y, after: light) ?? 1 > 0.5 {
            toldLight = true
            let dark = night.lit
            tell { tells.clock(dark) }
        }
    }

    private func end() {
        link?.isPaused = true
        pace = .still
        (layer, night, dawn, flight, source) = (nil, nil, nil, nil, nil)
        let tells = tells
        tell { tells.over() }
    }
}

/// The view it is drawn into, as large as the window. It is in its place all the time, so that the very first frame is seen: a view that
/// has to come out of hiding is shown only when the app is done with all that the touch sets going, and the beginning would be missed.
/// Until something is drawn there is nothing in it for the screen to do; afterwards it takes a new layer (`rests`), empty again.
final class NightView: UIView {
    nonisolated static let pixels = MTLPixelFormat.bgra8Unorm

    private(set) var metal = NightView.paper()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.addSublayer(metal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private static func paper() -> CAMetalLayer {
        let metal = CAMetalLayer()
        metal.isOpaque = false
        metal.pixelFormat = pixels
        metal.framebufferOnly = true
        metal.maximumDrawableCount = 3
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.device = MTLCreateSystemDefaultDevice()
        // (It takes its size at once.)
        metal.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "contentsScale": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]
        return metal
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fits()
    }

    private func fits() {
        let scale = window?.screen.scale ?? traitCollection.displayScale
        guard bounds.width > 0, scale > 0 else { return }
        metal.frame = bounds
        metal.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if metal.drawableSize != size { metal.drawableSize = size }
    }

    /// Nothing is left of the night: neither it nor the memory it was drawn in.
    func rests() {
        let was = metal
        metal = Self.paper()
        layer.addSublayer(metal)
        fits()
        was.removeFromSuperlayer()
    }
}
