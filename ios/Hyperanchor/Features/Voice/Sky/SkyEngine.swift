import Foundation

/// What the sky is doing (src/components/sky/engine.ts).
/// · rest: the stars twinkle, and now and then a bright one glints.
/// · voice: the voice spreads over the stars as soft clouds of light, from the middle out.
/// · think: soft clouds of light drift through the stars from left to right.
/// · found: every star flares at its own moment, the bright ones most, and the sky settles (then it is at rest).
/// · off: gray and still.
enum SkyMode: Sendable, Equatable {
    case rest, voice, think, found, off

    /// The state it eases toward ("found" is rest, after a flare).
    var weight: Int {
        switch self {
        case .rest, .found: 0
        case .voice: 1
        case .think: 2
        case .off: 3
        }
    }
}

/// The starry sky (src/components/sky/engine.ts, ported line for line): a circle of dots with no outline that listens.
/// Toward the edge the dots get smaller and paler until they are gone. Most dots are faint stars, a few are bright, and
/// they twinkle, each at its own pace; on paper it is the same sky printed in night ink, like a star atlas.
/// Nothing switches: every dot changes color and size without a step, and one state eases into the next. `size` makes
/// the circle smaller without touching the dots; `shown` brings the stars out from the middle, or folds them back;
/// `paused` holds every star still where it is. Slow (Reduce Motion): nothing drifts and nothing sparkles, the clouds stay
/// where they are and only brighten and dim with the voice.
///
/// It knows nothing of SwiftUI: `advance` moves its clocks on (asking for the voice's 16 bands while it listens),
/// `compute` works out a frame's dots for a canvas of a given size, and `SkyView` draws them. After a frame it says
/// whether it is at rest with only the twinkle moving (`twinkling`: 30 frames a second are enough) or has nothing left
/// to change at all (`settled`: no frames until something new). Its per-dot state lives in plain buffers, so a frame is
/// cheap even in a debug build.
final class SkyEngine {
    static let bandCount = 16

    // What it heard, a row per tick at `hz`: the bands, how loud, the calmer loudness of the phrase, how much of the light
    // goes to the low, middle and high clouds, the loudness of the syllable, and each band's attack.
    private static let B = 16
    private static let hz = 120.0
    private static let rows = 132
    private static let loudAt = 16
    private static let phraseAt = 17
    private static let toneAt = 18
    private static let syllableAt = 21
    private static let attackAt = 22
    private static let ch = 38
    /// Where the voice's low, middle and high sounds begin and end, in bands.
    private static let parts = [2, 6, 10, 15]
    /// Weights of the states it eases between.
    private static let restW = 0
    private static let voiceW = 1
    private static let thinkW = 2
    private static let offW = 3
    /// Quiet dots are drawn in batches, one per step of strength.
    static let batches = 256
    private static let openS = 0.9
    private static let closeS = 0.42
    private static let moveS = 0.85
    private static let moveEase = SkyBezier(0.65, 0, 0.15, 1)
    /// After this many seconds at rest with nothing new, the twinkle slows down to a stop (over `dozeS`); anything new
    /// brings it back (over `wakeS`).
    private static let idleS = 8.0
    private static let dozeS = 2.4
    private static let wakeS = 0.6

    /// The look, tuned by eye (the web's `O`).
    private enum Look {
        static let pitch = 8.0
        static let r0 = 1.25
        static let grow = 1.0
        static let rmax = 0.38
        static let edge0 = 0.5
        static let edge1 = 1.0
        static let small = 0.14
        static let delay = 0.45
        static let warp = 0.25
        static let reach0 = 0.32
        static let reach1 = 0.8
        static let cloud0 = 0.1
        static let cloud1 = 1.4
        static let heart = 1.3
        static let heartWidth = 5.0
        static let calm = 0.7
        static let rim = 2.6
        static let far = 0.5
        static let bloom = 2.0
        static let csize = 1.25
        static let wisp = 0.45
        static let tone = 2.0
        static let glide = 0.18
        static let vgain = 1.0
        static let starV = 0.35
        static let starHot = 0.7
        static let curl = 0.22
        static let wfreq = 1.3
        static let morph0 = 0.04
        static let morph1 = 0.3
        static let zoom = 0.3
        static let spark = 1.2
        static let sgain = 2.4
        static let sgate = 0.7
        static let sbase = 0.4
        static let sreach = 0.8
        static let beat = 0.3
        static let quick = 1.4
        static let wink = 0.5
        static let runT = 2.2
        static let ksize = 1.9
        static let flow = 1.9
        static let kcloud0 = 0.0
        static let kcloud1 = 1.5
        static let kgain = 0.85
        static let burst = 0.6
        static let flare = 0.35
        static let heat = 1.25
        static let glint = 0.6
        static let take = 0.3
        static let hush = 0.7
        static let open = 0.3
        static let ring = 0.3
        static let swell = 0.025
        static let noise = 0.008
        static let drift = 0.12
    }

    /// How many seconds after it is found a flare can still be seen.
    static let flareS = 0.6 + 0.09 + 6 * 0.35
    /// How dim the stars are when it is off.
    private static let offDim = 0.55

    // MARK: What it does

    private(set) var mode: SkyMode
    private(set) var shown: Bool
    private(set) var paused: Bool
    /// Reduce Motion: nothing drifts and nothing sparkles.
    private(set) var slow: Bool
    /// The colors, for the theme it is drawn in.
    private(set) var palette: SkyPalette

    /// After a frame: at rest with only the twinkle moving (it needs no more than 30 frames a second).
    private(set) var twinkling = false
    /// After a frame: nothing will change until something new comes (no frames are needed).
    private(set) var settled = false

