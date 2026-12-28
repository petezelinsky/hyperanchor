import SwiftUI

/// What the sky is doing (src/components/sky/engine.ts): at rest the stars twinkle; with a voice it spreads over them as
/// soft clouds of light; thinking, clouds drift through from left to right; found, every star flares at its own moment and
/// the sky settles (then it is at rest); off, gray and still.
enum SkyMode: Sendable {
    case rest, voice, think, found, off

    /// The state it eases toward ("found" is rest, after a flare).
    fileprivate var weight: Int {
        switch self {
        case .rest, .found: 0
        case .voice: 1
        case .think: 2
        case .off: 3
        }
    }
}

/// The starry sky on Speak (iPad): a circle of dots with no outline that listens, the web's engine.ts drawn into a
/// SwiftUI canvas, the same numbers, a frame at a time. Toward the edge the dots get smaller and paler until they are
/// gone. It is a piece of night sky: most dots are faint stars, a few are bright, and they twinkle, each at its own pace;
/// on paper it is the same sky printed in night ink, like a star atlas. Nothing switches: every dot changes color and size
/// without a step, and one state eases into the next. `size` makes the circle smaller without touching the dots; the stars
/// come out from the middle when it first shows, and fold back into it when it isn't `shown`. With Reduce Motion nothing
/// drifts and nothing sparkles: the clouds stay where they are and only brighten and dim with the voice.
///
/// It belongs to whoever draws with it: the night's own thread for Speak (`NightCore`), a view's canvas elsewhere (`SkyView`).
final class SkyEngine {
    /// A dot as it stands in the last frame: where (from the sky's corner), its radius, and its strength in the ink of the
    /// app's words: one of another gray is as much fainter as it stands out less from the page.
    struct Dot {
        let x, y, r, a: Double
    }

    static let bands = 16
    /// From one dot to the next, in points.
    static let pitch = 8.0

    /// Asked once a frame while the mode is `.voice`: 16 values 0…1, low to high (~90 Hz…5 kHz), or nil in silence.
    var listen: (() -> SIMD16<Float>?)?

    // MARK: The look (the web's, tuned by eye)

    private enum O {
        static let r0 = 1.25, grow = 1.0, rmax = 0.38, edge0 = 0.5, edge1 = 1.0, small = 0.14
        static let delay = 0.45, warp = 0.25, reach0 = 0.32, reach1 = 0.8, cloud0 = 0.1, cloud1 = 1.4
        static let heart = 1.3, hk = 5.0, calm = 0.7, rim = 2.6, far = 0.5, bloom = 2.0
        static let csize = 1.25, wisp = 0.45, tone = 2.0, glide = 0.18, vgain = 1.0, starV = 0.35, starHot = 0.7
        static let curl = 0.22, wfreq = 1.3, morph0 = 0.04, morph1 = 0.3, zoom = 0.3
        static let spark = 1.2, sgain = 2.4, sgate = 0.7, sbase = 0.4, sreach = 0.8, beat = 0.3, quick = 1.4, wink = 0.5
        static let runT = 2.2, ksize = 1.9, flow = 1.9, kcloud0 = 0.0, kcloud1 = 1.5, kgain = 0.85, burst = 0.6, flare = 0.35
        static let heat = 1.25, glint = 0.6, take = 0.3, hush = 0.7, open = 0.3, ring = 0.3, swell = 0.025, noise = 0.008
        static let drift = 0.12
        /// The breath of a sky that listens: how loud it is, how much of it comes and goes, and how long one takes.
        static let breath = 0.35, breathe = 0.1, breathS = 3.4
    }

    private static let B = 16
    private static let hz = 120.0
    private static let rows = 132
    private static let loud = B, phrase = B + 1, toneAt = B + 2, syllable = B + 5, attack = B + 6
    private static let ch = 2 * B + 6
    /// Where the voice's low, middle and high sounds begin and end, in bands.
    private static let parts = [2, 6, 10, 15]
    private static let rest = 0, voice = 1, think = 2, off = 3
    private static let openS = 0.8, closeS = 0.18, moveS = 0.85
    private static let moveEase = SkyMath.bezier(0.65, 0, 0.15, 1)
    private static let idleS = 8.0, dozeS = 2.4, wakeS = 0.6
    /// How many seconds after it is found a flare can still be seen.
    private static let flareS = O.burst + 0.09 + 6 * O.flare
    /// How dim the stars are when it is off.
    private static let offDim = 0.55

    // MARK: State

    private(set) var mode: SkyMode
    private var shown = true
    /// Reduce Motion.
    var slow = false
    /// The light that comes over it (Speak opens): each star is there once the wave has passed, runs with it to its place, and keeps
    /// the light it was given for a while. nil: there is none, and the stars come out from the middle when it shows.
    var wave: Night.Wave?
    /// What it hears this frame, where nobody is asked (`listen`).
    var voice: SIMD16<Float>?
    /// When the light that comes over it has got to its middle (seconds after `begin`): from there on it goes over into a quiet breath,
    /// the sky's own for as long as it listens. nil: it doesn't breathe.
    private var lands: Double?
    private var since = 0.0
    /// When that breath was last at its fullest. A voice gives its light back there: each pause begins by breathing out.
    private var full = 0.0

