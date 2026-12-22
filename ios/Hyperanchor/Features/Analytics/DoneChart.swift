import SwiftUI

/// The period as bars, one a day (a month, for a year): done in ink, what isn't an empty outline, each with its number on
/// top (DoneChart.tsx). A month has too many bars for that, and a very busy year too long numbers: there light lines carry
/// the scale, its numbers beside the chart. The average is a dashed line behind the bars. Pointing at a bar says what it
/// holds: a tap, or a finger sliding along the bars. A month of the year opens, on the same page; a day doesn't.
struct DoneChart: View {
    let page: Stats.Page
    let today: DayKey
    /// A month of the year, gone by or running.
    let onOpen: (Stats.Unit) -> Void
    /// The way back to now from an empty period gone by.
    let onBack: () -> Void
    /// The period's tasks are still on their way: nothing is said to be missing yet.
    var blank = false
    @Environment(\.measures) private var measures
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lines = AnalyticsWords.lines(page)
        let ruled = !lines.isEmpty
        ChartCard {
            heading
        } plot: {
            VStack(spacing: 9) {
                HStack(spacing: 12) {
                    margin(lines)
                    bars(ruled: ruled)
                }
                .background { if ruled { scale(lines) } }
                HStack(spacing: 12) {
                    margin(lines)
                    names
                }
            }
            .padding(.top, ruled ? 20 : 34)
            .overlay {
                if !blank, let empty = AnalyticsWords.empty(page) {
                    EmptyPeriod(sentence: empty.sentence, action: empty.action, act: onBack)
                }
            }
        }
    }

    // MARK: Title and legend

    private var heading: some View {
        let title = Text(AnalyticsWords.chartTitle(page.period)).analyticsTitle()
        let legend = HStack(spacing: 14) {
            ForEach(AnalyticsWords.legend(page), id: \.self) { key in
                HStack(spacing: 6) {
                    swatch(key)
                    Text(key.rawValue)
                }
            }
        }
        .type(Tokens.Typography.caption)
        .foregroundStyle(.ink3)
        .fixedSize()
        .accessibilityHidden(true)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                title
                Spacer(minLength: 16)
                legend
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                legend
            }
        }
    }

    @ViewBuilder
    private func swatch(_ key: AnalyticsWords.Key) -> some View {
        let box = RoundedRectangle(cornerRadius: 3, style: .continuous)
        switch key {
        case .done: box.fill(.ink).frame(width: 10, height: 10)
        case .open: box.strokeBorder(.checkRing, lineWidth: 1.5).frame(width: 10, height: 10)
        case .average: AverageLine().fill(.ink3).frame(width: 14, height: 1.5)
        }
    }

    // MARK: The bars

    private func up(_ n: Double) -> CGFloat { n / Double(page.scale.top) }

    private func bars(ruled: Bool) -> some View {
        let (month, year) = (page.period == .month, page.period == .year)
        return Bars(bars: page.units.map { unit in
            let number = ruled ? nil : AnalyticsWords.number(unit, page.period)
            return Bars.Bar(done: up(Double(unit.tally.done)), open: up(Double(unit.tally.open + unit.tally.planned)),
                            number: number?.done ?? "", rest: number?.all ?? "")
        }, round: month || (year && measures.phone) ? 4 : 7, line: month ? 1 : 1.5)
        .background {
            GeometryReader { geo in
                if let pace = page.pace, pace > 0 {
                    AverageLine()
                        .fill(.ink4)
                        .frame(height: 1.5)
                        .offset(y: geo.size.height * (1 - up(pace)) - 0.75)
                        .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.move), value: up(pace))
                }
            }
        }
        .overlay {
            Pointed(label: AnalyticsWords.chartSummary(page, today: today), marks: page.units.map { unit in
                Mark(told: AnalyticsWords.told(unit, today: today, month: year), done: unit.tally.done, top: up(Double(unit.tally.all)),
                     opens: year && (unit.when == .past || unit.when == .now))
            }, reach: .init(over: ruled ? 10 : 24, under: 30, room: ruled ? 16 : 28, slim: year ? 0.08 : 0.12, radius: month ? 6 : 10), scrubs: true) {
                onOpen(page.units[$0])
            }
        }
    }

    /// The names under the bars.
    private var names: some View {
        HStack(spacing: 0) {
            ForEach(Array(page.units.enumerated()), id: \.offset) { _, unit in
                let name = AnalyticsWords.axis(unit, page.period, today: today)
                Text(measures.phone ? name.short : name.wide)
                    .type(Tokens.Typography.caption, weight: unit.when == .now ? .semibold : .medium)
                    .foregroundStyle(unit.when == .now ? .ink : .ink3)
                    .monospacedDigit()
                    .fixedSize()
                    .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: The scale of a ruled chart

    /// As wide as the scale's widest number; nothing where the bars have their own.
    @ViewBuilder
    private func margin(_ lines: [Int]) -> some View {
        if let widest = lines.last { number(widest).hidden() }
    }

    private func number(_ n: Int) -> some View {
        Text(Stats.num(n))
            .type(Tokens.Typography.caption2)
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .fixedSize()
    }

    /// The light lines, their numbers in the margin.
    private func scale(_ lines: [Int]) -> some View {
        GeometryReader { geo in
            ForEach(lines, id: \.self) { n in
                HStack(spacing: 12) {
                    margin(lines).overlay(alignment: .leading) { number(n) }
                    Rectangle().fill(.line).frame(height: 1)
                }
                .frame(height: 0)
                .offset(y: geo.size.height * (1 - up(Double(n))))
            }
        }
        .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.move), value: page.scale)
        .accessibilityHidden(true)
    }
}

/// Nothing in the period: a sentence over the empty chart; for one gone by, with the way back to now.
private struct EmptyPeriod: View {
    let sentence: String
    let action: String?
    let act: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(sentence).foregroundStyle(.ink2)
            if let action {
                Button(action: act) {
                    Text(action)
                        .fontWeight(.medium)
                        .underline(color: .ink4)
                        .foregroundStyle(.ink)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
        .type(Tokens.Typography.body)
        .multilineTextAlignment(.center)
    }
}
