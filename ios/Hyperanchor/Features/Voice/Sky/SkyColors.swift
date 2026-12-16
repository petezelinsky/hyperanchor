import Foundation

/// The sky's colors (src/components/sky/color.ts), mixed in OKLab so a dot's color runs from its quiet ink through the
/// light without going muddy: every color a lit dot can take, worked out once for each theme from the tokens
/// `sky-star`, `sky-cloud` and `sky-hot`.
struct SkyPalette: Equatable, Sendable {
    /// An sRGB color in bytes, as the web's canvas gets it.
    struct RGB: Equatable, Sendable {
        let r: UInt8
        let g: UInt8
        let b: UInt8
    }

    /// Steps from a quiet star's ink to the light, and from the light's cool color to its hot one.
    static let takeSteps = 12
    static let heatSteps = 32

    /// `takeSteps` rows from the quiet ink to the light (how much of it the dot has taken), each `heatSteps` long from
    /// the light's cool color to its hot one. Row 0 is the ink itself.
    let colors: [RGB]
    /// How strong a quiet star's ink is, and how soon the light comes to solid: a light star means a night sky, whose
    /// quiet stars are fainter and whose light comes to solid sooner.
    let inkA: Double
    let litA: Double

    init(star: RGBA, cloud: RGBA, hot: RGBA) {
        let ink = (star.red, star.green, star.blue)
        let night = Self.oklab(ink).0 > 0.6
        inkA = night ? 0.24 : 0.3
        litA = night ? 1.6 : 1.25
        colors = Self.palette(ink: ink, cool: (cloud.red, cloud.green, cloud.blue), hot: (hot.red, hot.green, hot.blue))
    }

    /// The sky in the light theme (night ink on paper) or the dark one (starlight with a blue light).
    static func themed(dark: Bool) -> SkyPalette {
        dark
            ? SkyPalette(star: Tokens.skyStar.dark, cloud: Tokens.skyCloud.dark, hot: Tokens.skyHot.dark)
            : SkyPalette(star: Tokens.skyStar.light, cloud: Tokens.skyCloud.light, hot: Tokens.skyHot.light)
    }

    static let light = themed(dark: false)
    static let dark = themed(dark: true)

    // MARK: OKLab

    private static func toLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func toGamma(_ c: Double) -> Double {
        c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
    }

    private static func byte(_ c: Double) -> UInt8 {
        UInt8((255 * toGamma(c < 0 ? 0 : c > 1 ? 1 : c)).rounded())
    }

    /// sRGB (0…1 each) to OKLab: lightness 0…1 and two color axes.
    static func oklab(_ rgb: (Double, Double, Double)) -> (Double, Double, Double) {
        let r = toLinear(rgb.0)
        let g = toLinear(rgb.1)
        let b = toLinear(rgb.2)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (
            0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
        )
    }

    /// OKLab back to sRGB bytes.
    private static func rgb(_ L: Double, _ A: Double, _ B: Double) -> RGB {
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3)
        let m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3)
        let s = pow(L - 0.0894841775 * A - 1.291485548 * B, 3)
        let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let b = -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
        return RGB(r: byte(r), g: byte(g), b: byte(b))
    }

    static func palette(ink: (Double, Double, Double), cool: (Double, Double, Double), hot: (Double, Double, Double)) -> [RGB] {
        let i = oklab(ink)
        let a = oklab(cool)
        let b = oklab(hot)
        var out: [RGB] = []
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
}