    private var t = 0.0, vz = 0.0, zc = 0.0, tw = 0.0, dz = 0.0, dt = 1.0 / 60
    /// When it started to think, and when it found what it was looking for.
    private var tk = 0.0, tg = -99.0
    /// How bright the last flare is (1: as "found").
    private var flash = 1.0

    private var wt: [Double] = [1, 0, 0, 0]
    private var ws: [Double] = [1, 0, 0, 0]
    private var hist = [Double](repeating: 0, count: rows * ch)
    private var hi = 0
    private var acc = 0.0
    private var cur = [Double](repeating: 0, count: ch)
    private var part: [Double] = [0, 0, 0]
    private var tone: [Double] = [0.34, 0.33, 0.33]
    private var sl = [Double](repeating: 0, count: B)
    private var lvs = 0.0, las = 0.0
    private var cm = 0.0, cd = 0.18, km = 0.0, kd = 0.22

    private var openQ = 0.0, appear = 0.0
    private var size: Double, sizeFrom: Double, sizeTo: Double, sizeQ = 1.0

    // the grid: I dots each way from the middle, D across
    private var I = -1, D = 0
    private var e: [Double] = [], s: [Double] = [], vs: [Double] = [], h: [Double] = []
    private var gain: [Double] = [], ph: [Double] = [], mag: [Double] = [], spd: [Double] = [], dl: [Double] = [], amp: [Double] = []
    private var sb: [Int] = [], sd: [Int] = [], fk: [Int] = []
    private var fall = [Double](repeating: 0, count: 8)

    private var colors: [Color] = []
    private var tones: [SIMD4<Float>] = []
    /// How much each of them stands out from the page, against the ink of the app's words.
    private var share: [Float] = []
    private var inkA = 0.3, litA = 1.25
    private var last: Date?
    private var restFor = 0.0, pace = 1.0
    /// At rest with only the twinkle moving: 30 frames a second are enough.
    private(set) var twinkling = false
    /// Nothing moves any more (at rest after a while with nothing new, the twinkle slowed to a stop; off; with Reduce
    /// Motion, at rest): no frame needs drawing until something changes (`set`, `paint`, `slow`).
    private(set) var settled = false

    init(mode: SkyMode = .rest, size: Double = 1) {
        self.mode = mode
        let s = min(1, max(0.05, size))
        self.size = s
        sizeFrom = s
        sizeTo = s
        wt = [0, 0, 0, 0]
        wt[mode.weight] = 1
        ws = wt
        paint(dark: false)
    }

    /// Changes what it does: its mode, and the circle's size (0…1, eased).
    func set(mode: SkyMode? = nil, size: Double? = nil, shown: Bool? = nil) {
        let was = (self.mode, sizeTo, self.shown)
        if let mode, mode != self.mode {
            // the light starts flowing from where it is; the stars flare from the moment it is found
            if mode == .think { tk = t }
            if mode == .found { flare() }
            self.mode = mode
        }
        if let size {
            let to = min(1, max(0.05, size))
            if to != sizeTo {
                sizeFrom = self.size
                sizeTo = to
                sizeQ = slow ? 1 : 0
                if slow { self.size = to }
            }
        }
        if let shown { self.shown = shown }
        // anything new brings the twinkle back
        if was.0 != self.mode || was.1 != sizeTo || was.2 != self.shown { restFor = 0 }
    }

    /// All anew: nothing is lit and nothing is remembered, and the stars come up from the first frame on.
    func begin(slow: Bool, lands: Double? = nil) {
        (self.lands, since, full) = (slow ? nil : lands, 0, (lands ?? 0) + 1.3)
        self.slow = slow
        reset()
        (mode, shown, openQ, appear) = (.voice, true, 0, 0)
        wt = [0, 1, 0, 0]
        ws = wt
        (restFor, pace, settled, twinkling, wave, voice) = (0, 1, false, false, nil, nil)
    }

    /// It listens.
    var hears: Bool { mode == .voice && shown }
    /// The light it was given is still drawing together.
    var gathers: Bool { lands.map { since - $0 < 1.6 } ?? false }

    /// The stars flare, each at its own moment, whatever the sky is doing (Speak: a task has come out of it).
    func flare(_ bright: Double = 1) {
        tg = t
        flash = bright
        restFor = 0
    }

