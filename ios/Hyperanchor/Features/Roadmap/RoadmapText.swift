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

/// The map's colors (the board's `PAL`), light and dark. The ground and the inks are the app's own; the road behind
/// you, the strands that step back and the ruler's ticks are the map's.
struct RoadmapInks {
    let dark: Bool

    func callAsFunction(_ ink: RoadmapScene.Ink) -> Color {
        switch ink {
        case .land, .hole: hex(dark ? 0x141414 : 0xFFFFFF)
        case .ink: hex(dark ? 0xEDEDED : 0x171717)
        case .ink2: hex(dark ? 0xA3A3A3 : 0x525252)
        case .ink3: hex(dark ? 0x8A8A8A : 0x6B6B6B)
        case .past: hex(dark ? 0x313131 : 0xE2E2E2)
        case .pastHov: hex(dark ? 0x424242 : 0xCDCDCD)
        case .pastOn: hex(dark ? 0x575757 : 0xB3B3B3)
        case .dim: hex(dark ? 0x2C2C2C : 0xE2E2E2)
        case .dimHov: hex(dark ? 0x575757 : 0xC2C2C2)
        case .tick: hex(dark ? 0x404040 : 0xCFCFCF)
        case .halo: dark ? hex(0xEDEDED).opacity(0.08) : hex(0x171717).opacity(0.055)
        case .sel: dark ? hex(0xEDEDED).opacity(0.14) : hex(0x171717).opacity(0.09)
        }
    }

    private func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
