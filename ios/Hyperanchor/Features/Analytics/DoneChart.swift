import SwiftUI

/// The period as bars, one a day (a month, for a year): done in ink, what isn't an empty outline, each with its number on
/// top (DoneChart.tsx). A month has too many bars for that, and a very busy year too long numbers: there light lines carry
/// the scale, its numbers beside the chart. The average is a dashed line behind the bars. One bar is always picked, and its
/// tasks stand under the chart (beside it where there is room): at first today's, or the latest there are; a tap picks
/// another, and so does a finger that runs along them. A month of the year opens from there, on the same page; a day doesn't.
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
    /// The day (or the month) that was picked. In a period without it, the chart picks for itself.
    @State private var picked: DayKey?
    /// The bar a finger is on as it runs along them, or a pointer.
    @State private var under: Int?
    /// All the tasks of a bar are asked for.
    @State private var all: Stats.Unit?

    var body: some View {
        let layout = measures.stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 20))
        let empty = blank ? nil : AnalyticsWords.empty(page)
        ChartCard {
            if measures.stacked { heading }
        } plot: {
            layout {
                VStack(spacing: 0) {
                    // (Side by side, each has its own name over it.)
                    if !measures.stacked { heading }
                    chart.overlay {
                        if let empty { EmptyPeriod(sentence: empty.sentence, action: empty.action, act: onBack) }
                    }
                }
                if empty == nil {
                    Rectangle().fill(.line).frame(width: measures.stacked ? nil : 1, height: measures.stacked ? 1 : nil)
                    tasks.frame(width: measures.stacked ? nil : measures.width < 740 ? 180 : measures.width < 920 ? 220 : 260)
                }
            }
        }
        .layoutValue(key: PageColumn.ChartHeight.self, value: measures.stacked && empty == nil ? 284 + PickedBar.height : 300)
        .sheet(item: $all) { PickedSheet(unit: $0, today: today, month: page.period == .year) }
    }

    // MARK: The bar that is picked

    /// Today's, once something is done; or the latest that has something done. None in a period with nothing in it.
    private var pick: Int? {
        guard page.total.all > 0 else { return nil }
        return page.units.firstIndex { $0.start == picked } ?? page.units.lastIndex { $0.tally.done > 0 }
            ?? page.units.firstIndex { $0.when == .now } ?? page.units.count - 1
    }

    private var tasks: some View {
        // (While the period's tasks are on their way they have their room already.)
        let here = !blank && pick != nil
        return Group {
            if measures.stacked { picked(room: nil) } else { GeometryReader { picked(room: $0.size.height) } }
        }
        // (Its first line stands in the middle of its room.)
        .padding(.top, -12)
        .opacity(here ? 1 : 0)
        .allowsHitTesting(here)
        .accessibilityHidden(!here)
    }

    private func picked(room: CGFloat?) -> PickedBar {
        let unit = page.units[pick ?? 0], month = page.period == .year
        let opens = month && (unit.when == .past || unit.when == .now)
        return PickedBar(unit: unit, today: today, month: month, room: room, onOpen: opens ? { onOpen(unit) } : nil) { all = unit }
    }

    /// Beside a month's thin bar there may be nothing: a tap means the bar.
    private func near(_ i: Int) -> Int {
        guard page.period == .month, page.units[i].tally.all == 0 else { return i }
        return [i - 1, i + 1, i - 2, i + 2].first { page.units.indices.contains($0) && page.units[$0].tally.all > 0 } ?? i
    }

    // MARK: The chart

    private var chart: some View {
        let lines = AnalyticsWords.lines(page)
        let ruled = !lines.isEmpty
        return VStack(spacing: 9) {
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
    }

    // MARK: Title and legend

    private var heading: some View {
        let title = Text(AnalyticsWords.chartTitle(page.period)).analyticsTitle()
        let legend = HStack(spacing: 14) {
            ForEach(AnalyticsWords.legend(page), id: \.self) { key in
                HStack(spacing: 6) {
                    swatch(key)
                    Text(key.word)
                }
            }
        }
        .type(Tokens.Typography.caption)
        .foregroundStyle(.ink3)
        .fixedSize()
        .accessibilityHidden(true)
        // (While a finger is on the bars it is said here what it is on: over the hand, and over no bar.)
        let bar = under.flatMap { page.units.indices.contains($0) ? page.units[$0] : nil }
        let told = bar.map { AnalyticsWords.told($0, today: today, month: page.period == .year) }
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
            // (Large text and long words: the legend stays within the card.)
            VStack(alignment: .leading, spacing: 2) {
                title
                legend.dynamicTypeSize(...DynamicTypeSize.large)
            }
        }
        .opacity(told == nil ? 1 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            if let told {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(told.name)
                        .type(Tokens.Typography.callout, weight: .semibold)
                        .foregroundStyle(.ink)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    ToldLines(lines: told.lines).foregroundStyle(.ink2)
                }
                .monospacedDigit()
                .lineLimit(1)
                .contentTransition(.identity)
                .accessibilityHidden(true)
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
        }, round: month || (year && measures.phone) ? 4 : 7, line: month ? 1 : 1.5, lit: under)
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
                Mark(told: AnalyticsWords.told(unit, today: today, month: year), done: unit.tally.done, top: up(Double(unit.tally.all)))
            }, reach: .init(over: ruled ? 10 : 24, under: 30, slim: year ? 0.08 : month ? 0 : 0.12, radius: month ? 5 : 10), scrubs: true,
                    pick: pick == nil ? nil : Binding(get: { pick ?? 0 }, set: { picked = page.units[$0].start }),
                    near: near, runs: { under = $0 })
                .allowsHitTesting(pick != nil)
        }
    }

    /// The names under the bars.
    private var names: some View {
        let pick = pick
        return HStack(spacing: 0) {
            ForEach(Array(page.units.enumerated()), id: \.offset) { i, unit in
                let name = name(i, pick), on = pick.map { $0 == i } ?? (unit.when == .now)
                // (A long word for today, under a month's last bar, ends with the chart and not past the card.)
                let ends = page.period == .month && i == page.units.count - 1 && name.count > 5
                Text(name)
                    .type(Tokens.Typography.caption, weight: on ? .semibold : .medium)
                    .foregroundStyle(on ? .ink : .ink3)
                    .monospacedDigit()
                    .fixedSize()
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: ends ? .trailing : .center)
            }
        }
        // (Seven names stand in a phone's width.)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }

    /// In a month the picked day has its date there, and the names too close to it make way.
    private func name(_ i: Int, _ pick: Int?) -> String {
        func usual(_ i: Int) -> String {
            let axis = AnalyticsWords.axis(page.units[i], page.period, today: today)
            return measures.phone ? axis.short : axis.wide
        }
        let name = usual(i)
        guard page.period == .month, let pick else { return name }
        let there = usual(pick), date = there.isEmpty ? String(page.units[pick].start.day) : there
        if i == pick { return date }
        return abs(i - pick) < (max(name.count, date.count) > 2 ? 4 : 3) ? "" : name
    }

    // MARK: The scale of a ruled chart

    /// As wide as the scale's widest number; nothing where the bars have their own.
    @ViewBuilder
    private func margin(_ lines: [Int]) -> some View {
        if let widest = lines.last { number(widest).hidden() }
    }

    private func number(_ n: Int) -> some View {
        Text(num(n))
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