    /// The colors, from the design's sky tokens: night ink on paper, starlight in the dark.
    func paint(dark: Bool) {
        let pick = { (c: ThemeColor) in dark ? c.dark : c.light }
        let star = pick(Tokens.skyStar)
        // light stars mean a night sky: its quiet stars are fainter, its light comes to solid sooner
        let night = SkyMath.oklab((star.red, star.green, star.blue)).0 > 0.6
        inkA = night ? 0.24 : 0.3
        litA = night ? 1.6 : 1.25
        let palette = SkyMath.palette(ink: star, cool: pick(Tokens.skyCloud), hot: pick(Tokens.skyHot))
        colors = palette.map { Color(.sRGB, red: Double($0.0) / 255, green: Double($0.1) / 255, blue: Double($0.2) / 255) }
        tones = palette.map { SIMD4(Float($0.0) / 255, Float($0.1) / 255, Float($0.2) / 255, 1) }
        let paper = pick(Tokens.surface).green, ink = pick(Tokens.ink).green
        share = palette.map { Float(min(1, max(0, (Double($0.1) / 255 - paper) / (ink - paper)))) }
    }

    // MARK: A frame

    /// Moves on to `now` and draws the sky into a canvas of `size`.
    func frame(at now: Date, size box: CGSize, in context: inout GraphicsContext) {
        let dt = min(0.05, max(0, last.map { now.timeIntervalSince($0) } ?? 1.0 / 60))
        last = now
        advance(dt)
        // (Each star is drawn for itself. A batch of them, spread over the whole sky, takes the screen as long to fill as the
        // sky is large, and there would be a hundred batches.)
        var paper = CanvasPaper(context: context, whole: context.opacity, shades: colors.map { .color($0) })
        draw(on: &paper, w: box.width, hgt: box.height)
    }

    /// Moves on by `dt` and writes the stars down, in the window: the sky's box is `side` wide and begins at `corner`. How many
    /// there are.
    func write(_ stars: UnsafeMutablePointer<NightStar>, most: Int, dt: Double, corner: CGPoint, side: Double) -> Int {
        advance(dt)
        var paper = StarPaper(stars: stars, most: most, corner: SIMD2(Float(corner.x), Float(corner.y)), tones: tones, share: share)
        // (The wave counts from the window's corner.)
        if var wave {
            (wave.x, wave.y, wave.skyX, wave.skyY) = (wave.x - corner.x, wave.y - corner.y, wave.skyX - corner.x, wave.skyY - corner.y)
            self.wave = wave
        }
        draw(on: &paper, w: side, hgt: side)
        return paper.count
    }

    /// The breath of a sky that listens and hears nothing yet, as loud as a voice would be. It comes up under the light that draws
    /// together in its middle, and is there when that is gone.
    private var breath: Double {
        guard let lands else { return 0 }
        return (O.breath + O.breathe * cos(SkyMath.tau * (since - full) / O.breathS)) * SkyMath.smoother(0, 1.4, since - lands)
    }

    private func advance(_ dt: Double) {
        since += dt
        // opening (with the wave, where there is one) and folding back
        if !shown { wave = nil }
        if wave != nil { openQ = 1 }
        openQ = min(1, max(0, openQ + (shown ? dt / (slow ? 0.3 : Self.openS) : -dt / Self.closeS)))
        appear = 1 - pow(1 - openQ, 1.7)
        if sizeQ < 1 {
            sizeQ = min(1, sizeQ + dt / Self.moveS)
            size = sizeFrom + (sizeTo - sizeFrom) * Self.moveEase(sizeQ)
        }
        step(dt, mode == .voice ? voice ?? listen?() : nil)
    }

