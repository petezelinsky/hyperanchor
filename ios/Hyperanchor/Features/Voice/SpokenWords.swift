import SwiftUI
import UIKit

/// What is said, word by word, under the sky (Speak on iPad; SpokenWords.tsx). Each word comes into focus as it arrives
/// (words that arrive together, one after another); the words the recognizer isn't sure of yet are gray; when a word
/// joins a line, the line slides over to stay centered. The newest lines show, as many whole lines as there is room
/// for (four at most), and what was said before them fades out at the top.
/// Each word says where it is (`places`), so the tasks it becomes can fly from it; the words that have flown (`gone`)
/// keep their places, empty.
struct SpokenWords: View {
    let words: [String]
    /// How many of `words` are sure (the rest are still being worked out).
    let sure: Int
    /// The room it has, in points: it shows only whole lines.
    let room: CGFloat
    var gone: Set<Int> = []
    var places: LandingPlaces?

    /// The most lines shown.
    static let lines = 4

    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 22
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// How many words were on screen before: the new ones come in after them, one after another.
    @State private var seen = 0
    @State private var height: CGFloat = 0

    /// A line's height (32 at the default size).
    private var line: CGFloat { (size * 32 / 22).rounded() }

    var body: some View {
        let shown = CGFloat(max(1, min(Self.lines, Int(room / line)))) * line
        let deep = height > shown + 1
        let from = seen
        return WordFlow(space: Self.space(size), line: line) {
            ForEach(words.indices, id: \.self) { i in
                SpokenWord(text: words[i], sure: i < sure, size: size,
                           delay: Double(min(max(0, i - from), 16)) * 0.045)
                    .opacity(gone.contains(i) ? 0 : 1)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SkySpace.name)) } action: { rect in
                        places?.words[i] = rect
                    }
            }
        }
        .animation(reduceMotion ? nil : Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42), value: words.count)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxWidth: .infinity)
        .frame(height: shown, alignment: .bottom)
        .clipped()
        .mask {
            // what was said before the lines in sight fades out at the top
            if deep, !reduceTransparency {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: min(1, 40 / shown))],
                               startPoint: .top, endPoint: .bottom)
            } else {
                Rectangle()
            }
        }
        .onChange(of: words.count) { _, count in seen = count }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.joined(separator: " "))
    }

    /// The width of a space between two words at `size`.
    static func space(_ size: CGFloat) -> CGFloat {
        (" " as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width
    }
}

/// One word: it comes into focus out of a soft blur as it arrives.
private struct SpokenWord: View {
    let text: String
    let sure: Bool
    let size: CGFloat
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        Text(text)
            .font(.system(size: size))
            .tracking(-0.011 * size)
            .foregroundStyle(sure ? Color.ink : .ink3)
            .animation(.easeOut(duration: Tokens.Motion.base), value: sure)
            .fixedSize()
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 5)
            .offset(y: shown || reduceMotion ? 0 : 3)
            .onAppear {
                let comes: Animation = reduceMotion ? Motion.reduced : .timingCurve(0.2, 0.7, 0.2, 1, duration: 0.5).delay(delay)
                withAnimation(comes) { shown = true }
            }
    }
}

/// Words in centered lines, as text wraps: as many as fit on a line, then the next.
private struct WordFlow: Layout {
    let space: CGFloat
    let line: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = Self.rows(subviews.map { $0.sizeThatFits(.unspecified).width }, width: width, space: space)
        let widest = rows.map { $0.width }.max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: CGFloat(rows.count) * line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        for (n, row) in Self.rows(widths, width: bounds.width, space: space).enumerated() {
            var x = bounds.minX + (bounds.width - row.width) / 2
            let y = bounds.minY + CGFloat(n) * line + line / 2
            for i in row.items {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .leading, proposal: .unspecified)
                x += widths[i] + space
            }
        }
    }

    /// The words on each line, and how wide each line is.
    private static func rows(_ widths: [CGFloat], width: CGFloat, space: CGFloat) -> [(items: [Int], width: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat)] = []
        var items: [Int] = []
        var used: CGFloat = 0
        for (i, w) in widths.enumerated() {
            let next = items.isEmpty ? w : used + space + w
            if !items.isEmpty, next > width {
                rows.append((items, used))
                items = [i]
                used = w
            } else {
                items.append(i)
                used = next
            }
        }
        if !items.isEmpty { rows.append((items, used)) }
        return rows
    }
}
