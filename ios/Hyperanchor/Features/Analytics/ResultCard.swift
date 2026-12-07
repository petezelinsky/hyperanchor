import SwiftUI

/// The period's result in one framed block: "This week" and the tasks done, large, with one comparison under them, and
/// beside it four plain numbers (per day, active days, effort, left open), a hairline between each. Where the row
/// doesn't fit, the numbers go under the result: four in a row, or two by two (phones).
struct ResultCard: View {
    let page: Stats.Page
    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        Group {
            if narrow {
                stacked(columns: 2)
            } else {
                ViewThatFits(in: .horizontal) {
                    side
                    stacked(columns: 4)
                    stacked(columns: 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
    }

    /// The board's row: the result, then the four numbers, as tall as the result.
    private var side: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Result(page: page)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(page.figures.enumerated()), id: \.offset) { _, figure in
                FigureView(figure: figure)
                    .padding(.leading, 22)
                    .padding(.trailing, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
                    .frame(minWidth: 104, maxHeight: .infinity, alignment: .bottomLeading)
                    .overlay(alignment: .leading) { Rectangle().fill(.line).frame(width: 1) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The result on top, the numbers under it in `columns` columns.
    private func stacked(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Result(page: page)
                .padding(.horizontal, narrow ? 20 : 24)
                .padding(.top, narrow ? 16 : 18)
                .padding(.bottom, narrow ? 16 : 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(stride(from: 0, to: page.figures.count, by: columns)), id: \.self) { row in
                    GridRow {
                        ForEach(row..<min(row + columns, page.figures.count), id: \.self) { i in
                            FigureView(figure: page.figures[i], wraps: true)
                                .padding(.leading, narrow ? 20 : 22)
                                .padding(.trailing, narrow ? 12 : 24)
                                .padding(.top, narrow ? 14 : 18)
                                .padding(.bottom, narrow ? 16 : 20)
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
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 58
    @ScaledMetric(relativeTo: .subheadline) private var arrow: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.heading)
                .type(Tokens.Typography.footnote, weight: .medium)
                .foregroundStyle(.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(page.total)
                    .font(.system(size: big, weight: .light))
                    .tracking(-0.055 * big)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: Double(page.tally.done)))
                    .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: page.tally.done)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(page.totalWord)
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.leading, -3)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if page.trend != .flat {
                    TrendArrow()
                        .stroke(.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: arrow, height: arrow)
                        .rotationEffect(.degrees(page.trend == .down ? 180 : 0))
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                }
                Text(page.comparison)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(page.spokenHead)
    }
}

/// One of the four numbers: what it is, the number, a few words under it. In the row, each keeps to one line; under
/// the result (`wraps`), the words may take a second line when the text is large.
private struct FigureView: View {
    let figure: Stats.Page.Figure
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