    /// Takes in what it heard (or silence) and moves its clocks on.
    private func step(_ dt0: Double, _ bands: SIMD16<Float>?) {
        let B = Self.B
        let dt = slow ? dt0 * 0.6 : dt0
        t += dt
        var lv = 0.0
        let ksl = 1 - exp(-dt / 0.14)
        for b in 0..<B {
            let x = bands.map { min(1, max(0, Double($0[b]))) } ?? 0
            let c = cur[b]
            cur[b] = c + (x - c) * (1 - exp(-dt / (x > c ? 0.03 : 0.11)))
            if cur[b] > lv { lv = cur[b] }
            // the band's attack: what a star glints at, so it sparks when a sound begins and not for as long as it lasts
            sl[b] += (cur[b] - sl[b]) * ksl
            cur[Self.attack + b] = cur[b] > sl[b] ? cur[b] - sl[b] : 0
        }
        if lv > O.breath + O.breathe { full = since }
        lv = max(lv, mode == .voice ? breath : 0)
        cur[Self.loud] = lv
        // the syllables, a little rounded; the phrases, calmer, so the light spreads and settles instead of twitching
        lvs += (lv - lvs) * (1 - exp(-dt / (lv > lvs ? 0.06 : 0.17)))
        las += (lv - las) * (1 - exp(-dt / (lv > las ? 0.11 : 0.38)))
        cur[Self.phrase] = las
        cur[Self.syllable] = lvs
        // the low, middle and high sounds, each as loud as its loudest band
        var top = 0.0
        for g in 0..<3 {
            var gl = 0.0
            for b in Self.parts[g]..<Self.parts[g + 1] where cur[b] > gl { gl = cur[b] }
            part[g] += (gl - part[g]) * (1 - exp(-dt / (gl > part[g] ? 0.06 : 0.22)))
            if part[g] > top { top = part[g] }
        }
        // the light leans toward the clouds of the loudest part and glides there; in a pause it stays where it was
        if top > 0.04 {
            let t0 = pow(part[0] / (top + 0.04), O.tone) + 0.02
            let t1 = pow(part[1] / (top + 0.04), O.tone) + 0.02
            let t2 = pow(part[2] / (top + 0.04), O.tone) + 0.02
            let ts = 1 / (t0 + t1 + t2)
            let kt = (1 - exp(-dt / O.glide)) * min(1, max(0, top * 5))
            tone[0] += (t0 * ts - tone[0]) * kt
            tone[1] += (t1 * ts - tone[1]) * kt
            tone[2] += (t2 * ts - tone[2]) * kt
        }
        cur[Self.toneAt] = tone[0]
        cur[Self.toneAt + 1] = tone[1]
        cur[Self.toneAt + 2] = tone[2]
        // a state eases in: wt follows the mode and ws follows wt
        let k1 = 1 - exp(-dt / 0.17)
        let now = mode.weight
        for m in 0..<4 {
            wt[m] += ((m == now ? 1 : 0) - wt[m]) * k1
            ws[m] += (wt[m] - ws[m]) * k1
        }
        if !slow {
            // the clouds change slowly, and faster with more voice; with a voice they drift outward; everything twinkles
            // faster while it hears a voice or works; off, it all stands still; after a while at rest with nothing new
            // the twinkle slows down to a stop, and anything new brings it back
            pace = restFor > Self.idleS ? max(0, pace - dt / Self.dozeS) : min(1, pace + dt / Self.wakeS)
            let live = (1 - ws[Self.off]) * SkyMath.smooth(0, 1, pace)
            vz += dt * (O.morph0 + O.morph1 * las)
            zc += dt * O.zoom * las * ws[Self.voice]
            tw += dt * (1 + O.quick * max(las * ws[Self.voice], 0.5 * ws[Self.think])) * live
            dz += dt * live
        }
        acc += dt
        while acc >= 1 / Self.hz {
            acc -= 1 / Self.hz
            hi = (hi + 1) % Self.rows
            let at = hi * Self.ch
            for c in 0..<Self.ch { hist[at + c] = cur[c] }
        }
        self.dt = dt
    }

    /// The dots, each with its own constants (the same dot is the same star at any size).
    private func grid(_ I: Int) {
        self.I = I
        let D = 2 * I + 1
        let N = D * D
        self.D = D
        e = .init(repeating: 0, count: N)
        s = .init(repeating: 1, count: N)
        vs = .init(repeating: 0, count: N)
        h = .init(repeating: 0, count: N)
        gain = .init(repeating: 0, count: N)
        ph = gain; mag = gain; spd = gain; dl = gain; amp = gain
        sb = .init(repeating: 0, count: N)
        sd = sb; fk = sb
        for i in -I...I {
            for j in -I...I {
                let k = (i + I) * D + (j + I)
                gain[k] = 0.72 + 0.56 * SkyMath.hash3(i, j, 3)
                ph[k] = SkyMath.tau * SkyMath.hash3(i, j, 11)
                // most stars are faint, a few are bright
                let m = SkyMath.hash3(i, j, 29)
                mag[k] = m * m * m * m
                spd[k] = 1.1 + 2.6 * SkyMath.hash3(i, j, 31)
                dl[k] = SkyMath.hash3(i, j, 47)
                sb[k] = 2 + Int((12.999 * SkyMath.hash3(i, j, 53)).rounded(.down))
                sd[k] = Int((26 * SkyMath.hash3(i, j, 59)).rounded(.down))
                amp[k] = SkyMath.smooth(0.2, 0.75, mag[k])
                fk[k] = min(7, Int((5 * SkyMath.hash3(i, j, 61) + 3.2 * amp[k]).rounded(.down)))
            }
        }
    }

    /// Back to quiet: nothing lit, nothing remembered (once it has folded away).
    private func reset() {
        for k in e.indices {
            e[k] = 0; s[k] = 1; vs[k] = 0; h[k] = 0
        }
        for k in hist.indices { hist[k] = 0 }
        for k in cur.indices { cur[k] = 0 }
        part = [0, 0, 0]
        for k in sl.indices { sl[k] = 0 }
        lvs = 0
        las = 0
        tg = -99
    }

    // MARK: What it looks like

