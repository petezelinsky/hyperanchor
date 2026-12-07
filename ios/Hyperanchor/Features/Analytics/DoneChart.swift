import SwiftUI

/// "Done per day" ("Done per month" for a year): a bar a day, done in ink, left open in gray, planned paler, on a scale
/// of three or four lines; the average dashed, with its value beside it; today named under its bar. Pointing at a bar —
/// a tap, touch and hold then slide, or the iPad's pointer — shows what that day held on a dark card above it.
/// VoiceOver reads each bar, and offers the chart as an audio graph.
struct DoneChart: View {
    let chart: Stats.Page.Chart
    /// The plot's own height (iPhone); nil: as tall as the card is given (iPad), down to the board's 90 points.
    var plotHeight: CGFloat?

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var labelLine: CGFloat = 16
    @State private var pointing = Pointing()
    @State private var grown = false
    @State private var gutters = Gutters()

    private struct Gutters: Equatable {
        var scale: CGFloat = 0
        var average: CGFloat = 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.leading, 4)
                .padding(.bottom, 14)
            plot
        }
        .padding(.leading, narrow ? 16 : 20)
        .padding(.trailing, narrow ? 16 : 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: plotHeight == nil ? .infinity : nil, alignment: .topLeading)
        .analyticsCard()
        .onAppear { grown = true }
        .sensoryFeedback(.selection, trigger: pointing.picked) { _, new in new != nil }
    }

    // MARK: Title and legend

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                Text(chart.title).analyticsTitle()
                Spacer(minLength: 0)
                legend
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(chart.title).analyticsTitle()
                legend
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            LegendItem(kind: .done)
            if chart.anyOpen { LegendItem(kind: .open) }
            if chart.anyPlanned { LegendItem(kind: .planned) }
            if chart.hasAverage { LegendItem(kind: .average) }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    // MARK: The plot

    /// Lines of the labels under the bars: a week on a phone puts the date under the weekday.
    private var twoLineLabels: Bool { narrow && chart.period == .week }
    private var labelRoom: CGFloat { 10 + labelLine * (twoLineLabels ? 2 : 1) + 4 }

    private var plot: some View {
        HStack(spacing: 0) {
            // The scale's room: as wide as its widest number, 10 points clear of the bars.
            ZStack {
                ForEach(chart.ticks, id: \.label) { Text($0.label) }
            }
            .type(Tokens.Typography.caption2)
            .monospacedDigit()
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gutters.scale = $0 }
            .padding(.trailing, 10)
            area
                .frame(height: plotHeight)
                .frame(minHeight: plotHeight == nil ? 90 : nil, maxHeight: plotHeight == nil ? .infinity : nil)
            // The average's room, on the right.
            Text(chart.averageLabel)
                .type(Tokens.Typography.caption2, weight: .semibold)
                .monospacedDigit()
                .fixedSize()
                .hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gutters.average = $0 }
                .padding(.leading, 8)
                .frame(width: chart.hasAverage ? nil : 0)
        }
        .padding(.top, 8)
        .padding(.bottom, labelRoom)
    }

    private var area: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = max(1, chart.bars.count)
            let slot = w / CGFloat(count)
            let month = chart.period == .month
            ZStack(alignment: .topLeading) {
                grid(w: w, h: h)
                if let i = pointing.picked, chart.bars.indices.contains(i) {
                    // Behind the bar pointed at, and its label: a soft column.
                    RoundedRectangle(cornerRadius: month ? 7 : 12, style: .continuous)
                        .fill(.surface3)
                        .frame(width: slot * (month ? 0.92 : 0.76), height: h + 10 + labelRoom - 4)
                        .position(x: slot * (CGFloat(i) + 0.5), y: (h + labelRoom - 4) / 2 - 5)
                }
                ForEach(chart.bars) { bar in
                    BarStack(bar: bar, width: barWidth(slot), corner: corner, height: h)
                        .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
                        .opacity(grown || !reduceMotion ? 1 : 0)
                        .animation(grow(bar.index), value: grown)
                        .frame(width: slot, height: h, alignment: .bottom)
                        .position(x: slot * (CGFloat(bar.index) + 0.5), y: h / 2)
                }
                if chart.hasAverage { average(w: w, h: h) }
                ForEach(chart.bars) { bar in
                    XLabel(bar: bar, lines: labelLines(bar, slot: slot))
                        .frame(width: 0, height: 0, alignment: .top)
                        .position(x: slot * (CGFloat(bar.index) + 0.5), y: h + 10)
                }
                PointerPad { event in
                    pointing.apply(event) { p in
                        let i = Int(p.x / slot)
                        return chart.bars.indices.contains(i) ? i : nil
                    }
                }
                .frame(width: w, height: h + 10 + labelRoom - 4)
                .position(x: w / 2, y: (h + labelRoom - 4) / 2 + 5)
                if let i = pointing.picked, chart.bars.indices.contains(i) {
                    let bar = chart.bars[i]
                    PointCard(title: bar.name, lines: Array(bar.lines.prefix(2)))
                        .modifier(PointCardPlacement(
                            anchor: CGPoint(x: slot * (CGFloat(i) + 0.5), y: h * (1 - bar.stack / 100) - 14),
                            bounds: -(gutters.scale + 10)...(w + (chart.hasAverage ? gutters.average + 8 : 0))
                        ))
                        .onTapGesture { pointing.clear() }
                        .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.fast)))
                        .id(i)
                }
                // VoiceOver: each bar, in order.
                ForEach(chart.bars) { bar in
                    Color.clear
                        .frame(width: slot, height: h)
                        .position(x: slot * (CGFloat(bar.index) + 0.5), y: h / 2)
                        .accessibilityElement()
                        .accessibilityLabel(bar.spoken)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chart.spoken)
        .accessibilityChartDescriptor(AudioGraph(chart: chart))
    }

    private var corner: CGFloat {
        switch chart.period {
        case .week: 7
        case .month: 4
        case .year: 6
        }
    }

    /// The board's widths (44, 15, 30), narrower where a slot can't hold them.
    private func barWidth(_ slot: CGFloat) -> CGFloat {
        switch chart.period {
        case .week: min(44, slot * 0.62)
        case .month: min(15, slot * 0.6)
        case .year: min(30, slot * 0.6)
        }
    }

    /// The bars grow from the baseline one after another (with Reduce Motion they fade in).
    private func grow(_ index: Int) -> Animation {
        reduceMotion ? Motion.reduced : Motion.out(0.62).delay(Double(min(index, 30)) * 0.018)
    }

    private func labelLines(_ bar: Stats.Page.Bar, slot: CGFloat) -> [String] {
        if twoLineLabels {
            return [bar.now ? "Today" : Dates.dayShort(bar.start), String(bar.start.day)]
        }
        if chart.period == .year && slot < 30 {
            // Too little room for "Jan": its first letter.
            return [String(bar.label.prefix(1))]
        }
        return [bar.label]
    }

    private func grid(w: CGFloat, h: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(chart.ticks.enumerated()), id: \.offset) { i, tick in
                let y = h * (1 - tick.position / 100)
                Rectangle()
                    .fill(i == 0 ? Color.line2 : .line)
                    .frame(width: w, height: 1)
                    .position(x: w / 2, y: y - 0.5)
                Text(tick.label)
                    .type(Tokens.Typography.caption2)
                    .foregroundStyle(.ink3)
                    .monospacedDigit()
                    .fixedSize()
                    .frame(width: 0, height: 0, alignment: .trailing)
                    .position(x: -10, y: y)
            }
        }
        .accessibilityHidden(true)
    }

    private func average(w: CGFloat, h: CGFloat) -> some View {
        let y = h * (1 - chart.averagePosition / 100)
        return ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: w, y: y))
            }
            .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            Text(chart.averageLabel)
                .type(Tokens.Typography.caption2, weight: .semibold)
                .foregroundStyle(.ink2)
                .monospacedDigit()
                .fixedSize()
                .frame(width: 0, height: 0, alignment: .leading)
                .position(x: w + 8, y: y)
        }
        .frame(width: w, height: h)
        .allowsHitTesting(false)
        .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: chart.averagePosition)
        .accessibilityHidden(true)
    }
}