    // the clock, the clouds' change and outward drift, the twinkle, and the quiet dots' slow drift
    private var clock = 0.0
    private var morph = 0.0
    private var zoomed = 0.0
    private var twinkle = 0.0
    private var drifted = 0.0
    private var lastDt = 1.0 / 60
    /// When it started to think, and when it found what it was looking for.
    private var thinkAt = 0.0
    private var foundAt = -99.0

    private let wt = UnsafeMutablePointer<Float>.allocate(capacity: 4)
    private let ws = UnsafeMutablePointer<Float>.allocate(capacity: 4)
    private let hist = UnsafeMutablePointer<Float>.allocate(capacity: SkyEngine.rows * SkyEngine.ch)
    private var hi = 0
    private var acc = 0.0
    private let cur = UnsafeMutablePointer<Float>.allocate(capacity: SkyEngine.ch)
    private let part = UnsafeMutablePointer<Float>.allocate(capacity: 3)
    private let toneMix = UnsafeMutablePointer<Float>.allocate(capacity: 3)
    private let sl = UnsafeMutablePointer<Float>.allocate(capacity: SkyEngine.B)
    private var syllableLevel = 0.0
    private var phraseLevel = 0.0
    // how the clouds spread over the circle a moment ago (mean, deviation), for the voice and for thinking
    private var cloudMean = 0.0
    private var cloudDev = 0.18
    private var thinkMean = 0.0
    private var thinkDev = 0.22

    // opening (0…1, eased) and size (eased from one value to the next)
    private var openQ = 0.0
    private var appear = 0.0
    private(set) var size: Double
    private var sizeFrom: Double
    private var sizeTo: Double
    private var sizeQ = 1.0

    // the grid: `span` dots each way from the middle, `across` in a row
    private var span = -1
    private var across = 0
    // per dot: the light it has taken, its size and the speed of its size (a spring), the heat of its glints
    private var dotLight = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotSize = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotSpeed = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotHeat = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    // per dot, for good: how much of the voice it takes, its twinkle's phase and pace, its brightness, when it flares,
    // the note it listens to and how late, how brightly it glints, and how slowly it lets go of the light
    private var dotGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotPhase = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotMag = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotPace = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotDelay = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotAmp = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private var dotNote = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    private var dotLate = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    private var dotFall = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    private let fall = UnsafeMutablePointer<Float>.allocate(capacity: 8)

    // The frame: the quiet dots (x, y, radius; their batch), sorted into batches; and the lit dots (x, y, radius,
    // opacity, color).
    private(set) var quietCount = 0
    private var quietDots = UnsafeMutablePointer<Float>.allocate(capacity: 3)
    private var quietBatch = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    private var quietOrder = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private let batchCount = UnsafeMutablePointer<Int32>.allocate(capacity: SkyEngine.batches)
    private let batchStart = UnsafeMutablePointer<Int32>.allocate(capacity: SkyEngine.batches)
    private(set) var litCount = 0
    private var litDots = UnsafeMutablePointer<Float>.allocate(capacity: 4)
    private var litColor = UnsafeMutablePointer<Int16>.allocate(capacity: 1)

    // the canvas
    private var width = 0.0
    private var height = 0.0
    private var cleared = true
    // how long it has been at rest with nothing new (s), and how fast it twinkles (0…1: it slows to a stop after a while)
    private var restFor = 0.0
    private var pace = 1.0

    init(mode: SkyMode = .rest, size: Double = 1, shown: Bool = true, paused: Bool = false, slow: Bool = false,
         palette: SkyPalette = .light) {
        self.mode = mode
        self.shown = shown
        self.paused = paused
        self.slow = slow
        self.palette = palette
        let to = SkyMath.clamp(size, 0.05, 1)
        self.size = to
        sizeFrom = to
        sizeTo = to
        wt.initialize(repeating: 0, count: 4)
        ws.initialize(repeating: 0, count: 4)
        wt[mode.weight] = 1
        ws[mode.weight] = 1
        hist.initialize(repeating: 0, count: Self.rows * Self.ch)
        cur.initialize(repeating: 0, count: Self.ch)
        part.initialize(repeating: 0, count: 3)
        toneMix[0] = 0.34
        toneMix[1] = 0.33
        toneMix[2] = 0.33
        sl.initialize(repeating: 0, count: Self.B)
        fall.initialize(repeating: 0, count: 8)
        batchCount.initialize(repeating: 0, count: Self.batches)
        batchStart.initialize(repeating: 0, count: Self.batches)
        for p in [dotLight, dotSize, dotSpeed, dotHeat, dotGain, dotPhase, dotMag, dotPace, dotDelay, dotAmp] { p.initialize(to: 0) }
        for p in [dotNote, dotLate, dotFall, quietBatch] { p.initialize(to: 0) }
        quietDots.initialize(repeating: 0, count: 3)
        quietOrder.initialize(to: 0)
        litDots.initialize(repeating: 0, count: 4)
        litColor.initialize(to: 0)
    }

    deinit {
        for p in [wt, ws, hist, cur, part, toneMix, sl, fall, dotLight, dotSize, dotSpeed, dotHeat, dotGain, dotPhase, dotMag,
                  dotPace, dotDelay, dotAmp, quietDots, litDots] { p.deallocate() }
        for p in [dotNote, dotLate, dotFall, quietBatch] { p.deallocate() }
        batchCount.deallocate()
        batchStart.deallocate()
        quietOrder.deallocate()
        litColor.deallocate()
    }

    // MARK: Changes

