import CoreText
import SwiftUI
import UIKit

/// The map's words as Core Text sets them: how wide they are (the scene places words by it) and their letters'
/// outlines, so a word can wear a ring of the ground around its letters, as the board's canvas gives it
/// (`strokeText` under `fillText`). Kept once made: the map draws the same few dozen words on every frame.
@MainActor
final class RoadmapText {
    static let shared = RoadmapText()

    struct Line {
        let width: Double
        /// From the middle of the line down to its baseline (the canvas's `textBaseline = "middle"`: half of the
        /// font's ascent less its descent).
        let drop: Double
        /// The letters' outlines, the line starting at x = 0 on a baseline at y = 0; nil when a letter has none (an
        /// emoji): then the line is set as text.
        let path: Path?
        let line: CTLine
    }

    private struct Key: Hashable {
        let text: String
        let size: Double
        let weight: Int
    }

    private var lines: [Key: Line] = [:]

    func width(_ text: String, _ font: RoadmapScene.Font) -> Double { line(text, font).width }

    func line(_ text: String, _ font: RoadmapScene.Font) -> Line {
        let key = Key(text: text, size: font.size, weight: font.weight)
        if let made = lines[key] { return made }
        let made = Self.make(text, font)
        if lines.count > 4000 { lines.removeAll() }
        lines[key] = made
        return made
    }

    static func uiFont(_ font: RoadmapScene.Font) -> UIFont {
        let weight: UIFont.Weight = font.weight >= 600 ? .semibold : font.weight >= 500 ? .medium : .regular
        return .systemFont(ofSize: font.size, weight: weight)
    }

    private static func make(_ text: String, _ font: RoadmapScene.Font) -> Line {
        let ct = uiFont(font) as CTFont
        let attributes: [NSAttributedString.Key: Any] = [
            .font: ct,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let drop = (CTFontGetAscent(ct) - CTFontGetDescent(ct)) / 2

        let outline = CGMutablePath()
        var whole = true
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            // A letter the font lacks comes from another font (its run says which).
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String].map { unsafeBitCast($0 as AnyObject, to: CTFont.self) } ?? ct
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, at) in zip(glyphs, positions) {
                // Flipped: Core Text's letters stand on a y-up baseline, the map's y runs down.
                var place = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: at.x, ty: -at.y)
                if let letter = CTFontCreatePathForGlyph(runFont, glyph, &place) {
                    outline.addPath(letter)
                } else {
                    var box = CGRect.zero
                    CTFontGetBoundingRectsForGlyphs(runFont, .default, [glyph], &box, 1)
                    if !box.isEmpty { whole = false }      // a letter with no outline (a color emoji): set it as text
                }
            }
        }
        return Line(width: width, drop: drop, path: whole ? Path(outline) : nil, line: line)
    }
}

/// The map's colors (the web's `PAL_TOKENS`): the app's ground and inks, and the map's own grays, read for one
/// appearance once rather than for every shape of every frame.
struct RoadmapInks {
    private let land, ink, ink2, ink3, past, pastHov, pastOn, dim, dimHov, tick, halo, sel: Color

    init(dark: Bool) {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        func read(_ token: ThemeColor) -> Color { Color(uiColor: token.uiColor.resolvedColor(with: traits)) }
        land = read(Tokens.surface)
        ink = read(Tokens.ink)
        ink2 = read(Tokens.ink2)
        ink3 = read(Tokens.ink3)
        past = read(Tokens.mapPast)
        pastHov = read(Tokens.mapPastHover)
        pastOn = read(Tokens.mapPastOn)
        dim = read(Tokens.mapDim)
        dimHov = read(Tokens.mapDimHover)
        tick = read(Tokens.mapTick)
        halo = read(Tokens.mapHalo)
        sel = read(Tokens.mapSelect)
    }

    func callAsFunction(_ which: RoadmapScene.Ink) -> Color {
        switch which {
        case .land: land
        case .ink: ink
        case .ink2: ink2
        case .ink3: ink3
        case .past: past
        case .pastHov: pastHov
        case .pastOn: pastOn
        case .dim: dim
        case .dimHov: dimHov
        case .tick: tick
        case .halo: halo
        case .sel: sel
        }
    }
}

// MARK: - Dynamic Type

/// How much Dynamic Type grows the words of a text style: 1 at the default size, about 1.24 for body at XXL. Scaled
/// from a hundred, as `@ScaledMetric` rounds to the pixel grid: from a base of 1 it stays at 1 on a 2x screen until
/// the largest sizes.
@propertyWrapper
struct RoadmapTextScale: DynamicProperty {
    @ScaledMetric private var scaled: CGFloat

    init() { self.init(relativeTo: .body) }

    init(relativeTo style: Font.TextStyle) {
        _scaled = ScaledMetric(wrappedValue: 100, relativeTo: style)
    }

    var wrappedValue: CGFloat { scaled / 100 }
}
