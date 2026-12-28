import SwiftUI
import UIKit

// SwiftUI colors from the generated tokens. Neutrals are static (they adapt to light/dark on their own);
// accent colors depend on the person's choice and come from the environment as a `Palette`.

extension RGBA {
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: opacity) }
}

extension ThemeColor {
    /// Resolves to the light or dark value for the trait collection it's drawn in.
    var uiColor: UIColor {
        let light = light.uiColor
        let dark = dark.uiColor
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    var color: Color { Color(uiColor: uiColor) }

    /// With Increase Contrast on, `stronger` instead (the quiet grays become readable at 4.5:1).
    func increasingContrast(to stronger: ThemeColor) -> Color {
        let normal = uiColor
        let high = stronger.uiColor
        return Color(uiColor: UIColor { $0.accessibilityContrast == .high ? high.resolvedColor(with: $0) : normal.resolvedColor(with: $0) })
    }

    /// `share` of this color and the rest of `other` (the web's `color-mix`).
    func mixed(_ share: Double, with other: ThemeColor) -> ThemeColor {
        func mix(_ a: RGBA, _ b: RGBA) -> RGBA {
            let channel = { (x: Double, y: Double) in UInt32(((x * share + y * (1 - share)) * 255).rounded()) }
            return RGBA(hex: channel(a.red, b.red) << 16 | channel(a.green, b.green) << 8 | channel(a.blue, b.blue))
        }
        return ThemeColor(light: mix(light, other.light), dark: mix(dark, other.dark))
    }
}

/// Every color of the theme, made once. They are read whenever something is drawn; made anew each time, a color would
/// count as another one, and what it paints would be drawn again for nothing.
private enum Made {
    static let canvas = Tokens.canvas.color
    static let surface = Tokens.surface.color
    static let surface2 = Tokens.surface2.color
    static let surface3 = Tokens.surface3.color
    static let elevated = Tokens.elevated.color
    static let sheetGray = Tokens.sheetGray.color
    static let sheetCard = Tokens.sheetCard.color
    static let sheetBand = Tokens.sheetBand.color
    static let glassFill = Tokens.glass.color
    static let scrim = Tokens.scrim.color
    static let ink = Tokens.ink.color
    static let ink2 = Tokens.ink2.color
    static let ink3 = Tokens.ink3.increasingContrast(to: Tokens.ink2)
    static let ink3Gone = Tokens.ink2.mixed(0.92, with: Tokens.ink).color
    static let ink4 = Tokens.ink4.increasingContrast(to: Tokens.ink3)
    static let line = Tokens.line.increasingContrast(to: Tokens.line2)
    static let line2 = Tokens.line2.color
    static let checkRing = Tokens.checkRing.increasingContrast(to: Tokens.ink3)
    static let primaryFill = Tokens.primary.color
    static let onPrimary = Tokens.onPrimary.color
    static let onAccent = Tokens.onAccent.color
    static let greenInk = Tokens.greenInk.color
    static let greenSoft = Tokens.greenSoft.color
    static let redInk = Tokens.redInk.color
    static let redSoft = Tokens.redSoft.color
    static let groove = Tokens.groove.color
    static let thumb = Tokens.thumb.color
    static let knob = Tokens.knob.color
    static let road = Tokens.road.color
    static let roadEdge = Tokens.roadEdge.increasingContrast(to: Tokens.checkRing)
    static let roadDone = Tokens.roadDone.increasingContrast(to: Tokens.ink3)
}

extension ShapeStyle where Self == Color {
    static var canvas: Color { Made.canvas }
    static var surface: Color { Made.surface }
    static var surface2: Color { Made.surface2 }
    static var surface3: Color { Made.surface3 }
    static var elevated: Color { Made.elevated }
    /// A sheet in the sidebar's gray (the AI summary on iPhone), and a recessed band inside a white sheet (a goal's Done
    /// and Next): the canvas in light; in dark a sheet is raised above the dimmed page, and its band a step under it.
    static var sheetGray: Color { Made.sheetGray }
    /// A card of rows on a sheet in `sheetGray` (Settings): white in light, a step above the sheet in dark.
    static var sheetCard: Color { Made.sheetCard }
    static var sheetBand: Color { Made.sheetBand }
    static var glassFill: Color { Made.glassFill }
    static var scrim: Color { Made.scrim }
    static var ink: Color { Made.ink }
    static var ink2: Color { Made.ink2 }
    static var ink3: Color { Made.ink3 }
    /// `ink3` on a day gone by, which is drawn at 80 % (`dayGone`): a tone stronger, so it still reads at 4.5:1 there.
    static var ink3Gone: Color { Made.ink3Gone }
    static var ink4: Color { Made.ink4 }
    static var line: Color { Made.line }
    static var line2: Color { Made.line2 }
    static var checkRing: Color { Made.checkRing }
    /// Primary buttons: black in light, near-white in dark.
    static var primaryFill: Color { Made.primaryFill }
    static var onPrimary: Color { Made.onPrimary }
    static var onAccent: Color { Made.onAccent }
    static var greenInk: Color { Made.greenInk }
    static var greenSoft: Color { Made.greenSoft }
    static var redInk: Color { Made.redInk }
    static var redSoft: Color { Made.redSoft }
    /// The track of a quiet two-way choice, what slides in it, and a switch's knob while it's off.
    static var groove: Color { Made.groove }
    static var thumb: Color { Made.thumb }
    static var knob: Color { Made.knob }
    /// The Roadmap's roads: every one but the one you are on; the edges of one with nothing planned on it yet; and what
    /// is done, behind you.
    static var road: Color { Made.road }
    static var roadEdge: Color { Made.roadEdge }
    static var roadDone: Color { Made.roadDone }
}

/// The accent colors for the chosen accent. The accent means one thing everywhere: today, done, progress.
struct Palette: Equatable, Sendable {
    let choice: AccentChoice
    let accent: Color
    /// The accent behind text (4.5:1 against `onAccent`): today's date, a filled tile.
    let accentSolid: Color
    /// Text and marks on the accent: white, or dark text on graphite's light accent in dark mode.
    let onAccent: Color
    let accentInk: Color
    let accentSoft: Color
    let accentTrack: Color
    let accentUIColor: UIColor

