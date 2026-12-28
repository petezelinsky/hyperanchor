import SwiftUI

/// Speak is always in the dark, whatever theme the person is in, and its own button takes them there. One sheet of dots lies
/// over the whole window, and both the sign on the button and the sky that listens are pieces of it. At the touch the sign's own
/// dots begin to swell, and the next ones after them, until they run together into the night; a wave of light rises out of the button
/// behind it, and every dot it takes glides the last bit of the way to its place. What the wave leaves in the sky stays there, and
/// all the while its light draws together round the sky's middle: first the sides of the wave go out, then the sky is full, then the
/// light gathers in its heart, and what is left of it there is the breath of a sky that listens (`SkyEngine`). It is one movement:
/// each of its curves runs from the touch to the breath, sets off from rest and comes to rest, and none begins where another ends.
/// After the talk it gets light (`Dawn`).
struct Night: Equatable {
    /// The button it comes out of: its middle, and how far the dots of its sign stand from each other.
    var from: CGPoint
    var dots: CGFloat = 4.6
    /// The page is dark, and the sign light.
    var lit = false
    /// The sky: its middle, and its radius.
    var sky: CGPoint
    var skyRadius: CGFloat = 200
    var window: CGSize

    /// How much of the way before it is grain, and how wide the wave of light is; both grow as they leave the button, most of it over
    /// the first `opens` points.
    private static let soft: CGFloat = 150, wide: CGFloat = 264, opens: CGFloat = 80
    /// How far a dot runs with the wave to its place.
    private static let run: CGFloat = 26
    /// How quick everything is (`comes(_:)`: the larger, the sooner): the dark; the light behind it; that light drawing together round the
    /// sky's middle, and coming to rest there; the dots left on the page going out, from the farthest in.
    private static let dark = 6.2, light = 6.3, draws = 6.0, settles = 3.2, leaves = 6.4
    /// What the sky was given goes out as slowly as this, from this moment on (seconds).
    private static let fades = 1.7, given = 0.8
    private static let leaving: CGFloat = 230
    /// Only the sky is left; and nothing of the light that was brought.
    static let comes = 1.2, rests = 5.0
    /// Where the clock is, on every iPhone.
    static let clock = CGPoint(x: 60, y: 30)

    /// Where the button is when nothing says so: beside the field at the foot of the page.
    static func sign(in window: SpeakWindow) -> CGPoint {
        CGPoint(x: window.size.width - 41, y: window.size.height - window.insets.bottom - 76)
    }

    /// How far the window's farthest corner is from a point.
    private func corner(_ p: CGPoint) -> CGFloat { hypot(max(p.x, window.width - p.x), max(p.y, window.height - p.y)) }

    /// Every movement here: from rest, and to rest, 0…1. Quick off, and long in coming to a stop.
    private static func comes(_ x: Double) -> Double { x <= 0 ? 0 : 1 - (1 + x) * exp(-x) }

    /// The grain before the front. At the touch it is the sign itself: its dots, as large as they are there.
    private func soft(_ front: CGFloat) -> CGFloat { 8 * dots + (Self.soft - 8 * dots) * Self.comes((front - sets) / Self.opens) }
    private var sets: CGFloat { -4.4 * dots }

    /// How far from the button its front is, so long after the touch (seconds).
    private func front(_ time: Double) -> CGFloat { sets + (1.12 * corner(from) + 320 - sets) * Self.comes(Self.dark * time) }

    /// How far the light has got by then: over the sky to its farther side, and no farther. (It sets off a few frames behind the dark.)
    private func light(_ time: Double) -> CGFloat { rises + (middle + 1.4 * skyRadius - rises) * Self.comes(Self.light * time) }
    private var rises: CGFloat { -6 * dots }

    /// When it has got to the sky's middle (seconds after the touch).
    var lands: Double {
        var (from, to) = (0.0, Self.comes)
        for _ in 0..<20 {
            let at = (from + to) / 2
            if light(at) < middle { from = at } else { to = at }
        }
        return to
    }

    /// It has come over a point: half of what is there is in the dark.
    func isOver(_ point: CGPoint, at time: Double) -> Bool {
        let front = front(time)
        return time > 0 && hypot(point.x - from.x, point.y - from.y) - 0.45 * soft(front) <= front
    }

    /// The light has gone by there as well, all but the end of it.
    func isPast(_ point: CGPoint, at time: Double) -> Bool {
        let wave = wave(at: time)
        return time > 0 && hypot(point.x - from.x, point.y - from.y) + 0.25 * wave.wide <= wave.front
    }