    /// Changes what it does: its mode, the circle's size (0…1, eased), whether it is out, whether it is paused.
    func set(mode: SkyMode? = nil, size: Double? = nil, shown: Bool? = nil, paused: Bool? = nil) {
        let wasMode = self.mode
        let wasSize = sizeTo
        let wasShown = self.shown
        let wasPaused = self.paused
        if let mode, mode != self.mode {
            // the light starts flowing from where it is; the stars flare from the moment it is found
            if mode == .think { thinkAt = clock }
            if mode == .found { foundAt = clock }
            self.mode = mode
        }
        if let size {
            let to = SkyMath.clamp(size, 0.05, 1)
            if to != sizeTo {
                sizeFrom = self.size
                sizeTo = to
                sizeQ = slow ? 1 : 0
                if slow { self.size = to }
            }
        }
        if let shown { self.shown = shown }
        if let paused { self.paused = paused }
        // anything new brings the twinkle back
        if self.mode != wasMode || sizeTo != wasSize || self.shown != wasShown || self.paused != wasPaused { restFor = 0 }
        wake()
    }

    /// Reduce Motion turned on or off.
    func set(slow: Bool) {
        guard slow != self.slow else { return }
        self.slow = slow
        wake()
    }

    /// Another theme: the colors change, and the sky is painted again.
    func set(palette: SkyPalette) {
        guard palette != self.palette else { return }
        self.palette = palette
        wake()
    }

    /// Something changed: the next frames are drawn (a frame says again whether it can rest).
    func wake() {
        settled = false
        twinkling = false
    }

    // MARK: The clocks

    /// Moves its clocks on by `dt` seconds. While it listens, `listen` is asked for what it hears: 16 bands 0…1 from
    /// a voice's low end to its high (~90 Hz…5 kHz), or nil in silence.
    func advance(_ dt: Double, listen: () -> SIMD16<Float>?) {
        // opening and folding back
        openQ = SkyMath.clamp(openQ + (shown ? dt / (slow ? 0.3 : Self.openS) : -dt / Self.closeS), 0, 1)
        appear = 1 - pow(1 - openQ, 1.7)
        if sizeQ < 1 {
            let q = sizeQ + dt / Self.moveS
            sizeQ = q < 1 ? q : 1
            size = sizeFrom + (sizeTo - sizeFrom) * Self.moveEase(sizeQ)
        }
        // paused, its clocks stop and it hears nothing: the dots only move while what was on its way finishes
        if paused {
            lastDt = dt
            return
        }
        step(dt, mode == .voice ? listen() : nil)
    }

    /// Takes in what it heard (or silence) and moves its clocks on.
    private func step(_ elapsed: Double, _ bands: SIMD16<Float>?) {
        let dt = slow ? elapsed * 0.6 : elapsed
        clock += dt
        let B = Self.B
        let cur = self.cur
        let sl = self.sl
        var lv = 0.0
        let ksl = 1 - exp(-dt / 0.14)
        for b in 0..<B {
            var x = 0.0
            if let bands {
                let v = Double(bands[b])
                x = v.isNaN ? 0 : SkyMath.clamp(v, 0, 1)
            }
            let c = Double(cur[b])
            cur[b] = Float(c + (x - c) * (1 - exp(-dt / (x > c ? 0.03 : 0.11))))
            let now = Double(cur[b])
            if now > lv { lv = now }
            // the band's attack: what a star glints at, so it sparks when a sound begins and not for as long as it lasts
            let s0 = Double(sl[b])
            sl[b] = Float(s0 + (now - s0) * ksl)
            let s1 = Double(sl[b])
            cur[Self.attackAt + b] = now > s1 ? Float(now - s1) : 0
        }
        cur[Self.loudAt] = Float(lv)
        // the syllables, a little rounded; the phrases, calmer, so the light spreads and settles instead of twitching
        syllableLevel += (lv - syllableLevel) * (1 - exp(-dt / (lv > syllableLevel ? 0.06 : 0.17)))
        phraseLevel += (lv - phraseLevel) * (1 - exp(-dt / (lv > phraseLevel ? 0.11 : 0.38)))
        cur[Self.phraseAt] = Float(phraseLevel)
        cur[Self.syllableAt] = Float(syllableLevel)
        // the low, middle and high sounds, each as loud as its loudest band
        var top = 0.0
        for g in 0..<3 {
            var gl = 0.0
            for b in Self.parts[g]..<Self.parts[g + 1] where Double(cur[b]) > gl { gl = Double(cur[b]) }
            let pg = Double(part[g])
            part[g] = Float(pg + (gl - pg) * (1 - exp(-dt / (gl > pg ? 0.06 : 0.22))))
            if Double(part[g]) > top { top = Double(part[g]) }
        }
        // the light leans toward the clouds of the loudest part and glides there; in a pause it stays where it was
        if top > 0.04 {
            let t0 = pow(Double(part[0]) / (top + 0.04), Look.tone) + 0.02
            let t1 = pow(Double(part[1]) / (top + 0.04), Look.tone) + 0.02
            let t2 = pow(Double(part[2]) / (top + 0.04), Look.tone) + 0.02
            let ts = 1 / (t0 + t1 + t2)
            let kt = (1 - exp(-dt / Look.glide)) * SkyMath.clamp(top * 5, 0, 1)
            toneMix[0] = Float(Double(toneMix[0]) + (t0 * ts - Double(toneMix[0])) * kt)
            toneMix[1] = Float(Double(toneMix[1]) + (t1 * ts - Double(toneMix[1])) * kt)
            toneMix[2] = Float(Double(toneMix[2]) + (t2 * ts - Double(toneMix[2])) * kt)
        }
        cur[Self.toneAt] = toneMix[0]
        cur[Self.toneAt + 1] = toneMix[1]
        cur[Self.toneAt + 2] = toneMix[2]
        // a state eases in: wt follows the mode and ws follows wt
        let k1 = 1 - exp(-dt / 0.17)
        let target = mode.weight
        for m in 0..<4 {
            wt[m] = Float(Double(wt[m]) + ((m == target ? 1 : 0) - Double(wt[m])) * k1)
            ws[m] = Float(Double(ws[m]) + (Double(wt[m]) - Double(ws[m])) * k1)
        }
        if !slow {
            // the clouds change slowly, and faster with more voice; with a voice they drift outward; everything twinkles
            // faster while it hears a voice or works; off, it all stands still; after a while at rest with nothing new
            // the twinkle and the quiet dots' drift slow down to a stop, and anything new brings them back
            if restFor > Self.idleS {
                let p = pace - dt / Self.dozeS
                pace = p > 0 ? p : 0
            } else {
                let p = pace + dt / Self.wakeS
                pace = p < 1 ? p : 1
            }
            let live = (1 - Double(ws[Self.offW])) * SkyMath.smooth(0, 1, pace)
            morph += dt * (Look.morph0 + Look.morph1 * phraseLevel)
            zoomed += dt * Look.zoom * phraseLevel * Double(ws[Self.voiceW])
            let heard = phraseLevel * Double(ws[Self.voiceW])
            let working = 0.5 * Double(ws[Self.thinkW])
            twinkle += dt * (1 + Look.quick * (heard > working ? heard : working)) * live
            drifted += dt * live
        }
        acc += dt
        while acc >= 1 / Self.hz {
            acc -= 1 / Self.hz
            hi = (hi + 1) % Self.rows
            (hist + hi * Self.ch).update(from: cur, count: Self.ch)
        }
        lastDt = dt
    }

