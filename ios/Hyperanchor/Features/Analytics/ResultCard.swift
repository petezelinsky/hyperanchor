import SwiftUI

/// The period's result, how it compares, and four plain numbers beside it (Head.tsx): one block, with short lines between
/// the numbers that touch neither its frame nor each other. Where the page is narrower, or the text larger, the numbers go
/// under the result, four in a row or two by two.
struct ResultCard: View {
    let page: Stats.Page
    /// "This week", "Last month", "Nov 2 – 8".
    let name: String
    /// The period's tasks are still on their way: a soft band of light stands for every number.
    var blank = false
    /// Its name is said here, over the result.
    var named = true
    @Environment(\.measures) private var measures

    var body: some View {
        let figures = AnalyticsWords.figures(page)
        ViewThatFits(in: .horizontal) {
            if measures.beside { beside(figures) }
            if !measures.phone { under(figures, columns: 4) }
            under(figures, columns: 2)
        }
        .padding(.top, measures.head)
        .padding(.horizontal, measures.side)
        .padding(.bottom, measures.foot)
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
    }

    private var result: some View { Result(page: page, name: name, blank: blank, big: measures.phone ? 50 : 58, named: named) }

    /// Two lines across the block: the big number and the small ones stand on one, their words on the other.
    private func beside(_ figures: [AnalyticsWords.Figure]) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            result.fixedSize()
            Spacer(minLength: measures.snug ? 16 : 24)
            EqualColumns {
                ForEach(figures, id: \.tip) { figure in
                    FigureView(figure: figure, blank: blank, small: measures.snug, gap: 7)
                        .modifier(ShortLine(inset: measures.snug ? 14 : 20))
                }
            }
            .frame(maxWidth: 580)
            .layoutPriority(1)
        }
    }

    private func under(_ figures: [AnalyticsWords.Figure], columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            result
            Rectangle().fill(.line).frame(height: 1)
            ForEach(Array(stride(from: 0, to: figures.count, by: columns)), id: \.self) { row in
                EqualColumns {
                    ForEach(row..<min(row + columns, figures.count), id: \.self) { i in
                        FigureView(figure: figures[i], blank: blank, gap: columns == 2 ? 2 : 7)
                            .modifier(ShortLine(inset: i > row ? 20 : 0))
                    }
                }
            }
        }
    }
}

/// "This week", the tasks done, large, and the one comparison.
private struct Result: View {
    let page: Stats.Page
    let name: String
    let blank: Bool
    let big: CGFloat
    var named = true
    @TextScale(relativeTo: .largeTitle) private var scale: CGFloat

    var body: some View {
        let done = page.total.done
        let versus = blank ? nil : AnalyticsWords.versus(page)
        let size = big * scale, close = -0.05 * size
        VStack(alignment: .leading, spacing: 0) {
            if named { Text(name).analyticsNote() }
            HStack(alignment: .firstTextBaseline, spacing: 10 + close) {
                Text.figures(num(done), close: close)
                    .font(.system(size: size, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                    .modifier(ComesIn(number: num(done)))
                    .stillComing(blank, room: 18, inset: size * 0.18)
                Text(AnalyticsWords.done(done))
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink2)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.leading, -3)
            .padding(.vertical, -size * 0.08)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let up = versus?.up {
                    TrendArrow()
                        .stroke(.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: 12, height: 12)
                        .rotationEffect(.degrees(up ? 0 : 180))
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                }
                // (A space keeps its line when there is nothing to compare.)
                Text(versus?.text ?? " ")
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(num(done)) \(AnalyticsWords.done(done))")
        .accessibilityValue(versus?.text ?? "")
        .accessibilityAddTraits(.isHeader)
    }
}

/// One of the four numbers, and what it is.
private struct FigureView: View {
    let figure: AnalyticsWords.Figure
    let blank: Bool
    var small = false
    let gap: CGFloat
    @TextScale(relativeTo: .title) private var scale: CGFloat

    var body: some View {
        let words = small ? Tokens.Typography.caption : Tokens.Typography.footnote
        let size = (small ? 24 : 26) * scale
        VStack(alignment: .leading, spacing: gap) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(figure.value)
                    .font(.system(size: size))
                    .tracking(-0.02 * size)
                    .foregroundStyle(.ink)
                    .modifier(ComesIn(number: figure.value))
                    .stillComing(blank, room: 8, inset: 2)
                if let of = figure.of, !blank { Text(of).type(words) }
            }
            Text(figure.name).type(words)
        }
        .monospacedDigit()
        .foregroundStyle(.ink3)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.name)
        .accessibilityValue(figure.spoken)
        .help(tr(figure.tip))
    }
}

/// A new number comes in softly in the last one's place, which is gone at once (the web's `.an-head b`).
private struct ComesIn: ViewModifier {
    let number: String

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: number) { view, there in
            view.opacity(there)
        } keyframes: { _ in
            MoveKeyframe(0.0)
            LinearKeyframe(1.0, duration: Tokens.Motion.base, timingCurve: .easeOut)
        }
    }
}

/// The short line before a number that has another on its left, clear of the frame and of the lines around it.
private struct ShortLine: ViewModifier {
    /// From the line to the number; 0: the first in its row, without a line.
    let inset: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(.leading, inset)
            .overlay(alignment: .leading) {
                if inset > 0 { Rectangle().fill(.line2).frame(width: 1).padding(.top, 6).padding(.bottom, 4) }
            }
    }
}

/// Its views side by side in columns of one width: as wide as it is offered, and never too narrow for the widest of them.
private struct EqualColumns: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let least = (sizes.map(\.width).max() ?? 0) * CGFloat(subviews.count)
        return CGSize(width: max(least, proposal.width ?? 0), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = bounds.width / CGFloat(max(1, subviews.count))
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + CGFloat(i) * column, y: bounds.minY), proposal: ProposedViewSize(width: column, height: bounds.height))
        }
    }
}

private extension View {
    /// A number still on its way: a soft band of light in its place, `room` wider on each side than the number would be.
    func stillComing(_ blank: Bool, room: CGFloat, inset: CGFloat) -> some View {
        opacity(blank ? 0 : 1)
            .padding(.horizontal, blank ? room : 0)
            .overlay { if blank { Skeleton(radius: Tokens.Radius.sm).padding(.vertical, inset) } }
    }
}