    /// The light at one moment, as `Night.metal` has it.
    struct Wave {
        /// How far from the button the wave's front is, how wide it is, and how far a dot runs with it.
        var front: Double, wide: Double, run: Double
        /// How much there is of the wave by now, and of what it left in the sky.
        var crest: Double, held: Double
        /// How far from the sky's middle the wave still reaches, and any light; how far the dots are drawn in there with it.
        var beam: Double, near: Double, pull: Double
        /// The button's middle, the sky's, and the sky's radius.
        var x: Double, y: Double, skyX: Double, skyY: Double, sky: Double

        /// What it does to a dot of the sheet, by its place: how much of it is there, how much light is on it, how large that makes it
        /// (1: as large as they get), and where it is by now. (`luck`: the dot's own, 0…1. Some let go of the light sooner than others.)
        @inline(__always)
        func dot(_ px: Double, _ py: Double, luck: Double) -> (there: Double, light: Double, size: Double, x: Double, y: Double) {
            let dx = px - x, dy = py - y, r = max(0.001, (dx * dx + dy * dy).squareRoot()), past = front - r
            guard past > 0 else { return (0, 0, 0, px, py) }
            let there = SkyMath.smooth(0, 0.16 * wide, past), left = 1 - min(1, past / (0.95 * wide))
            let short = run * SkyMath.smooth(16, 150, r) * left * left * left
            let inX = skyX - px, inY = skyY - py, far = (inX * inX + inY * inY).squareRoot()
            let on = crest * (1 - SkyMath.smooth(0.14 * wide, wide, past)) * (1 - SkyMath.smooth(0.8 * beam, 1.2 * beam, far + (luck - 0.5) * 60))
            let stays = pow(held, 1.5 - luck) * (1 - SkyMath.smooth(0.8 * sky, 1.2 * sky, far)) * (1 - on)
            let all = there * (1 - SkyMath.smooth(0.8 * near - 8, 1.2 * near + 8, far + (luck - 0.5) * 0.3 * near))
            // (Brightest in the middle, where it draws together.)
            let heart = exp(-5 * far * far / (sky * sky))
            return (there, all * (on * (0.5 + 0.45 * luck) + stays * (1 - 0.4 * (1 - luck) * (1 - 0.8 * heart))),
                    all * (on + stays * (0.46 + (0.3 + 0.2 * heart) * held)) * (0.74 + 0.34 * luck),
                    px - dx / r * short + inX * pull, py - dy / r * short + inY * pull)
        }
    }

    /// (`corner`: where the points are counted from.)
    func wave(at time: Double, from corner: CGPoint = .zero) -> Wave {
        let front = light(time), ahead = middle - front, crest = 1 - SkyMath.smoother(0.3, 0.86, time)
        // (As the light gathers, the dots are drawn in with it a little, and let go again.)
        let turn = max(0, time - lands + 0.12) / 0.34
        return Wave(front: front, wide: 7 + Self.wide * Self.comes((front - rises) / Self.opens), run: Self.run * crest, crest: crest,
                    held: (1 - Self.comes(Self.fades * max(0, time - Self.given))) * (1 - SkyMath.smoother(2, Self.rests, time)),
                    beam: skyRadius + 0.57 * (ahead + hypot(ahead, 0.35 * skyRadius)),
                    near: skyRadius * (0.27 + 0.7 * (1 - Self.comes(Self.settles * time))) + (middle + 0.4 * skyRadius) * (1 - Self.comes(Self.draws * time)),
                    pull: 0.075 * turn * turn * exp(2 - 2 * turn),
                    x: from.x - corner.x, y: from.y - corner.y, skyX: sky.x - corner.x, skyY: sky.y - corner.y, sky: skyRadius)
    }

    /// How far from the button the sky begins.
    private var own: CGFloat { max(60, middle - skyRadius) }
    /// How far from it the sky's middle is.
    private var middle: CGFloat { hypot(from.x - sky.x, from.y - sky.y) }

