import Foundation

/// The sky's arithmetic (src/components/sky/noise.ts): easing, what makes each star its own, and the soft noise the
/// clouds are drawn with. Plain functions on numbers, giving the web's answers to the last digit
/// (`SkyParityTests` checks them against the web's own output).
enum SkyMath {
    static let tau = Double.pi * 2

    /// `x`, held between `a` and `b`.
    @inline(__always)
    static func clamp(_ x: Double, _ a: Double, _ b: Double) -> Double {
        x < a ? a : x > b ? b : x
    }

    /// 0 up to `a`, 1 from `b` on, an S-curve between.
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a), 0, 1)
        return t * t * (3 - 2 * t)
    }

    /// The same with a softer start and end (no kink where it leaves 0 or reaches 1).
    static func smoother(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a), 0, 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// 0…1, always the same for the same three whole numbers: what makes each star its own (the web's `hash3`, whose
    /// 32-bit integer steps these repeat).
    static func hash3(_ i: Int, _ j: Int, _ k: Int) -> Double {
        let n = (i + 11) * 374_761_393 + (j + 7) * 668_265_263 + (k + 3) * 1_442_695_041
        var h = UInt32(truncatingIfNeeded: n) &* 1_274_126_177
        h ^= h >> 13
        h = h &* 1_274_126_177
        return Double(h ^ (h >> 16)) / 4_294_967_296
    }

    /// A seeded random sequence, 0…1 (the web's `rng`).
    struct Random {
        private var a: UInt32

        init(seed: UInt32) {
            a = seed
        }

        mutating func next() -> Double {
            a = a &+ 0x6D2B_79F5
            var t = a
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
    }
}

/// A CSS cubic-bezier easing as a function of progress 0…1.
struct SkyBezier: Sendable {
    private let ax: Double
    private let bx: Double
    private let cx: Double
    private let ay: Double
    private let by: Double
    private let cy: Double

    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        let cx = 3 * x1
        let bx = 3 * (x2 - x1) - cx
        let cy = 3 * y1
        let by = 3 * (y2 - y1) - cy
        self.cx = cx
        self.bx = bx
        ax = 1 - cx - bx
        self.cy = cy
        self.by = by
        ay = 1 - cy - by
    }

    func callAsFunction(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        var u = x
        for _ in 0..<8 {
            let d = (3 * ax * u + 2 * bx) * u + cx
            if fabs(d) < 1e-6 { break }
            u -= (((ax * u + bx) * u + cx) * u - x) / d
        }
        return ((ay * u + by) * u + cy) * u
    }
}

/// Soft noise in x, y and time, about −1…1, with no grain of its own (Perlin's): what the clouds are drawn with. The
/// table is the web's own, shuffled by the same seeded sequence, so a cloud has the same shape on both. It is made once
/// and kept for the life of the app; reading it is all a frame does.
struct SkyNoise: @unchecked Sendable {
    static let shared = SkyNoise()

    private let p: UnsafeMutablePointer<Int>

    private init() {
        let p = UnsafeMutablePointer<Int>.allocate(capacity: 512)
        p.initialize(repeating: 0, count: 512)
        for i in 0..<256 { p[i] = i }
        var random = SkyMath.Random(seed: 20261)
        var i = 255
        while i > 0 {
            let j = Int(random.next() * Double(i + 1))
            let x = p[i]
            p[i] = p[j]
            p[j] = x
            i -= 1
        }
        for i in 0..<256 { p[256 + i] = p[i] }
        self.p = p
    }

    @inline(__always)
    private static func grad(_ hash: Int, _ x: Double, _ y: Double, _ z: Double) -> Double {
        let h = hash & 15
        let u = h < 8 ? x : y
        let v = h < 4 ? y : h == 12 || h == 14 ? x : z
        return ((h & 1) == 0 ? u : -u) + ((h & 2) == 0 ? v : -v)
    }

    func callAsFunction(_ x0: Double, _ y0: Double, _ z0: Double) -> Double {
        // (what isn't a number has no place in the table: it is quiet there)
        guard x0.isFinite, y0.isFinite, z0.isFinite else { return 0 }
        let fx = floor(x0)
        let fy = floor(y0)
        let fz = floor(z0)
        let x = x0 - fx
        let y = y0 - fy
        let z = z0 - fz
        let X = Int(fx) & 255
        let Y = Int(fy) & 255
        let Z = Int(fz) & 255
        let P = p
        let u = x * x * x * (x * (x * 6 - 15) + 10)
        let v = y * y * y * (y * (y * 6 - 15) + 10)
        let w = z * z * z * (z * (z * 6 - 15) + 10)
        let A = P[X] + Y
        let AA = P[A] + Z
        let AB = P[A + 1] + Z
        let B = P[X + 1] + Y
        let BA = P[B] + Z
        let BB = P[B + 1] + Z
        let a0 = Self.grad(P[AA], x, y, z)
        let a1 = Self.grad(P[BA], x - 1, y, z)
        let a2 = Self.grad(P[AB], x, y - 1, z)
        let a3 = Self.grad(P[BB], x - 1, y - 1, z)
        let b0 = Self.grad(P[AA + 1], x, y, z - 1)
        let b1 = Self.grad(P[BA + 1], x - 1, y, z - 1)
        let b2 = Self.grad(P[AB + 1], x, y - 1, z - 1)
        let b3 = Self.grad(P[BB + 1], x - 1, y - 1, z - 1)
        let c0 = a0 + (a1 - a0) * u
        let c1 = a2 + (a3 - a2) * u
        let c2 = b0 + (b1 - b0) * u
        let c3 = b2 + (b3 - b2) * u
        let d0 = c0 + (c1 - c0) * v
        let d1 = c2 + (c3 - c2) * v
        return d0 + (d1 - d0) * w
    }
}
