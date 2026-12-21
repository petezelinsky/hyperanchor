import SwiftUI

/// What is said, under the sky (SpokenWords.tsx): each word comes into focus as it is heard, the ones the listener is
/// sure of in ink and the one still being worked out in gray, centered; the newest four lines show, what was said
/// before them fading out at the top. While it is written down and sorted the words go quiet (gray), waiting.
struct SpokenWords: View {
    let said: String
    let saying: String
    /// What was said is being written down or sorted: it waits, quieter.
    var quiet = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var lineHeight: CGFloat = 32
    /// The room between two words (a space, at this size).
    @ScaledMetric(relativeTo: .title2) private var space: CGFloat = 5.5
    /// More was said than shows: the top line fades.
    @State private var deep = false

    var body: some View {
        let sure = Self.words(said)
        let all = sure + Self.words(saying)
        let room = 4 * lineHeight
        WordFlow(space: space, lineHeight: lineHeight) {
            ForEach(all.indices, id: \.self) { i in
                Text(all[i])
                    .foregroundStyle(quiet || i >= sure.count ? Color.ink3 : .ink)
                    .modifier(WordArrives())
            }
        }
        .font(.title2)
        .tracking(-0.2)
        .multilineTextAlignment(.center)
        // (the words move over as the line they are on fills, and up as a new line starts)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.28), value: all.count)
        .animation(.easeOut(duration: Tokens.Motion.base), value: quiet)
        .animation(.easeOut(duration: Tokens.Motion.base), value: sure.count)
        .onGeometryChange(for: Bool.self) { $0.size.height > room + 1 } action: { deep = $0 }
        // As tall as what was said, up to four lines: then the newest stay in sight.
        .frame(maxWidth: .infinity, maxHeight: room, alignment: .bottom)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .mask {
            LinearGradient(stops: [.init(color: deep ? .clear : .black, location: 0), .init(color: .black, location: 0.3)],
                           startPoint: .top, endPoint: .bottom)
        }
        // Read as one sentence, not word by word.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([said, saying].filter { !$0.isEmpty }.joined(separator: " "))
    }

    nonisolated static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

/// A word heard comes into focus where it stays: out of a soft blur, settling up 4 points (with Reduce Motion it only
/// fades in).
private struct WordArrives: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 6)
            .offset(y: shown || reduceMotion ? 0 : 4)
            .onAppear { withAnimation(.easeOut(duration: 0.35)) { shown = true } }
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

/// A task just added by voice, as it lies in its list: its box, its title (two lines at most) with its note quietly
/// under it, and its day at the end.
struct AddedCard: View {
    let task: TaskDraft
    let day: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CheckCircle(checked: false, size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                if !task.notes.isEmpty {
                    Text(task.notes)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(Color.ink3)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(day)
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(Color.ink3)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 50)
        .background { TaskCardFace(done: false, picked: false) }
        .accessibilityElement(children: .combine)
    }
}

/// A task just found comes in out of a soft blur, settling up 8 points (the web's `summary-in`, 620 ms), the first after
/// 120 ms and each next one 70 ms later; with Reduce Motion it only fades in. Shown once: `done` forgets it.
struct ComingIn: ViewModifier {
    /// Its place among the tasks that came in together; nil once it has been shown.
    let order: Int?
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let hidden = order != nil && !shown
        content
            .opacity(hidden ? 0 : 1)
            .blur(radius: hidden && !reduceMotion ? 8 : 0)
            .offset(y: hidden && !reduceMotion ? 8 : 0)
            .onAppear {
                guard let order else { return }
                let delay = 0.12 + 0.07 * Double(order)
                withAnimation((reduceMotion ? Motion.out(Tokens.Motion.fast) : Motion.out(0.62)).delay(delay)) {
                    shown = true
                } completion: {
                    done()
                }
            }
    }
}

/// "✓ 3 tasks added": said once they are tasks.
struct AddedNote: View {
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark").font(.icon(12))
            Text(VoiceCopy.added(count)).font(.token(Tokens.Typography.callout))
        }
        .foregroundStyle(Color.ink2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("speak.added")
    }
}
