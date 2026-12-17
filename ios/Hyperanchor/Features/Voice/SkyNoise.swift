import Foundation
import SwiftUI

/// The sky's arithmetic (src/components/sky/noise.ts and color.ts): easing, a star's own constants, a soft noise for the
/// clouds, and its colors mixed in OKLab. Pure functions, the same numbers as the web's.
enum SkyMath {
    static let tau = Double.pi * 2

    @inline(__always)
    static func clamp(_ x: Double, _ a: Double, _ b: Double) -> Double {
        x < a ? a : x > b ? b : x
    }

    /// 0 up to `a`, 1 from `b` on, an S-curve between.
    @inline(__always)
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a), 0, 1)
        return t * t * (3 - 2 * t)
    }

    /// The same with a softer start and end (no kink where it leaves 0 or reaches 1).
    @inline(__always)
    static func smoother(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a), 0, 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// A CSS cubic-bezier easing as a function of progress 0…1.
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> @Sendable (Double) -> Double {
        let cx = 3 * x1
        let bx = 3 * (x2 - x1) - cx
        let ax = 1 - cx - bx
        let cy = 3 * y1
        let by = 3 * (y2 - y1) - cy
        let ay = 1 - cy - by
        return { x in
            if x <= 0 { return 0 }
            if x >= 1 { return 1 }
            var u = x
            for _ in 0..<8 {
                let d = (3 * ax * u + 2 * bx) * u + cx
                if abs(d) < 1e-6 { break }
                u -= (((ax * u + bx) * u + cx) * u - x) / d
            }
            return ((ay * u + by) * u + cy) * u
        }
    }

    /// 0…1, always the same for the same three whole numbers: what makes each star its own (32-bit arithmetic, as the
    /// web's `Math.imul`).
    static func hash3(_ i: Int, _ j: Int, _ k: Int) -> Double {
        let sum = Int64(i + 11) * 374_761_393 + Int64(j + 7) * 668_265_263 + Int64(k + 3) * 1_442_695_041
        var h = UInt32(truncatingIfNeeded: sum) &* 1_274_126_177
        h ^= h >> 13
        h = h &* 1_274_126_177
        return Double(h ^ (h >> 16)) / 4_294_967_296
    }

    /// The noise's shuffled table (a seeded mulberry32 shuffle, as the web's), twice over.
    nonisolated(unsafe) private static let perm: UnsafeMutablePointer<Int> = {
        var a: UInt32 = 20261
        func next() -> Double {
            a = a &+ 0x6D2B_79F5
            var t = a
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
        var p = [Int](0..<256)
        for i in stride(from: 255, to: 0, by: -1) {
            let j = Int(next() * Double(i + 1))
            p.swapAt(i, j)
        }
        let table = UnsafeMutablePointer<Int>.allocate(capacity: 512)
        for i in 0..<512 { table[i] = p[i & 255] }
        return table
    }()

    @inline(__always)
    private static func grad(_ hash: Int, _ x: Double, _ y: Double, _ z: Double) -> Double {
        let h = hash & 15
        let u = h < 8 ? x : y
        let v = h < 4 ? y : h == 12 || h == 14 ? x : z
        return ((h & 1) == 0 ? u : -u) + ((h & 2) == 0 ? v : -v)
    }

    /// Soft noise in x, y and time, about −1…1, with no grain of its own (Perlin's): what the clouds are drawn with.
    @_optimize(speed)
    static func gnoise(_ x0: Double, _ y0: Double, _ z0: Double) -> Double {
        let fx = x0.rounded(.down)
        let fy = y0.rounded(.down)
        let fz = z0.rounded(.down)
        let x = x0 - fx
        let y = y0 - fy
        let z = z0 - fz
        let X = Int(fx) & 255
        let Y = Int(fy) & 255
        let Z = Int(fz) & 255
        let P = perm
        let u = x * x * x * (x * (x * 6 - 15) + 10)
        let v = y * y * y * (y * (y * 6 - 15) + 10)
        let w = z * z * z * (z * (z * 6 - 15) + 10)
        let A = P[X] + Y
        let AA = P[A] + Z
        let AB = P[A + 1] + Z
        let B = P[X + 1] + Y
        let BA = P[B] + Z
        let BB = P[B + 1] + Z
        let a0 = grad(P[AA], x, y, z)
        let a1 = grad(P[BA], x - 1, y, z)
        let a2 = grad(P[AB], x, y - 1, z)
        let a3 = grad(P[BB], x - 1, y - 1, z)
        let b0 = grad(P[AA + 1], x, y, z - 1)
        let b1 = grad(P[BA + 1], x - 1, y, z - 1)
        let b2 = grad(P[AB + 1], x, y - 1, z - 1)
        let b3 = grad(P[BB + 1], x - 1, y - 1, z - 1)
        let c0 = a0 + (a1 - a0) * u
        let c1 = a2 + (a3 - a2) * u
        let c2 = b0 + (b1 - b0) * u
        let c3 = b2 + (b3 - b2) * u
        let d0 = c0 + (c1 - c0) * v
        let d1 = c2 + (c3 - c2) * v
        return d0 + (d1 - d0) * w
    }

    // MARK: Colors

    /// Steps from a quiet star's ink to the light, and from the light's cool color to its hot one.
    static let takeSteps = 12
    static let heatSteps = 32

    private static func toLinear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    private static func toGamma(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }
    private static func byte(_ c: Double) -> Int { Int((255 * toGamma(c < 0 ? 0 : c > 1 ? 1 : c)).rounded()) }

    /// sRGB (0…1 each) to OKLab: lightness 0…1 and two color axes.
    static func oklab(_ rgb: (Double, Double, Double)) -> (Double, Double, Double) {
        let r = toLinear(rgb.0)
        let g = toLinear(rgb.1)
        let b = toLinear(rgb.2)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s)
    }

    /// OKLab back to sRGB bytes.
    static func rgb(_ L: Double, _ A: Double, _ B: Double) -> (Int, Int, Int) {
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.291485548 * B, 3)
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b = -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
        return (byte(r), byte(g), byte(b))
    }

    /// Every color a lit dot can take, as bytes: `takeSteps` rows from the quiet ink to the light (how much of it the
    /// dot has taken), each `heatSteps` long from the light's cool color to its hot one. Row 0 is the ink itself.
    static func palette(ink: RGBA, cool: RGBA, hot: RGBA) -> [(Int, Int, Int)] {
        let i = oklab((ink.red, ink.green, ink.blue))
        let a = oklab((cool.red, cool.green, cool.blue))
        let b = oklab((hot.red, hot.green, hot.blue))
        var out: [(Int, Int, Int)] = []
        out.reserveCapacity(takeSteps * heatSteps)
        for q in 0..<takeSteps {
            let k = Double(q) / Double(takeSteps - 1)
            for h in 0..<heatSteps {
                let v = Double(h) / Double(heatSteps - 1)
                let L = a.0 + (b.0 - a.0) * v
                let A = a.1 + (b.1 - a.1) * v
                let B = a.2 + (b.2 - a.2) * v
                out.append(rgb(i.0 + (L - i.0) * k, i.1 + (A - i.1) * k, i.2 + (B - i.2) * k))
            }
        }
        return out
    }

    // MARK: A voice acted out

    private static func hash(_ n: Double) -> Double {
        let v = sin(n * 127.1 + 311.7) * 43758.5453
        return v - v.rounded(.down)
    }

    private static func bell(_ x: Double, _ at: Double, _ width: Double) -> Double {
        let d = (x - at) / width
        return exp(-0.5 * d * d)
    }

    /// A voice acted out, for the sky to hear where there is no microphone to read (src/components/sky/murmur.ts): about
    /// four syllables a second, some louder than others, each with low, middle and high sounds of its own and now and
    /// then a hiss to start with. Sixteen values 0…1 for the moment `t`, in seconds.
    static func murmur(_ t: Double) -> SIMD16<Float> {
        let x = t * 4.3
        let n = x.rounded(.down)
        let f = x - n
        let amp = hash(n) < 0.14 ? 0.25 : 0.5 + 0.5 * hash(n + 0.5)
        // a quick rise and a slower fall
        let v = amp * (f < 0.22 ? 0.5 - 0.5 * cos(f / 0.22 * .pi) : exp(-(f - 0.22) * 2.8))
        let low = 2 + 2.5 * hash(n + 0.1)
        let mid = 5.5 + 3 * hash(n + 0.2)
        let high = 9.5 + 3.5 * hash(n + 0.3)
        let hiss = hash(n + 0.4) < 0.25 && f < 0.15 ? amp * 0.8 * sin(.pi * f / 0.15) : 0
        var out = SIMD16<Float>.zero
        for b in 0..<SkyEngine.bands {
            let bd = Double(b)
            let voice = v * (0.9 * bell(bd, low, 1.45) + bell(bd, mid, 1) + 0.78 * bell(bd, high, 1.05))
            out[b] = Float(min(1, (voice + hiss * smooth(8, 12.5, bd)) * 0.86))
        }
        return out
    }
}