    @_optimize(speed)
    private func draw<Paper: SkyPaper>(on paper: inout Paper, w: Double, hgt: Double) {
        let ap = appear
        let gridI = Int((min(w, hgt) / 2 / Self.pitch).rounded(.up))
        if gridI != I, gridI > 0 { grid(gridI) }
        if w < 4 || hgt < 4 || ap <= 0 {
            reset()
            twinkling = false
            // nothing to draw: it waits for a size, or to be shown again
            settled = w < 4 || hgt < 4 || !shown
            return
        }
        typealias S = SkyMath
        let p = Self.pitch
        let I = self.I
        let D = self.D
        let t = self.t
        let dt = self.dt
        let ws = self.ws
        let hi = self.hi
        let slow = self.slow
        let ch = Self.ch
        let rows = Self.rows
        let cx = w / 2
        let cy = hgt / 2
        // the circle: its radius follows `size`, and it swells a little with the voice
        let R = (min(w, hgt) / 2) * size * (1 + O.swell * las * ws[Self.voice])
        let iR = 1 / R
        let vW = ws[Self.voice]
        let kW = ws[Self.think]
        let still = ws[Self.off]
        let vOn = vW > 0.002
        let kOn = kW > 0.002
        let tg = t - self.tg
        let gOn = tg < Self.flareS
        // a dot takes the light quickly and lets go of it slowly, every star at its own pace, the bright ones last
        let aRise = 1 - exp(-dt / 0.06)
        for f in 0..<8 { fall[f] = 1 - exp(-dt / (0.13 + 0.035 * Double(f))) }
        let kS = 400.0
        let sub = max(1, Int((dt * 240).rounded(.up)))
        let h2 = dt / Double(sub)
        let damp = 2 * 0.5 * kS.squareRoot()
        let rmax = p * O.rmax
        let rk = rmax * 0.78
        let rg = rmax - rk
        let stars = slow ? 0.4 : 1
        let r0 = O.r0
        // opening: the stars come up in the wave, or out from the middle
        let wave = self.wave
        let opening = ap < 1 || wave != nil
        let front = ap * (1 + O.open)
        let ringA = O.ring * (1 - 0.6 * ap)
        // while it hears a voice or works, the quiet dots calm down so the light has the circle to itself
        let hush = 1 - O.hush * min(1, max(0, min(1, max(0, las * 1.5)) * vW + 0.5 * kW))
        let dim = 1 - Self.offDim * still
        let vz = self.vz
        let wz = vz * 0.7 + dz * 0.03
        let tw = self.tw
        let las = self.las
        let lvs = self.lvs
        let litA = self.litA
        let inkA = self.inkA
        // the clouds drift outward: two layers of the same clouds, one coming in small while the other goes out large
        let fA = zc - zc.rounded(.down)
        let fB = fA + 0.5 - (fA + 0.5).rounded(.down)
        var sA = O.csize * pow(2, 0.5 - fA)
        let sB = O.csize * pow(2, 0.5 - fB)
        var qA = 0.5 - 0.5 * cos(SkyMath.tau * fA)
        var qB = 1 - qA
        var qN = 1 / (qA * qA + qB * qB).squareRoot()
        if slow {
            qA = 1; qB = 0; qN = 1; sA = O.csize
        }
        let kx = ((t - tk) / O.runT) * O.flow
        let curl = slow ? 0 : O.curl
        var cs0 = 0.0, cs1 = 0.0, csn = 0, ks0 = 0.0, ks1 = 0.0, ksn = 0
        var moving = 0.0
        // the noise lies over the dots at a slant, each layer at its own, so no cloud ever ends along a row of dots
        let rAc = cos(0.52), rAs = sin(0.52), rBc = cos(-0.93), rBs = sin(-0.93)
        let rWc = cos(1.13), rWs = sin(1.13), rKc = cos(0.41), rKs = sin(0.41)
        let sr2 = -0.5 / (O.sreach * O.sreach)
        let winkA = O.wink * ws[Self.rest]
        let tz = dz * O.drift
        let take = SkyMath.takeSteps, heat = SkyMath.heatSteps
        for i in -I...I {
            let dx = Double(i) * p
            let rx = dx * iR
            let ax = abs(rx)
            if ax >= 1 { continue }
            let x = cx + dx
            let axn = ax * ax
            for j in -I...I {
                let dyv = Double(j) * p
                let ry = dyv * iR
                let ay = abs(ry)
                if ay >= 1 { continue }
                let rho = (axn + ay * ay).squareRoot()
                let k = (i + I) * D + (j + I)
                if rho >= O.edge1 {
                    // outside the circle (it got smaller): the dot forgets its light
                    e[k] = 0; h[k] = 0; s[k] = 1; vs[k] = 0
                    continue
                }
                // toward the edge: 1 in the middle, 0 where the circle ends
                let te = S.smoother(O.edge0, O.edge1, rho)
                let m = te < 1 ? 1 - te : 0
                let y0 = cy + dyv
                var g = 1.0
                var crest = 0.0
                // (where it is by now, and the light that was brought to it)
                var px = x, py = y0, lit = 0.0, large = 0.0
                if let wave {
                    let now = wave.dot(x, y0, luck: dl[k])
                    g = now.there
                    if g <= 0.001 { continue }
                    (lit, large, px, py) = (now.light, now.size, now.x, now.y)
                } else if opening {
                    g = slow ? ap : S.smooth(0, 1, (front - 0.6 * rho - 0.4 * dl[k]) / O.open)
                    if g <= 0.001 { continue }
                    crest = slow ? 0 : 4 * g * (1 - g)
                }
                let mg = mag[k]
                let gk = 0.7 + 0.3 * gain[k]
                // the star's own twinkle, 0…1: two paces that never line up
                var tkv = 0.5, tq = 0.25, gt = 0.3
                if !slow {
                    let pa = tw * spd[k] + ph[k]
                    tkv = 0.5 + 0.3 * sin(pa) + 0.2 * sin(pa * 1.618 + 1.3 * ph[k])
                    tq = tkv * tkv
                    let gq = (tkv - 0.6) / 0.36
                    gt = gq <= 0 ? 0 : gq >= 1 ? 1 : gq * gq * (3 - 2 * gq)
                }
                var E = 0.0, H = 0.0, sp = 0.0, wx = 0.0, qx = 0.0, qy = 0.0
                if vOn || kOn {
                    // a slow noise pulls the clouds out of shape, so they are wisps and not blobs
                    let ux = (rx * rWc - ry * rWs) * O.wfreq
                    let uy = (rx * rWs + ry * rWc) * O.wfreq
                    wx = S.gnoise(ux + 3.1, uy - 2.7, wz + 11)
                    qx = rx + curl * wx
                    qy = ry + curl * S.gnoise(ux - 5.4, uy + 1.9, wz + 23)
                }
                if vOn {
                    // the voice reaches this dot a moment after the middle, along a path the same noise bends
                    let ago = slow ? 0 : min(1.25, max(0, rho + O.warp * 1.5 * wx)) * O.delay
                    let hf = ago * Self.hz
                    let hk = Int(hf)
                    let hr = hf - Double(hk)
                    let h0 = ((hi - hk + rows * 2) % rows) * ch
                    let h1 = ((hi - hk - 1 + rows * 2) % rows) * ch
                    // what rises spreads out from the middle; what falls quiets the whole sky at once
                    var La = hist[h0 + Self.phrase]
                    var Lb = hist[h0 + Self.syllable]
                    La += (hist[h1 + Self.phrase] - La) * hr
                    Lb += (hist[h1 + Self.syllable] - Lb) * hr
                    if La > las { La = las }
                    if Lb > lvs { Lb = lvs }
                    // how far out it reaches: further with a louder voice
                    let loud = min(1, max(0, La * 1.6))
                    let rr = rho / (O.reach0 + O.reach1 * loud)
                    // the low, middle and high sounds each light their own soft clouds
                    var w0 = hist[h0 + Self.toneAt]
                    var w1 = hist[h0 + Self.toneAt + 1]
                    var w2 = hist[h0 + Self.toneAt + 2]
                    w0 += (hist[h1 + Self.toneAt] - w0) * hr
                    w1 += (hist[h1 + Self.toneAt + 1] - w1) * hr
                    w2 += (hist[h1 + Self.toneAt + 2] - w2) * hr
                    var ax2 = (qx * rAc - qy * rAs) * sA
                    var ay2 = (qx * rAs + qy * rAc) * sA
                    var cn = qA * (w0 * S.gnoise(ax2 + 1.1, ay2 + 7.7, vz) + w1 * S.gnoise(ax2 - 6.2, ay2 + 2.9, vz + 3.7)
                        + w2 * S.gnoise(ax2 + 9.4, ay2 - 4.6, vz + 7.1))
                    // a finer noise frays their edges into wisps
                    var dn = qA * S.gnoise(ax2 * 2.1 + 31.7, ay2 * 2.1 - 12.3, vz * 1.6 + 5.5)
                    if qB > 0.004 {
                        ax2 = (qx * rBc - qy * rBs) * sB
                        ay2 = (qx * rBs + qy * rBc) * sB
                        cn += qB * (w0 * S.gnoise(ax2 + 18.4, ay2 + 7.7, vz) + w1 * S.gnoise(ax2 + 11.1, ay2 + 2.9, vz + 3.7)
                            + w2 * S.gnoise(ax2 + 26.7, ay2 - 4.6, vz + 7.1))
                        dn += qB * S.gnoise(ax2 * 2.1 - 17.9, ay2 * 2.1 + 40.2, vz * 1.6 + 5.5)
                    }
                    cn = (cn / (w0 * w0 + w1 * w1 + w2 * w2 + 1e-6).squareRoot() + O.wisp * dn) * qN
                    // measured against how the clouds spread over the circle a moment ago
                    cs0 += cn
                    cs1 += cn * cn
                    csn += 1
                    // the middle always takes the voice, and the clouds reach out from it; when a phrase begins they
                    // bloom a little further
                    let core = exp(-O.hk * rho * rho)
                    let cl = S.smooth(O.cloud0, O.cloud1,
                                      ((cn - cm) / (cd + 0.01)) * (1 - O.calm * core) + O.heart * core
                                          - O.rim * (1 - O.far * loud) * rho * rho + (Lb > La ? O.bloom * (Lb - La) : 0))
                    // the middle follows the syllables, the clouds around it the calmer phrases
                    let wa = 0.62 - O.beat * core
                    let lv = min(1, max(0, (wa * La + (1 - wa) * Lb) * O.vgain))
                    let sv = (0.85 + O.starV * mg) * gk
                    E += vW * lv * exp(-0.5 * rr * rr) * cl * sv * (0.9 + 0.1 * tkv)
                    if !slow {
                        // every bright star listens to one note and glints when it begins
                        let note = hist[((hi - sd[k] + rows) % rows) * ch + Self.attack + sb[k]]
                        sp = vW * O.spark * min(1, max(0, note * O.sgain)) * (O.sgate + (1 - O.sgate) * gt) * amp[k]
                            * (O.sbase + (1 - O.sbase) * cl) * exp(sr2 * rho * rho)
                        E += sp
                        H += sp
                    }
                }
                if kOn {
                    // soft clouds of light drift through the stars from left to right; the stars in them glint
                    let ux = qx * O.ksize - kx
                    let uy = qy * O.ksize + 4.1
                    let kn = slow ? 0 : S.gnoise(ux * rKc - uy * rKs, ux * rKs + uy * rKc, t * 0.1)
                        + O.wisp * S.gnoise((ux * rKs + uy * rKc) * 2.1 + 9.2, (uy * rKs - ux * rKc) * 2.1 - 3.3, t * 0.16 + 7)
                    ks0 += kn
                    ks1 += kn * kn
                    ksn += 1
                    let kc = slow ? 0.45 : S.smooth(O.kcloud0, O.kcloud1, (kn - km) / (kd + 0.01))
                    let kv = (0.85 + O.starV * mg) * gk
                    sp = slow ? 0 : 0.5 * kc * gt * amp[k]
                    let kr = kW * O.kgain * exp(-0.5 * rho * rho)
                    E += kr * ((0.05 + 0.95 * kc) * kv * (0.9 + 0.1 * tkv) + sp)
                    H += kr * sp
                }
                if gOn {
                    // found: every star flares at its own moment, the bright ones most, and then the sky settles
                    let u = tg - (slow ? 0 : dl[k] * O.burst)
                    let fl = slow ? S.smooth(0, 0.2, tg) * (1 - S.smooth(0.5, 1.3, tg))
                        : S.smooth(0, 0.09, u) * exp(-max(0, u - 0.09) / O.flare)
                    sp = flash * fl * (0.22 + 0.9 * min(1, max(0, mg * 2.2))) * gk
                    E += sp
                    H += sp
                }
                if crest > 0 { E += ringA * crest }
                E *= 1 - still
                H *= 1 - still
                var ev = e[k]
                var hh = h[k]
                let aFall = fall[fk[k]]
                ev += (E - ev) * (E > ev ? aRise : aFall)
                hh += (H - hh) * (H > hh ? aRise : aFall)
                e[k] = ev
                h[k] = hh
                // the size lands on a spring
                var sv = s[k]
                var vv = vs[k]
                let target = 1 + O.grow * ev
                for _ in 0..<sub {
                    vv += (-kS * (sv - target) - damp * vv) * h2
                    sv += vv * h2
                }
                s[k] = sv
                vs[k] = vv
                let change = abs(E - ev) + abs(target - sv) + abs(vv) * 0.01
                if change > moving { moving = change }
                let n = slow ? 0.5 : min(1, max(0, 0.5 + 0.7 * S.gnoise(x * O.noise + 3.1, y0 * O.noise, tz)))
                let restv = 0.12 + 0.88 * n * n * hush
                var quietR = 0.76 + 0.44 * restv
                var quietA = inkA * (0.36 + 0.64 * restv) * dim
                // each star has its own brightness and twinkles at its own pace; at rest a bright one glints now and then
                let wk = winkA * gt * gt * amp[k]
                quietA *= (1 + stars * (mg * 4.2 - 0.3) * (0.5 + 0.72 * tq)) * (1 + wk)
                quietR *= (1 + stars * mg * (0.5 + 0.14 * tq)) * (1 + 0.45 * wk)
                let ee = ev > 1 ? 1 : ev
                // smaller and paler toward the edge, until the dots are gone
                let mr = 1 - (1 - O.small) * pow(te, 0.8)
                let ma = pow(m, 0.7)
                // a dot never stops short at its largest or at solid: it comes up to them softly
                var r = r0 * quietR * (sv > 0.4 ? sv : 0.4)
                if r > rk { r = rmax - rg * exp((rk - r) / rg) }
                r *= mr
                // a dot is its quiet ink and, over it, the light it has taken
                let aq = quietA * (1 - ee)
                var al = ev * litA
                if al > 0.75 { al = 1 - 0.25 * exp((0.75 - al) * 4) }
                var a = ma * (aq + al)
                if opening {
                    a *= g
                    r *= 0.35 + 0.65 * g
                }
                if large > 0 { r = max(r, large * 0.36 * p) }
                if (a < 0.004 && lit < 0.004) || r < 0.05 { continue }
                if ev < 0.004 {
                    paper.dot(x: px, y: py, r: r, a: a > 1 ? 1 : a, color: 0, lit: lit)
                    continue
                }
                // a bright star stays the brightest light in a lit cloud: it turns hot sooner, and most of all in a glint
                let ce = ev + O.starHot * stars * mg * (0.6 + 0.6 * tq) * S.smooth(0.03, 0.25, ev) + O.glint * hh
                let row = Int((al / (aq * O.take + al) * Double(take - 1)).rounded())
                let color = row * heat + Int((S.smooth(0.05, O.heat, ce) * Double(heat - 1)).rounded())
                paper.dot(x: px, y: py, r: r, a: a > 1 ? 1 : a, color: color, lit: lit)
            }
        }
        // how the clouds spread over the circle this frame, for the next one
        let ck = 1 - exp(-dt / 0.25)
        if csn > 8 {
            let mean = cs0 / Double(csn)
            cm += (mean - cm) * ck
            cd += ((max(0, cs1 / Double(csn) - mean * mean)).squareRoot() - cd) * ck
        }
        if ksn > 8 {
            let mean = ks0 / Double(ksn)
            km += (mean - km) * ck
            kd += ((max(0, ks1 / Double(ksn) - mean * mean)).squareRoot() - kd) * ck
        }
        // at rest: it has opened and has its size, nothing is heard, nothing is on its way, and no dot is moving any more
        // but for the twinkle
        let opened = openQ == (shown ? 1 : 0) && sizeQ >= 1
        let resting = opened && mode != .voice && abs(ws[mode.weight] - 1) < 1e-3 && !gOn && moving < 1e-3
        let twinkles = !slow && still < 0.999 && pace > 0
        restFor = resting ? restFor + dt : 0
        twinkling = resting && twinkles
        settled = resting && !twinkles
    }
}