    // MARK: The grid

    /// The dots, each with its own constants (the same dot is the same star at any size of the canvas).
    private func grid(_ I: Int) {
        span = I
        let D = 2 * I + 1
        let N = D * D
        across = D
        func floats(_ old: UnsafeMutablePointer<Float>, _ count: Int, _ value: Float) -> UnsafeMutablePointer<Float> {
            old.deallocate()
            let p = UnsafeMutablePointer<Float>.allocate(capacity: count)
            p.initialize(repeating: value, count: count)
            return p
        }
        func bytes(_ old: UnsafeMutablePointer<UInt8>, _ count: Int) -> UnsafeMutablePointer<UInt8> {
            old.deallocate()
            let p = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
            p.initialize(repeating: 0, count: count)
            return p
        }
        dotLight = floats(dotLight, N, 0)
        dotSize = floats(dotSize, N, 1)
        dotSpeed = floats(dotSpeed, N, 0)
        dotHeat = floats(dotHeat, N, 0)
        dotGain = floats(dotGain, N, 0)
        dotPhase = floats(dotPhase, N, 0)
        dotMag = floats(dotMag, N, 0)
        dotPace = floats(dotPace, N, 0)
        dotDelay = floats(dotDelay, N, 0)
        dotAmp = floats(dotAmp, N, 0)
        dotNote = bytes(dotNote, N)
        dotLate = bytes(dotLate, N)
        dotFall = bytes(dotFall, N)
        quietDots = floats(quietDots, N * 3, 0)
        quietBatch = bytes(quietBatch, N)
        quietOrder.deallocate()
        quietOrder = UnsafeMutablePointer<Int32>.allocate(capacity: N)
        quietOrder.initialize(repeating: 0, count: N)
        litDots = floats(litDots, N * 4, 0)
        litColor.deallocate()
        litColor = UnsafeMutablePointer<Int16>.allocate(capacity: N)
        litColor.initialize(repeating: 0, count: N)
        for i in -I...I {
            for j in -I...I {
                let k = (i + I) * D + (j + I)
                dotGain[k] = Float(0.72 + 0.56 * SkyMath.hash3(i, j, 3))
                dotPhase[k] = Float(SkyMath.tau * SkyMath.hash3(i, j, 11))
                // most stars are faint, a few are bright
                let m = SkyMath.hash3(i, j, 29)
                dotMag[k] = Float(m * m * m * m)
                dotPace[k] = Float(1.1 + 2.6 * SkyMath.hash3(i, j, 31))
                dotDelay[k] = Float(SkyMath.hash3(i, j, 47))
                dotNote[k] = UInt8(2 + Int(floor(12.999 * SkyMath.hash3(i, j, 53))))
                dotLate[k] = UInt8(Int(floor(26 * SkyMath.hash3(i, j, 59))))
                dotAmp[k] = Float(SkyMath.smooth(0.2, 0.75, Double(dotMag[k])))
                let f = Int(floor(5 * SkyMath.hash3(i, j, 61) + 3.2 * Double(dotAmp[k])))
                dotFall[k] = UInt8(f < 7 ? f : 7)
            }
        }
    }

    /// Back to quiet: nothing lit, nothing remembered (once it has folded away).
    private func reset() {
        let N = across * across
        if span >= 0 {
            dotLight.update(repeating: 0, count: N)
            dotSize.update(repeating: 1, count: N)
            dotSpeed.update(repeating: 0, count: N)
            dotHeat.update(repeating: 0, count: N)
        }
        hist.update(repeating: 0, count: Self.rows * Self.ch)
        cur.update(repeating: 0, count: Self.ch)
        part.update(repeating: 0, count: 3)
        sl.update(repeating: 0, count: Self.B)
        syllableLevel = 0
        phraseLevel = 0
        foundAt = -99
    }

    // MARK: A frame

