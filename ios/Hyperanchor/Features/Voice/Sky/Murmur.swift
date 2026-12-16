import Foundation

/// A voice acted out (src/components/sky/murmur.ts), for the sky to hear where there is no microphone to read (the demo
/// and the UI tests): about four syllables a second, some louder than others, each with low, middle and high sounds of
/// its own and now and then a hiss to start with. The caller decides when it talks and when it pauses.
enum Murmur {
    private static func hash(_ n: Double) -> Double {
        let v = sin(n * 127.1 + 311.7) * 43758.5453
        return v - floor(v)
    }

    private static func bell(_ x: Double, _ at: Double, _ width: Double) -> Double {
        let d = (x - at) / width
        return exp(-0.5 * d * d)
    }

    /// The 16 bands (0…1, low to high) of the acted voice at `t` seconds, and how loud it is (the loudest band).
    static func bands(at t: Double) -> SIMD16<Float> {
        let x = t * 4.3
        let n = floor(x)
        let f = x - n
        let amp = hash(n) < 0.14 ? 0.25 : 0.5 + 0.5 * hash(n + 0.5)
        // a quick rise and a slower fall
        let v = amp * (f < 0.22 ? 0.5 - 0.5 * cos((f / 0.22) * Double.pi) : exp(-(f - 0.22) * 2.8))
        let low = 2 + 2.5 * hash(n + 0.1)
        let mid = 5.5 + 3 * hash(n + 0.2)
        let high = 9.5 + 3.5 * hash(n + 0.3)
        let hiss = hash(n + 0.4) < 0.25 && f < 0.15 ? amp * 0.8 * sin((Double.pi * f) / 0.15) : 0
        var out = SIMD16<Float>.zero
        for b in 0..<SkyEngine.bandCount {
            let band = Double(b)
            let voice = v * (0.9 * bell(band, low, 1.45) + bell(band, mid, 1) + 0.78 * bell(band, high, 1.05))
            let value = (voice + hiss * SkyMath.smooth(8, 12.5, band)) * 0.86
            out[b] = Float(value < 1 ? value : 1)
        }
        return out
    }
}