    /// All that `Night.metal` has to know of it, so long after the touch.
    func write(_ now: inout NightNow, at time: Double) {
        let dark = front(time), wave = wave(at: time), far = corner(sky) - skyRadius + Self.leaving + 60, into = -0.5 * skyRadius - 60
        now.window = SIMD2(window)
        now.button = SIMD2(from)
        now.sky = SIMD2(sky)
        now.fine = Float(dots)
        now.wide = Float(SkyEngine.pitch)
        now.radius = Float(skyRadius)
        now.own = Float(own)
        now.front = Float(dark)
        now.glow = Float(wave.front)
        now.crest = Float(wave.wide)
        now.run = Float(wave.run)
        now.wave = Float(wave.crest)
        now.held = Float(wave.held)
        now.beam = Float(wave.beam)
        now.near = Float(wave.near)
        now.pull = Float(wave.pull)
        now.soft = Float(soft(dark))
        now.speed = Float((light(time + 1 / 240) - light(time - 1 / 240)) * 120)
        now.leaves = Float(far + (into - far) * Self.comes(Self.leaves * (time - 0.14)))
        now.leaving = Float(Self.leaving)
        now.lit = lit ? 1 : 0
        // (Round the button they stand closer than in the sky: a few more on every side.)
        let first = SIMD2(Int32((-sky.x / SkyEngine.pitch).rounded(.down)) - 9, Int32((-sky.y / SkyEngine.pitch).rounded(.down)) - 9)
        let last = SIMD2(Int32(((window.width - sky.x) / SkyEngine.pitch).rounded(.up)) + 9, Int32(((window.height - sky.y) / SkyEngine.pitch).rounded(.up)) + 9)
        now.first = first
        now.count = last &- first &+ 1
    }
}

/// The way out of the night: it gets light. What was said and the buttons are gone at the touch, and the dark lifts from the whole
/// page at almost the same time, a little sooner where the finger is; its stars, let go, drift apart a little as they go out. Nothing
/// runs over the screen and nothing flies. The page is there under it from the first moment, in the person's own theme, and answers the
/// next touch.
struct Dawn: Equatable {
    /// Where it was pressed, and the window it is in.
    var from: CGPoint
    var window: CGSize
    /// The page is dark as well.
    var lit = false

    /// How much later it begins in the farthest corner, and how long a place takes to get light (seconds).
    private static let spreads = 0.17, lifts = 0.43
    static let lasts = spreads + lifts
    /// How far what stands in the night goes up as it goes out.
    private static let rises = 8.0
    /// And how much farther the sky's stars are from its middle by then.
    private static let parts = 0.2

    private var far: CGFloat { max(1, hypot(max(from.x, window.width - from.x), max(from.y, window.height - from.y))) }

    /// How light it is at a point, so long after the touch (0…1).
    func light(at x: Double, _ y: Double, after time: Double) -> Double {
        SkyMath.smooth(0, 1, (time - Self.spreads * hypot(x - from.x, y - from.y) / far) / Self.lifts)
    }

    /// What `Night.metal` has to know of it, so long after the touch.
    func write(_ now: inout NightNow, at time: Double) {
        now.pressed = SIMD2(from)
        now.far = Float(far)
        now.dawn = Float(time)
        now.spreads = Float(Self.spreads)
        now.lifts = Float(Self.lifts)
        now.rises = Float(Self.rises)
        now.parts = Float(Self.parts)
    }
}

private extension SIMD2<Float> {
    init(_ p: CGPoint) { self.init(Float(p.x), Float(p.y)) }
    init(_ s: CGSize) { self.init(Float(s.width), Float(s.height)) }
}

extension EnvironmentValues {
    /// The buttons are flat: over the night there is nothing for glass to show, and it doesn't fade with what is round it.
    @Entry var withoutGlass = false
}

/// The clock, and what stands beside it, while Speak is open. iOS colors them by what it finds under them, a moment late: as the
/// night comes and goes they would be gone for a while. A window with nothing in it, in front of the page's, says it in time.
@MainActor
enum NightClock {
    private static var front: UIWindow?

    private final class Over: UIViewController {
        var style: UIStatusBarStyle
        init(_ style: UIStatusBarStyle) {
            self.style = style
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }
        override var preferredStatusBarStyle: UIStatusBarStyle { style }
    }

    /// What is under them now: the night, or a dark page; or a light one.
    static func isOver(dark: Bool) {
        let style = dark ? UIStatusBarStyle.lightContent : .darkContent
        if let over = front?.rootViewController as? Over {
            guard over.style != style else { return }
            over.style = style
            return over.setNeedsStatusBarAppearanceUpdate()
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = Over(style)
        window.windowLevel = .normal + 1
        window.isUserInteractionEnabled = false
        window.isHidden = false
        front = window
    }

    /// It is the page's own business again.
    static func rest() {
        front?.isHidden = true
        front = nil
    }
}