    /// Works out the frame for a canvas `w` × `h` points: which dots show, where, how large, how strong and in what
    /// color. Then says whether it can rest (`twinkling`, `settled`).
    func compute(width w: Double, height h: Double) {
        width = w
        height = h
        quietCount = 0
        litCount = 0
        let ap = appear
        if w < 4 || h < 4 || ap <= 0 {
            if !cleared {
                cleared = true
                reset()
            }
            // nothing to draw: it waits for a size, or to be shown again
            settled = w < 4 || h < 4 || !shown
            twinkling = false
            return
        }
        let wanted = Int(ceil(min(w, h) / 2 / Look.pitch))
        if wanted != span { grid(wanted) }
        cleared = false

        let p = Look.pitch
        let I = span
        let D = across
        let t = clock
        let dt = lastDt
        let ws = self.ws
        let hist = self.hist
        let hi = self.hi
        let rows = Self.rows
        let ch = Self.ch
        let slow = self.slow
        let noise = SkyNoise.shared
        let cx = w / 2
        let cy = h / 2
        let las = phraseLevel
        let lvs = syllableLevel
        // the circle: its radius follows `size`, and it swells a little with the voice
        let R = (min(w, h) / 2) * size * (1 + Look.swell * las * Double(ws[Self.voiceW]))
        let iR = 1 / R
        let vW = Double(ws[Self.voiceW])
        let kW = Double(ws[Self.thinkW])
        let still = Double(ws[Self.offW])
        let vOn = vW > 0.002
        let kOn = kW > 0.002
        let since = t - foundAt
        let gOn = since < Self.flareS
        // a dot takes the light quickly and lets go of it slowly, every star at its own pace, the bright ones last
        let aRise = 1 - exp(-dt / 0.06)
        let fall = self.fall
        for f in 0..<8 { fall[f] = Float(1 - exp(-dt / (0.13 + 0.035 * Double(f)))) }
        let kS = 400.0
        let subs = Int(ceil(dt * 240))
        let sub = subs > 1 ? subs : 1
        let h2 = dt / Double(sub)
        let damp = 2 * 0.5 * sqrt(kS)
        let rmax = p * Look.rmax
        let rk = rmax * 0.78
        let rg = rmax - rk
        let stars = slow ? 0.4 : 1.0
        // the smallest dot that still shows
        let r0 = Look.r0
        // opening: a front runs from the middle to the edge, and behind it the stars are out
        let opening = ap < 1
        let front = ap * (1 + Look.open)
        let ringA = Look.ring * (1 - 0.6 * ap)
        // while it hears a voice or works, the quiet dots calm down so the light has the circle to itself
        let hush = 1 - Look.hush * SkyMath.clamp(SkyMath.clamp(las * 1.5, 0, 1) * vW + 0.5 * kW, 0, 1)
        let dim = 1 - Self.offDim * still
        let qmax = Double(Self.batches - 1)
        let bn = batchCount
        bn.update(repeating: 0, count: Self.batches)
        var nr = 0
        var nl = 0
        let rb = quietDots
        let rq = quietBatch
        let litBuf = litDots
        let litCol = litColor
        let vz = morph
        let wz = vz * 0.7 + drifted * 0.03
        let tw = twinkle
        let litA = palette.litA
        let inkA = palette.inkA
        let cm = cloudMean
        let cd = cloudDev
        let km = thinkMean
        let kd = thinkDev
        // the clouds drift outward: two layers of the same clouds, one coming in small while the other goes out large, so
        // the drift never ends and never jumps
        let fA = zoomed - floor(zoomed)
        let fB = fA + 0.5 - floor(fA + 0.5)
        var sA = Look.csize * pow(2, 0.5 - fA)
        let sB = Look.csize * pow(2, 0.5 - fB)
        var qA = 0.5 - 0.5 * cos(SkyMath.tau * fA)
        var qB = 1 - qA
        var qN = 1 / sqrt(qA * qA + qB * qB)
        if slow {
            qA = 1
            qB = 0
            qN = 1
            sA = Look.csize
        }
        let kx = ((t - thinkAt) / Look.runT) * Look.flow
        let curl = slow ? 0 : Look.curl
        var cs0 = 0.0
        var cs1 = 0.0
        var csn = 0
        var ks0 = 0.0
        var ks1 = 0.0
        var ksn = 0
        var moving = 0.0
        // the noise lies over the dots at a slant, each layer at its own, so no cloud ever ends along a row of dots
        let rAc = cos(0.52)
        let rAs = sin(0.52)
        let rBc = cos(-0.93)
        let rBs = sin(-0.93)
        let rWc = cos(1.13)
        let rWs = sin(1.13)
        let rKc = cos(0.41)
        let rKs = sin(0.41)
        let sr2 = -0.5 / (Look.sreach * Look.sreach)
        let winkA = Look.wink * Double(ws[Self.restW])
        let tz = drifted * Look.drift
        let e0 = Look.edge0
        let e1 = Look.edge1
        let light = dotLight
        let sizes = dotSize
        let speeds = dotSpeed
        let heats = dotHeat
        let gains = dotGain
        let phases = dotPhase
        let mags = dotMag
        let paces = dotPace
        let delays = dotDelay
        let amps = dotAmp
        let notes = dotNote
        let lates = dotLate
        let falls = dotFall
        let takeSteps = Double(SkyPalette.takeSteps - 1)
        let heatSteps = Double(SkyPalette.heatSteps - 1)
        let wfreq = Look.wfreq
        let warp = Look.warp
        let delayS = Look.delay
        let reach0 = Look.reach0
        let reach1 = Look.reach1
        let wisp = Look.wisp
        let heartW = Look.heartWidth
        let cloud0 = Look.cloud0
        let cloud1 = Look.cloud1
        let calm = Look.calm
        let heart = Look.heart
        let rim = Look.rim
        let far = Look.far
        let bloom = Look.bloom
        let beat = Look.beat
        let vgain = Look.vgain
        let starV = Look.starV
        let spark = Look.spark
        let sgain = Look.sgain
        let sgate = Look.sgate
        let sbase = Look.sbase
        let ksize = Look.ksize
        let kcloud0 = Look.kcloud0
        let kcloud1 = Look.kcloud1
        let kgain = Look.kgain
        let burst = Look.burst
        let flare = Look.flare
        let grow = Look.grow
        let noiseScale = Look.noise
        let small = Look.small
        let starHot = Look.starHot
        let glint = Look.glint
        let heatAt = Look.heat
        let take = Look.take
        let openW = Look.open
        let phraseAt = Self.phraseAt
        let syllableAt = Self.syllableAt
        let toneAt = Self.toneAt
        let attackAt = Self.attackAt
        let hz = Self.hz
        var i = -I
        while i <= I {
            defer { i += 1 }
            let dx = Double(i) * p
            let rx = dx * iR
            let ax = fabs(rx)
            if ax >= 1 { continue }
            let x = cx + dx
            let axn = ax * ax
            var j = -I
            while j <= I {
                defer { j += 1 }
                let dyv = Double(j) * p
                let ry = dyv * iR
                let ay = fabs(ry)
                if ay >= 1 { continue }
                let rho = sqrt(axn + ay * ay)
                let k = (i + I) * D + (j + I)
                if rho >= e1 {
                    // outside the circle (it got smaller): the dot forgets its light
                    light[k] = 0
                    heats[k] = 0
                    sizes[k] = 1
                    speeds[k] = 0
                    continue
                }
                // toward the edge: 1 in the middle, 0 where the circle ends
                let te = SkyMath.smoother(e0, e1, rho)
                let m = te < 1 ? 1 - te : 0
                var g = 1.0
                var crest = 0.0
                if opening {
                    // the stars come out from the middle, each at its own moment, so the opening has no front and no ring
                    g = slow ? ap : SkyMath.smooth(0, 1, (front - 0.6 * rho - 0.4 * Double(delays[k])) / openW)
                    if g <= 0.001 { continue }
                    crest = slow ? 0 : 4 * g * (1 - g)
                }
                let y0 = cy + dyv
                let mg = Double(mags[k])
                let gk = 0.7 + 0.3 * Double(gains[k])
                // the star's own twinkle, 0…1: two paces that never line up. tq is its brightness, gt how far into a glint
                var tk = 0.5
                var tq = 0.25
                var gt = 0.3
                if !slow {
                    let pa = tw * Double(paces[k]) + Double(phases[k])
                    tk = 0.5 + 0.3 * sin(pa) + 0.2 * sin(pa * 1.618 + 1.3 * Double(phases[k]))
                    tq = tk * tk
                    let gq = (tk - 0.6) / 0.36
                    gt = gq <= 0 ? 0 : gq >= 1 ? 1 : gq * gq * (3 - 2 * gq)
                }
                var E = 0.0
                var H = 0.0
                var sp = 0.0
                var wx = 0.0
                var qx = 0.0
                var qy = 0.0
                if vOn || kOn {
                    // a slow noise pulls the clouds out of shape, so they are wisps and not blobs
                    let ux = (rx * rWc - ry * rWs) * wfreq
                    let uy = (rx * rWs + ry * rWc) * wfreq
                    wx = noise(ux + 3.1, uy - 2.7, wz + 11)
                    qx = rx + curl * wx
                    qy = ry + curl * noise(ux - 5.4, uy + 1.9, wz + 23)
                }
                if vOn {
                    // the voice reaches this dot a moment after the middle, along a path the same noise bends
                    let ago = slow ? 0 : SkyMath.clamp(rho + warp * 1.5 * wx, 0, 1.25) * delayS
                    let hf = ago * hz
                    let hk = Int(floor(hf))
                    let hr = hf - Double(hk)
                    let h0 = ((hi - hk + rows) % rows) * ch
                    let h1 = ((hi - hk - 1 + rows) % rows) * ch
                    // what rises spreads out from the middle; what falls quiets the whole sky at once
                    var La = Double(hist[h0 + phraseAt])
                    var Lb = Double(hist[h0 + syllableAt])
                    La += (Double(hist[h1 + phraseAt]) - La) * hr
                    Lb += (Double(hist[h1 + syllableAt]) - Lb) * hr
                    if La > las { La = las }
                    if Lb > lvs { Lb = lvs }
                    // how far out it reaches: further with a louder voice
                    let loud = SkyMath.clamp(La * 1.6, 0, 1)
                    let rr = rho / (reach0 + reach1 * loud)
                    // the low, middle and high sounds each light their own soft clouds
                    var w0 = Double(hist[h0 + toneAt])
                    var w1 = Double(hist[h0 + toneAt + 1])
                    var w2 = Double(hist[h0 + toneAt + 2])
                    w0 += (Double(hist[h1 + toneAt]) - w0) * hr
                    w1 += (Double(hist[h1 + toneAt + 1]) - w1) * hr
                    w2 += (Double(hist[h1 + toneAt + 2]) - w2) * hr
                    var ax2 = (qx * rAc - qy * rAs) * sA
                    var ay2 = (qx * rAs + qy * rAc) * sA
                    var cn = qA * (w0 * noise(ax2 + 1.1, ay2 + 7.7, vz) + w1 * noise(ax2 - 6.2, ay2 + 2.9, vz + 3.7)
                        + w2 * noise(ax2 + 9.4, ay2 - 4.6, vz + 7.1))
                    // a finer noise frays their edges into wisps
                    var dn = qA * noise(ax2 * 2.1 + 31.7, ay2 * 2.1 - 12.3, vz * 1.6 + 5.5)
                    if qB > 0.004 {
                        ax2 = (qx * rBc - qy * rBs) * sB
                        ay2 = (qx * rBs + qy * rBc) * sB
                        cn += qB * (w0 * noise(ax2 + 18.4, ay2 + 7.7, vz) + w1 * noise(ax2 + 11.1, ay2 + 2.9, vz + 3.7)
                            + w2 * noise(ax2 + 26.7, ay2 - 4.6, vz + 7.1))
                        dn += qB * noise(ax2 * 2.1 - 17.9, ay2 * 2.1 + 40.2, vz * 1.6 + 5.5)
                    }
                    cn = (cn / sqrt(w0 * w0 + w1 * w1 + w2 * w2 + 1e-6) + wisp * dn) * qN
                    // measured against how the clouds spread over the circle a moment ago, so they always cover about as much
                    cs0 += cn
                    cs1 += cn * cn
                    csn += 1
                    // the middle always takes the voice, and the clouds reach out from it; when a phrase begins they bloom
                    let core = exp(-heartW * rho * rho)
                    let swellUp = Lb > La ? bloom * (Lb - La) : 0
                    let cl = SkyMath.smooth(cloud0, cloud1,
                        ((cn - cm) / (cd + 0.01)) * (1 - calm * core) + heart * core - rim * (1 - far * loud) * rho * rho + swellUp)
                    // the middle follows the syllables, the clouds around it the calmer phrases
                    let wa = 0.62 - beat * core
                    let lv = SkyMath.clamp((wa * La + (1 - wa) * Lb) * vgain, 0, 1)
                    // all stars take the voice alike, so the clouds keep their soft shape; the bright ones a little more
                    let sv = (0.85 + starV * mg) * gk
                    E += vW * lv * exp(-0.5 * rr * rr) * cl * sv * (0.9 + 0.1 * tk)
                    if !slow {
                        // every bright star listens to one note and glints when it begins, each a moment later than the
                        // last and most of all inside the clouds: the stars sparkle in time with the words
                        let note = Double(hist[((hi - Int(lates[k]) + rows) % rows) * ch + attackAt + Int(notes[k])])
                        sp = vW * spark * SkyMath.clamp(note * sgain, 0, 1) * (sgate + (1 - sgate) * gt) * Double(amps[k])
                            * (sbase + (1 - sbase) * cl) * exp(sr2 * rho * rho)
                        E += sp
                        H += sp
                    }
                }
                if kOn {
                    // soft clouds of light drift through the stars from left to right; the stars in them glint
                    let ux = qx * ksize - kx
                    let uy = qy * ksize + 4.1
                    let kn = slow
                        ? 0
                        : noise(ux * rKc - uy * rKs, ux * rKs + uy * rKc, t * 0.1)
                            + wisp * noise((ux * rKs + uy * rKc) * 2.1 + 9.2, (uy * rKs - ux * rKc) * 2.1 - 3.3, t * 0.16 + 7)
                    ks0 += kn
                    ks1 += kn * kn
                    ksn += 1
                    let kc = slow ? 0.45 : SkyMath.smooth(kcloud0, kcloud1, (kn - km) / (kd + 0.01))
                    let kv = (0.85 + starV * mg) * gk
                    sp = slow ? 0 : 0.5 * kc * gt * Double(amps[k])
                    let kr = kW * kgain * exp(-0.5 * rho * rho)
                    E += kr * ((0.05 + 0.95 * kc) * kv * (0.9 + 0.1 * tk) + sp)
                    H += kr * sp
                }
                if gOn {
                    // found: every star flares at its own moment, the bright ones most, and then the sky settles
                    let u = since - (slow ? 0 : Double(delays[k]) * burst)
                    let after = u - 0.09
                    let fl = slow
                        ? SkyMath.smooth(0, 0.2, since) * (1 - SkyMath.smooth(0.5, 1.3, since))
                        : SkyMath.smooth(0, 0.09, u) * exp(-(after > 0 ? after : 0) / flare)
                    sp = fl * (0.22 + 0.9 * SkyMath.clamp(mg * 2.2, 0, 1)) * gk
                    E += sp
                    H += sp
                }
                if crest != 0 { E += ringA * crest }
                E *= 1 - still
                H *= 1 - still
                var e = Double(light[k])
                var hh = Double(heats[k])
                let aFall = Double(fall[Int(falls[k])])
                e += (E - e) * (E > e ? aRise : aFall)
                hh += (H - hh) * (H > hh ? aRise : aFall)
                light[k] = Float(e)
                heats[k] = Float(hh)
                // the size lands on a spring
                var s = Double(sizes[k])
                var vs = Double(speeds[k])
                let target = 1 + grow * e
                for _ in 0..<sub {
                    vs += (-kS * (s - target) - damp * vs) * h2
                    s += vs * h2
                }
                sizes[k] = Float(s)
                speeds[k] = Float(vs)
                let change = fabs(E - e) + fabs(target - s) + fabs(vs) * 0.01
                if change > moving { moving = change }
                let n = slow ? 0.5 : SkyMath.clamp(0.5 + 0.7 * noise(x * noiseScale + 3.1, y0 * noiseScale, tz), 0, 1)
                let rest = 0.12 + 0.88 * n * n * hush
                var quietR = 0.76 + 0.44 * rest
                var quietA = inkA * (0.36 + 0.64 * rest) * dim
                // each star has its own brightness and twinkles at its own pace, the bright ones more; at rest a bright
                // one glints now and then: for a moment it is larger and stronger
                let wk = winkA * gt * gt * Double(amps[k])
                quietA *= (1 + stars * (mg * 4.2 - 0.3) * (0.5 + 0.72 * tq)) * (1 + wk)
                quietR *= (1 + stars * mg * (0.5 + 0.14 * tq)) * (1 + 0.45 * wk)
                let ee = e > 1 ? 1 : e
                // smaller and paler toward the edge, until the dots are gone
                let mr = 1 - (1 - small) * pow(te, 0.8)
                let ma = pow(m, 0.7)
                // a dot never stops short at its largest or at solid: it comes up to them softly
                var r = r0 * quietR * (s > 0.4 ? s : 0.4)
                if r > rk { r = rmax - rg * exp((rk - r) / rg) }
                r *= mr
                // a dot is its quiet ink and, over it, the light it has taken
                let aq = quietA * (1 - ee)
                var al = e * litA
                if al > 0.75 { al = 1 - 0.25 * exp((0.75 - al) * 4) }
                var a = ma * (aq + al)
                if opening {
                    a *= g
                    r *= 0.35 + 0.65 * g
                }
                if a < 0.004 || r < 0.05 { continue }
                if e < 0.004 {
                    // quiet dots: finer steps where they are faint, so a slow twinkle never steps
                    let qq = Self.nearest(sqrt(a > 1 ? 1 : a) * qmax, Self.batches - 1)
                    if qq < 1 { continue }
                    let m3 = nr * 3
                    rb[m3] = Float(x)
                    rb[m3 + 1] = Float(y0)
                    rb[m3 + 2] = Float(r)
                    rq[nr] = UInt8(qq)
                    bn[qq] += 1
                    nr += 1
                    continue
                }
                // a bright star stays the brightest light in a lit cloud: it turns hot sooner than the faint ones, and
                // most of all in a glint
                let ce = e + starHot * stars * mg * (0.6 + 0.6 * tq) * SkyMath.smooth(0.03, 0.25, e) + glint * hh
                let row = Self.nearest((al / (aq * take + al)) * takeSteps, SkyPalette.takeSteps - 1)
                let heatStep = Self.nearest(SkyMath.smooth(0.05, heatAt, ce) * heatSteps, SkyPalette.heatSteps - 1)
                let m4 = nl * 4
                litBuf[m4] = Float(x)
                litBuf[m4 + 1] = Float(y0)
                litBuf[m4 + 2] = Float(r)
                litBuf[m4 + 3] = Float(a > 1 ? 1 : a)
                litCol[nl] = Int16(row * SkyPalette.heatSteps + heatStep)
                nl += 1
            }
        }
        // how the clouds spread over the circle this frame, for the next one (paused, as they stopped)
        let ck = paused ? 0 : 1 - exp(-dt / 0.25)
        if csn > 8 {
            let mean = cs0 / Double(csn)
            let variance = cs1 / Double(csn) - mean * mean
            cloudMean += (mean - cloudMean) * ck
            cloudDev += (sqrt(variance > 0 ? variance : 0) - cloudDev) * ck
        }
        if ksn > 8 {
            let mean = ks0 / Double(ksn)
            let variance = ks1 / Double(ksn) - mean * mean
            thinkMean += (mean - thinkMean) * ck
            thinkDev += (sqrt(variance > 0 ? variance : 0) - thinkDev) * ck
        }
        // the quiet dots, sorted into their batches
        let start = batchStart
        var sum: Int32 = 0
        for q in 0..<Self.batches {
            start[q] = sum
            sum += bn[q]
        }
        let order = quietOrder
        for z in 0..<nr {
            let q = Int(rq[z])
            order[Int(start[q])] = Int32(z)
            start[q] += 1
        }
        quietCount = nr
        litCount = nl
        // At rest: it has opened and has its size, nothing is heard, nothing is on its way, and no dot is moving any more
        // but for the twinkle. Still: at rest with nothing twinkling (any more), or paused once it has opened, has its
        // size and no dot is moving any more.
        let opened = openQ == (shown ? 1 : 0) && sizeQ >= 1
        let atRest = opened && mode != .voice && fabs(Double(ws[mode.weight]) - 1) < 1e-3 && !gOn && moving < 1e-3
        let twinkles = !slow && still < 0.999 && pace > 0
        restFor = atRest ? restFor + dt : 0
        twinkling = atRest && twinkles && !paused
        settled = opened && ((paused && moving < 1e-3) || (atRest && !twinkles))
    }

