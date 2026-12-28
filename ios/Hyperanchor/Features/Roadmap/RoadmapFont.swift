import CoreText
import SwiftUI
import UIKit

/// The Roadmap's type: iOS's own font at the sizes the map is laid out in (`RoadmapLayout`), and how wide words come out in
/// it. The map has to know that before it can place anything, so every width is measured once and kept.
@MainActor
final class RoadmapFont {
    static let shared = RoadmapFont()

    private static let hundred = UIFont.systemFont(ofSize: 100)
    /// From one line of words to the next, by their size.
    static let lead = Double(hundred.lineHeight) / 100
    /// From the top of a line down to the middle of its capitals, by their size: what stands on the road stands level with it.
    static let middle = Double(hundred.ascender - hundred.capHeight / 2) / 100

    private struct Key: Hashable {
        let text: String
        let size: Double
        let weight: Int
    }

    private var fonts: [Key: UIFont] = [:]
    private var widths: [Key: Double] = [:]

    func width(_ text: String, _ size: Double, _ weight: Int) -> Double {
        let key = Key(text: text, size: size, weight: weight)
        if let known = widths[key] { return known }
        // (Words come and go as they are typed: what was measured long ago isn't kept forever.)
        if widths.count > 4000 { widths.removeAll(keepingCapacity: true) }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(size, weight)]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        widths[key] = width
        return width
    }

    private func font(_ size: Double, _ weight: Int) -> UIFont {
        let key = Key(text: "", size: size, weight: weight)
        if let known = fonts[key] { return known }
        let made = UIFont.systemFont(ofSize: size, weight: weight >= 600 ? .semibold : weight >= 500 ? .medium : .regular)
        fonts[key] = made
        return made
    }

    static func weight(_ weight: Int) -> Font.Weight { weight >= 600 ? .semibold : weight >= 500 ? .medium : .regular }
}