/// A bar: planned on top, then open, then done at the bottom, 2 points apart, each at least 3 points tall; the top
/// one's corners rounded.
private struct BarStack: View {
    let bar: Stats.Page.Bar
    let width: CGFloat
    let corner: CGFloat
    /// The plot's height: 100% of the scale.
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 2) {
            if bar.planned > 0 {
                segment(bar.planned, top: bar.top == .planned)
                    .fill(AnalyticsInk.planned)
                    .overlay(segment(bar.planned, top: true).strokeBorder(.line, lineWidth: 1))
                    .frame(height: max(3, bar.planned / 100 * height))
            }
            if bar.open > 0 {
                segment(bar.open, top: bar.top == .open)
                    .fill(AnalyticsInk.open)
                    .frame(height: max(3, bar.open / 100 * height))
            }
            if bar.done > 0 {
                segment(bar.done, top: bar.top == .done)
                    .fill(.ink)
                    .frame(height: max(3, bar.done / 100 * height))
            }
        }
        .frame(width: width)
        .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: bar)
        .accessibilityHidden(true)
    }

    private func segment(_ value: Double, top: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: top ? corner : 0, topTrailingRadius: top ? corner : 0, style: .continuous)
    }
}

/// Under a bar: "Mon 30", "Today" in bold, a month's "8", "Jan" (on a phone, a week's date under its weekday).
private struct XLabel: View {
    let bar: Stats.Page.Bar
    let lines: [String]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in Text(line) }
        }
        .type(Tokens.Typography.caption, weight: bar.now ? .semibold : .medium)
        .foregroundStyle(bar.now ? .ink : .ink3)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .accessibilityHidden(true)
    }
}

