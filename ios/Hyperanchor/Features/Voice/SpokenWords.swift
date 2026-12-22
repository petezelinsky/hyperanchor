import SwiftUI

/// What is said, under the sky (SpokenWords.tsx): each word comes into focus as it is heard, the ones the listener is
/// sure of in ink and the one still being worked out in gray, centered; the newest lines show, what was said before them
/// fading out at the top. Words that have become tasks go, and the rest close up.
struct SpokenWords: View {
    let words: [SpeakScreen.Word]
    /// How many lines show.
    let lines: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var lineHeight = SpeakRoom.line
    /// The room between two words (a space, at this size).
    @ScaledMetric(relativeTo: .title2) private var space: CGFloat = 5.5
    /// More was said than shows: the top line fades.
    @State private var deep = false

    private var slide: Animation { Motion.choose(Motion.out(Tokens.Motion.move), reduceMotion: reduceMotion) }

    var body: some View {
        let room = CGFloat(lines) * lineHeight
        WordFlow(space: space, lineHeight: lineHeight) {
            ForEach(words) { word in
                Text(word.text)
                    .foregroundStyle(word.sure ? .ink : .ink3)
                    .animation(Motion.out(), value: word.sure)
                    .modifier(WordArrives(order: word.order))
                    .transition(GoesOutOfFocus(reduceMotion: reduceMotion).animation(Motion.out(Tokens.Motion.fast)))
            }
        }
        .font(.title2)
        .tracking(-0.2)
        .multilineTextAlignment(.center)
        // The words move over as the line they are on fills, and up as a new line starts. (Where words before them have
        // gone, a moment later: their place is clear by then.)
        .animation(slide.delay(0.1), value: words.first?.id)
        .animation(slide, value: words.map(\.id))
        .onGeometryChange(for: Bool.self) { $0.size.height > room + 1 } action: { deep = $0 }
        // As tall as what was said, up to so many lines: then the newest stay in sight.
        .frame(maxWidth: .infinity, maxHeight: room, alignment: .bottom)
        .fixedSize(horizontal: false, vertical: true)
        .mask {
            // (only the top edge cuts: a word in a blur reaches past the others)
            LinearGradient(stops: [.init(color: deep ? .clear : .black, location: 0), .init(color: .black, location: 0.3)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.horizontal, -8)
                .padding(.bottom, -8)
        }
        // Read as one sentence, not word by word.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.map(\.text).joined(separator: " "))
    }
}

/// A word heard comes into focus where it stays: out of a soft blur, settling up 4 points (with Reduce Motion it only
/// fades in). Words that came together come one after another.
private struct WordArrives: ViewModifier {
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 6)
            .offset(y: shown || reduceMotion ? 0 : 4)
            .onAppear {
                withAnimation(Motion.out(Tokens.Motion.fold).delay(0.045 * Double(min(order, 16)))) { shown = true }
            }
    }
}

/// A word whose task is in the list goes the way it came.
private struct GoesOutOfFocus: Transition {
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let gone = phase == .didDisappear
        content
            .opacity(gone ? 0 : 1)
            .blur(radius: gone && !reduceMotion ? 6 : 0)
    }
}

/// Words as a paragraph, each its own view: they fill a line, then start the next, every line centered. A word wider
/// than the paragraph wraps inside itself (languages written without spaces come as one piece).
struct WordFlow: Layout {
    var space: CGFloat
    var lineHeight: CGFloat

    private struct Line {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if !line.items.isEmpty, line.width + space + size.width > width {
                lines.append(line)
                line = Line()
            }
            line.width += (line.items.isEmpty ? 0 : space) + size.width
            line.height = max(line.height, size.height, lineHeight)
            line.items.append((i, size))
        }
        if !line.items.isEmpty { lines.append(line) }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let lines = lines(subviews, width: width)
        let widest = lines.map(\.width).max() ?? 0
        return CGSize(width: width.isFinite ? width : widest, height: lines.reduce(0) { $0 + $1.height })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(subviews, width: bounds.width) {
            var x = bounds.minX + (bounds.width - line.width) / 2
            for item in line.items {
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y + (line.height - item.size.height) / 2),
                    proposal: ProposedViewSize(width: min(item.size.width, bounds.width), height: item.size.height))
                x += item.size.width + space
            }
            y += line.height
        }
    }
}