/// What the stars are put on, one by one: its middle, its radius, how strong it is (0…1), which of the sky's colors it has, and how
/// much of the light that was brought lies on it.
private protocol SkyPaper {
    mutating func dot(x: Double, y: Double, r: Double, a: Double, color: Int, lit: Double)
}

private struct CanvasPaper: SkyPaper {
    var context: GraphicsContext
    let whole: Double
    let shades: [GraphicsContext.Shading]

    @inline(__always)
    mutating func dot(x: Double, y: Double, r: Double, a: Double, color: Int, lit: Double) {
        guard color < shades.count else { return }
        context.opacity = whole * a
        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: shades[color])
    }
}

private struct StarPaper: SkyPaper {
    let stars: UnsafeMutablePointer<NightStar>
    let most: Int
    let corner: SIMD2<Float>
    let tones: [SIMD4<Float>]
    let share: [Float]
    var count = 0

    @inline(__always)
    mutating func dot(x: Double, y: Double, r: Double, a: Double, color: Int, lit: Double) {
        guard count < most, color < tones.count else { return }
        let lit = Float(lit), a = Float(a) * (1 - lit)
        stars[count] = NightStar(at: corner + SIMD2(Float(x), Float(y)), radius: Float(r), ink: a * share[color] + lit, color: tones[color] * a + (SpeakGround.isLight ? SpeakGround.ink : SIMD4(repeating: 1)) * lit)
        count += 1
    }
}

