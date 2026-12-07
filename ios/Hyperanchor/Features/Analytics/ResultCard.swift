import SwiftUI

/// The period's result in one framed block (`Head` in AnalyticsView.tsx): "This week" and the tasks done, large, with
/// one comparison under them, and beside it four plain numbers (pace, active days, effort, left open), a hairline
/// between each. As on the web, the block folds by the page's width: the numbers go under the result, four in a row,
/// then two by two; larger text folds it sooner.
struct ResultCard: View {
    let page: Stats.Page
    /// "This week", "Last month", "Nov 2 – 8".
    let name: String
    /// A short window (the iPad on its side): a little less air, as on the web.
    var tight = false
    @Environment(\.analyticsWidth) private var room

    var body: some View {
        let figures = AnalyticsWords.figures(page)
        Group {
            if room <= Fold.phone {
                stacked(figures, columns: 2)
            } else if room <= Fold.head {
                ViewThatFits(in: .horizontal) {
                    stacked(figures, columns: 4)
                    stacked(figures, columns: 2)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    side(figures)
                    stacked(figures, columns: 4)
                    stacked(figures, columns: 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
    }

    /// The number done: 58 points, 52 on a narrower page (50 on a short window), 48 on a phone.
    private var big: CGFloat { room <= Fold.phone ? 48 : room <= Fold.snug ? 52 : tight ? 50 : 58 }

    private var result: some View {
        Result(page: page, name: name, big: big)
            .padding(.horizontal, room <= Fold.phone ? 18 : room <= Fold.snug ? 20 : 24)
            .padding(.vertical, room <= Fold.phone ? 16 : tight ? 14 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The row: the result, then the four numbers, as tall as the result.
    private func side(_ figures: [AnalyticsWords.Figure]) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            result
            ForEach(figures, id: \.name) { figure in
                FigureView(figure: figure)
                    .padding(.leading, room <= Fold.close ? 14 : room <= Fold.snug ? 18 : 22)
                    .padding(.trailing, room <= Fold.close ? 14 : room <= Fold.snug ? 18 : 24)
                    .padding(.top, tight ? 14 : 18)
                    .padding(.bottom, tight ? 16 : 20)
                    .frame(maxHeight: .infinity, alignment: .bottomLeading)
                    .overlay(alignment: .leading) { Rectangle().fill(.line).frame(width: 1) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The result on top, the numbers under it in `columns` columns.
    private func stacked(_ figures: [AnalyticsWords.Figure], columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            result
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(stride(from: 0, to: figures.count, by: columns)), id: \.self) { row in
                    GridRow {
                        ForEach(row..<min(row + columns, figures.count), id: \.self) { i in
                            FigureView(figure: figures[i], wraps: true)
                                .padding(.horizontal, 18)
                                .padding(.top, 14)
                                .padding(.bottom, 16)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                                .overlay(alignment: .leading) {
                                    if i % columns > 0 { Rectangle().fill(.line).frame(width: 1) }
                                }
                                .overlay(alignment: .top) { Rectangle().fill(.line).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }
}

/// "This week", the number done, large, and the one comparison.
private struct Result: View {
    let page: Stats.Page
    let name: String
    /// The number's size, growing with the text (set by `big`).
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52
    @ScaledMetric(relativeTo: .subheadline) private var arrow: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(page: Stats.Page, name: String, big: CGFloat) {
        self.page = page
        self.name = name
        _size = ScaledMetric(wrappedValue: big, relativeTo: .largeTitle)
    }

    var body: some View {
        let done = page.total.done
        let noun = AnalyticsWords.noun(done)
        let vs = AnalyticsWords.comparison(page)
        VStack(alignment: .leading, spacing: 0) {
            Text(name)
                .type(Tokens.Typography.footnote, weight: .medium)
                .foregroundStyle(.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Stats.num(done))
                    .font(.system(size: size, weight: .light))
                    .tracking(-0.055 * size)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: Double(done)))
                    .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: done)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(noun)
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.leading, -3)
            .padding(.top, 2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let direction = vs.direction {
                    TrendArrow()
                        .stroke(.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: arrow, height: arrow)
                        .rotationEffect(.degrees(direction == .down ? 180 : 0))
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                }
                Text(vs.text)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(Stats.num(done)) \(noun). \(vs.text).")
        .accessibilityAddTraits(.isHeader)
    }
}

/// One of the four numbers: what it is, the number, a few words under it. In the row, each keeps to one line; under
/// the result (`wraps`), the words may take a second line when the text is large.
private struct FigureView: View {
    let figure: AnalyticsWords.Figure
    var wraps = false
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(figure.name)
                .type(Tokens.Typography.caption, weight: .medium)
                .foregroundStyle(.ink3)
            Text(figure.value)
                .font(.system(size: size))
                .tracking(-0.02 * size)
                .monospacedDigit()
                .foregroundStyle(.ink)
                .padding(.top, 6)
            Text(figure.note)
                .type(Tokens.Typography.caption)
                .foregroundStyle(.ink3)
                .padding(.top, 2)
        }
        .lineLimit(wraps ? 2 : 1)
        .fixedSize(horizontal: !wraps, vertical: wraps)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(figure.name): \(figure.value), \(figure.note)")
    }
}