    init(_ choice: AccentChoice) {
        let p = choice.palette
        self.choice = choice
        accent = p.accent.color
        accentSolid = p.accentSolid.color
        onAccent = p.onAccent.color
        accentInk = p.accentInk.color
        accentSoft = p.accentSoft.color
        accentTrack = p.accentTrack.color
        accentUIColor = p.accent.uiColor
    }

    static func == (a: Palette, b: Palette) -> Bool { a.choice == b.choice }
}

extension EnvironmentValues {
    @Entry var palette = Palette(.default)
}

// MARK: - Edges

/// What stands off the page is told by its edge alone: the 1-point ring of the web's `shadow-lift`, `shadow-sheet` and
/// `shadow-float`. On iPhone and iPad nothing throws a shadow: what comes over the page dims it, or is glass.
private struct ElevationModifier<S: InsettableShape>: ViewModifier {
    let shadow: ThemeShadow
    let shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        // (In the tokens the ring is the layer that only spreads.)
        let ring = (scheme == .dark ? shadow.dark : shadow.light).first { $0.blur == 0 && $0.spread > 0 }
        content
            .overlay { if let ring { shape.strokeBorder(Color(uiColor: ring.color.uiColor), lineWidth: ring.spread) } }
    }
}

extension View {
    /// The edge of the web's `shadow-lift` / `shadow-sheet` / `shadow-float`, around `shape`.
    func elevation<S: InsettableShape>(_ shadow: ThemeShadow, in shape: S) -> some View {
        modifier(ElevationModifier(shadow: shadow, shape: shape))
    }

    func elevation(_ shadow: ThemeShadow, cornerRadius: CGFloat) -> some View {
        elevation(shadow, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