/// The starry sky as a view: it fills the box it is given, and the stars come out as it appears. Like the web's, it
/// sleeps once it is still: its frames stop until something changes (its mode, its size, the theme, Reduce Motion), and
/// while the app isn't in front. Decorative: the screen says what it is doing in words.
struct SkyView: View {
    let engine: SkyEngine
    var mode: SkyMode = .rest
    var size: Double = 1
    /// Not shown, its stars fold back into the middle.
    var shown = true
    /// It stands as it is, out of sight: what is on its way instead needs the frames.
    var still = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Nothing moves: no frames until something changes.
    @State private var asleep = false

    var body: some View {
        // (at rest only the twinkle moves: 30 frames a second are enough for it)
        let calm = mode == .rest || mode == .off
        TimelineView(.animation(minimumInterval: 1.0 / (calm ? 30 : 60), paused: asleep || still || scenePhase != .active)) { timeline in
            Canvas { context, size in
                engine.frame(at: timeline.date, size: size, in: &context)
                // (said after the frame, not while the view is being drawn)
                if engine.settled, !asleep {
                    Task { @MainActor in asleep = engine.settled }
                }
            }
        }
        .onChange(of: mode, initial: true) { _, mode in wake { engine.set(mode: mode) } }
        .onChange(of: size, initial: true) { _, size in wake { engine.set(size: size) } }
        .onChange(of: shown, initial: true) { _, shown in wake { engine.set(shown: shown) } }
        .onChange(of: scheme, initial: true) { _, scheme in wake { engine.paint(dark: scheme == .dark) } }
        .onChange(of: reduceMotion, initial: true) { _, reduced in wake { engine.slow = reduced } }
        .accessibilityHidden(true)
    }

    /// Something changed: the sky draws again until it is still once more.
    private func wake(_ change: () -> Void) {
        change()
        asleep = false
    }
}