private struct LegendItem: View {
    enum Kind { case done, open, planned, average }
    let kind: Kind

    var body: some View {
        HStack(spacing: 6) {
            swatch
            Text(name)
        }
        .type(Tokens.Typography.caption)
        .foregroundStyle(.ink2)
        .lineLimit(1)
    }

    private var name: String {
        switch kind {
        case .done: "Done"
        case .open: "Open"
        case .planned: "Planned"
        case .average: "Average"
        }
    }

    @ViewBuilder
    private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        switch kind {
        case .done: shape.fill(.ink).frame(width: 10, height: 10)
        case .open: shape.fill(AnalyticsInk.open).frame(width: 10, height: 10)
        case .planned:
            shape.fill(AnalyticsInk.planned)
                .overlay(shape.strokeBorder(.line, lineWidth: 1))
                .frame(width: 10, height: 10)
        case .average:
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0.75))
                p.addLine(to: CGPoint(x: 14, y: 0.75))
            }
            .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .frame(width: 14, height: 1.5)
        }
    }
}

/// The chart for VoiceOver's audio graph and its table of data: done, open and planned per day (per month).
private struct AudioGraph: AXChartDescriptorRepresentable {
    let chart: Stats.Page.Chart

    func makeChartDescriptor() -> AXChartDescriptor {
        let names = chart.bars.map(\.name)
        let x = AXCategoricalDataAxisDescriptor(title: chart.period == .year ? "Month" : "Day", categoryOrder: names)
        let y = AXNumericDataAxisDescriptor(title: "Tasks", range: 0...Double(chart.top), gridlinePositions: chart.ticks.map { Double($0.label.filter(\.isNumber)) ?? 0 }) {
            "\(Int($0))"
        }
        var series = [AXDataSeriesDescriptor(name: "Done", isContinuous: false, dataPoints: chart.bars.map {
            AXDataPoint(x: $0.name, y: Double($0.tally.done), label: $0.lines.first)
        })]
        if chart.anyOpen {
            series.append(AXDataSeriesDescriptor(name: "Open", isContinuous: false, dataPoints: chart.bars.map {
                AXDataPoint(x: $0.name, y: Double($0.tally.open))
            }))
        }
        if chart.anyPlanned {
            series.append(AXDataSeriesDescriptor(name: "Planned", isContinuous: false, dataPoints: chart.bars.map {
                AXDataPoint(x: $0.name, y: Double($0.tally.planned))
            }))
        }
        return AXChartDescriptor(title: chart.title, summary: chart.spoken, xAxis: x, yAxis: y, additionalAxes: [], series: series)
    }
}