    /// The nearest whole step of `value`, 0…`top` (the web's `Math.round` for a value that is never negative; what isn't
    /// a number counts as 0).
    @inline(__always)
    private static func nearest(_ value: Double, _ top: Int) -> Int {
        value > 0 ? (value < Double(top) ? Int(value.rounded()) : top) : 0
    }

    // MARK: Reading the frame

    /// A quiet dot of the frame: where, how large, and its batch (opacity (batch / 255)²). Batches are in order: the
    /// dots of batch q are `quietRange(q)`.
    func quiet(_ z: Int) -> (x: Float, y: Float, r: Float, batch: Int) {
        let m = Int(quietOrder[z]) * 3
        return (quietDots[m], quietDots[m + 1], quietDots[m + 2], Int(quietBatch[Int(quietOrder[z])]))
    }

    /// The quiet dots of batch `q` (indices for `quiet(_:)`).
    func quietRange(_ q: Int) -> Range<Int> {
        let end = Int(batchStart[q])
        return (end - Int(batchCount[q]))..<end
    }

    /// A lit dot of the frame: where, how large, how strong (0…1) and its color (an index into `palette.colors`).
    func lit(_ z: Int) -> (x: Float, y: Float, r: Float, a: Float, color: Int) {
        let m = z * 4
        return (litDots[m], litDots[m + 1], litDots[m + 2], litDots[m + 3], Int(litColor[z]))
    }
}
