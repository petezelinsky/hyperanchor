import SwiftUI

/// "Done per day" ("Done per month" for a year), as the web's DoneChart: a bar a day, done in ink, what was left open in
/// gray, what is planned paler, on a scale of three or four lines; the average of the days gone by dashed, with its value
/// beside it; today named and bold under its bar.
///
/// Pointing at a bar — a tap, a finger sliding along the bars, touch and hold then slide, or the iPad's pointer — keeps
/// it at full strength while the others fade back, draws a hairline through its place and names it under the chart.
/// What it held is said in the card's heading: its name where the title stands, and a line of what it held where the
/// legend does, so nothing floats over the bars or hides under the finger. The name opens it, as a second tap on the
/// bar does (a click, with the pointer): that day, or that month of the year. A touch anywhere else puts it away.
/// Nothing in the period: a sentence over the empty chart, with the way to plan it.
/// VoiceOver reads each bar (activating one opens it), and offers the chart as an audio graph.
struct DoneChart: View {
    let page: Stats.Page
    let today: DayKey
    /// The period's name, for VoiceOver and the empty chart's sentence: "Nov 30 – Dec 6", "December 2026", "2026".
    let label: String
    /// The plot's own height (a phone, a tablet); nil: as tall as the card is given (one screen), down to 90 points.
    var plotHeight: CGFloat?
    /// A short window (the iPad on its side): a little less air, as on the web.
    var tight = false
    /// A bar opened: its day (a year: its month).
    let onOpen: (Stats.Unit) -> Void
    /// The empty chart's way on: plan the period, or back to the current one.
    let onEmpty: () -> Void

    @Environment(\.analyticsWidth) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @ScaledMetric(relativeTo: .caption) private var labelLine: CGFloat = 16
    /// The heading's two lines: the title's, and the legend's. Each keeps its height whatever stands in it.
    @ScaledMetric(relativeTo: .callout) private var titleLine: CGFloat = 22
    @ScaledMetric(relativeTo: .footnote) private var noteLine: CGFloat = 18
    @State private var pointing = Pointing()
    @State private var grown = false
    /// Where the heading is on screen: a touch on it (on the name that opens the bar) isn't a touch elsewhere.
    @State private var heading: CGRect = .zero

    var body: some View {
        let bars = page.units.map { AnalyticsWords.bar($0, period: page.period, today: today) }
        let picked = pointing.picked.flatMap { page.units.indices.contains($0) ? $0 : nil }
        VStack(alignment: .leading, spacing: 0) {
            header(bars, picked: picked)
                // (The heading stands in from the plot: the same edges as the other cards' headings.)
                .padding(.leading, phone ? 8 : 4)
                .padding(.trailing, phone ? 4 : 0)
                .padding(.bottom, tight ? 10 : 12)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { heading = $0 }
            plot(bars, picked: picked)
        }
        .padding(.leading, phone ? 10 : 20)
        .padding(.trailing, phone ? 14 : 24)
        .padding(.top, phone ? 16 : tight ? 14 : 18)
        .padding(.bottom, phone || tight ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: plotHeight == nil ? .infinity : nil, alignment: .topLeading)
        .analyticsCard()
        .onAppear { grown = true }
        .sensoryFeedback(.selection, trigger: pointing.picked) { _, new in new != nil }
    }

    /// A phone's measures: closer to the card's edges, the short labels.
    private var phone: Bool { room <= Fold.phone }

    /// The heading's two parts one under the other (a phone, or large text); side by side where there is room.
    private var stacked: Bool { phone || typeSize >= .xxLarge }

    private func open(_ index: Int) {
        guard page.units.indices.contains(index) else { return }
        pointing.clear()
        onOpen(page.units[index])
    }

    // MARK: Title and legend, or the bar pointed at

    private var title: String { AnalyticsWords.chartTitle(page.period) }

    @ViewBuilder
    private func header(_ bars: [AnalyticsWords.Bar], picked: Int?) -> some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 2) {
                    name(bars, picked: picked)
                    held(bars, picked: picked)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 16) {
                    name(bars, picked: picked)
                    Spacer(minLength: 0)
                    held(bars, picked: picked)
                }
            }
        }
        .animation(Motion.choose(Pointed.swap, reduceMotion: reduceMotion), value: picked != nil)
    }

    /// The title; while a bar is pointed at, its name, which opens it.
    private func name(_ bars: [AnalyticsWords.Bar], picked: Int?) -> some View {
        ZStack(alignment: .leading) {
            Text(title)
                .analyticsTitle()
                .lineLimit(1)
                .opacity(picked == nil ? 1 : 0)
                .accessibilityHidden(picked != nil)
            if let picked {
                Button { open(picked) } label: {
                    HStack(spacing: 5) {
                        Text(bars[picked].name)
                            .type(Tokens.Typography.callout, weight: .semibold)
                            .foregroundStyle(.ink)
                            .monospacedDigit()
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.icon(11))
                            .foregroundStyle(.ink3)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressDimStyle())
                .fixedSize()
                .accessibilityIdentifier("chart.open")
                // (VoiceOver opens a bar from the bar itself.)
                .accessibilityHidden(true)
                .transition(.opacity)
            }
        }
        .frame(height: titleLine, alignment: .leading)
    }

    /// The legend; while a bar is pointed at, what it held, in one line.
    private func held(_ bars: [AnalyticsWords.Bar], picked: Int?) -> some View {
        ZStack(alignment: stacked ? .leading : .trailing) {
            legend
                .opacity(picked == nil ? 1 : 0)
            if let picked {
                Text(bars[picked].lines.joined(separator: " · "))
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .frame(height: noteLine)
    }

    private var legend: some View {
        HStack(spacing: room <= Fold.slim ? 12 : 16) {
            ForEach(AnalyticsWords.legend(page), id: \.self) { LegendItem(name: $0) }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    // MARK: The plot

    private var labelRoom: CGFloat { 10 + labelLine + (phone || tight ? 4 : 8) }
    private var averageText: String { "avg \(AnalyticsWords.average(page.avg))" }

    private func plot(_ bars: [AnalyticsWords.Bar], picked: Int?) -> some View {
        HStack(spacing: 0) {
            // The scale's room: as wide as its widest number, 10 points clear of the bars (30 points at least, 38 off
            // a phone, as on the web).
            ZStack {
                ForEach(AnalyticsWords.ticks(page.scale), id: \.label) { Text($0.label) }
            }
            .type(Tokens.Typography.caption2)
            .monospacedDigit()
            .hidden()
            .padding(.trailing, 10)
            .frame(minWidth: phone ? 30 : 38, alignment: .leading)
            area(bars, picked: picked)
                .frame(height: plotHeight)
                .frame(minHeight: plotHeight == nil ? 90 : nil, maxHeight: plotHeight == nil ? .infinity : nil)
            // The average's room, on the right (kept when there is none, as on the web).
            Text(averageText)
                .type(Tokens.Typography.caption2, weight: .semibold)
                .monospacedDigit()
                .fixedSize()
                .hidden()
                .padding(.leading, 8)
                .frame(minWidth: phone ? 40 : 50, alignment: .leading)
        }
        .padding(.top, 8)
        .padding(.bottom, labelRoom)
    }

    private func area(_ bars: [AnalyticsWords.Bar], picked: Int?) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = max(1, page.units.count)
            let slot = w / CGFloat(count)
            ZStack(alignment: .topLeading) {
                grid(w: w, h: h)
                if let picked {
                    // Through the place pointed at, behind its bar: a hairline the plot's height (a day with no bar
                    // still shows where it stands), drawn on whole pixels.
                    let x = ((slot * (CGFloat(picked) + 0.5) - 0.5) * displayScale).rounded() / displayScale + 0.5
                    Rectangle()
                        .fill(.line2)
                        .frame(width: 1, height: h)
                        .position(x: x, y: h / 2)
                        .transition(.opacity.animation(Pointed.swap))
                        .accessibilityHidden(true)
                }
                ForEach(Array(page.units.enumerated()), id: \.element.id) { i, unit in
                    BarStack(tally: unit.tally, scale: page.scale, width: barWidth(slot), corner: corner, height: h)
                        // The bar pointed at keeps its strength; the others fade back.
                        .opacity(picked == nil || picked == i ? 1 : Pointed.rest)
                        .animation(Pointed.fade, value: picked)
                        .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
                        .opacity(grown || !reduceMotion ? 1 : 0)
                        .animation(grow(i), value: grown)
                        .frame(width: slot, height: h, alignment: .bottom)
                        .position(x: slot * (CGFloat(i) + 0.5), y: h / 2)
                }
                if page.avg > 0 { average(w: w, h: h) }
                ForEach(Array(page.units.enumerated()), id: \.element.id) { i, unit in
                    let on = picked == i
                    Text(axisLabel(i, unit, bars[i], picked: picked))
                        .type(Tokens.Typography.caption, weight: on || unit.now ? .semibold : .medium)
                        .foregroundStyle(on || (unit.now && picked == nil) ? .ink : .ink3)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 0, height: 0, alignment: .top)
                        .position(x: slot * (CGFloat(i) + 0.5), y: h + 10)
                        .accessibilityHidden(true)
                }
                PointerPad(scrubs: true) { event in
                    // A touch on the heading (the name there opens the bar) isn't a touch elsewhere.
                    if case .away(let point) = event, heading.insetBy(dx: 0, dy: -12).contains(point) { return }
                    let open = pointing.apply(event, activates: true) { p in
                        max(0, min(page.units.count - 1, Int(p.x / slot)))
                    }
                    if let open { self.open(open) }
                }
                .frame(width: w, height: h + 10 + 30)
                .drawerSwipeYields()
                .position(x: w / 2, y: (h + 30 - 10) / 2)
                if let empty = AnalyticsWords.empty(page, label: label) {
                    EmptyLine(sentence: empty.sentence, action: empty.action, act: onEmpty)
                        .frame(width: w, height: h)
                }
                // VoiceOver: each bar, in order; activating one opens it.
                ForEach(Array(page.units.enumerated()), id: \.element.id) { i, unit in
                    Color.clear
                        .frame(width: slot, height: h)
                        .position(x: slot * (CGFloat(i) + 0.5), y: h / 2)
                        .accessibilityElement()
                        .accessibilityLabel(bars[i].spoken)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { onOpen(unit) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AnalyticsWords.chartSummary(page, label: label))
        .accessibilityChartDescriptor(AudioGraph(page: page, bars: bars, label: label))
    }

    /// What stands under a bar. A phone has the short labels, and a year's every other month. The bar pointed at is
    /// always named (a month's day by its number), and in a month the labels within two days of it make room for it.
    private func axisLabel(_ i: Int, _ unit: Stats.Unit, _ words: AnalyticsWords.Bar, picked: Int?) -> String {
        if picked == i {
            let text = phone ? words.short : words.wide
            return text.isEmpty ? String(unit.start.day) : text
        }
        if let picked, page.period == .month, abs(picked - i) <= 2 { return "" }
        return phone ? (words.minor ? "" : words.short) : words.wide
    }

    private var corner: CGFloat {
        switch page.period {
        case .week: 7
        case .month: 4
        case .year: 6
        }
    }

    /// The web's widths (44, 15, 30), at most 64% of a slot.
    private func barWidth(_ slot: CGFloat) -> CGFloat {
        let most: CGFloat = switch page.period {
        case .week: 44
        case .month: 15
        case .year: 30
        }
        return min(most, slot * 0.64)
    }

    /// The bars grow from the baseline one after another (with Reduce Motion they fade in).
    private func grow(_ index: Int) -> Animation {
        reduceMotion ? Motion.reduced : Motion.out(0.62).delay(Double(index) * 0.018)
    }

    private func grid(w: CGFloat, h: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(AnalyticsWords.ticks(page.scale).enumerated()), id: \.offset) { i, tick in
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
        let y = h * (1 - AnalyticsWords.percent(page.avg, of: page.scale) / 100)
        return ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: w, y: y))
            }
            .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            Text(averageText)
                .type(Tokens.Typography.caption2, weight: .semibold)
                .foregroundStyle(.ink2)
                .monospacedDigit()
                .fixedSize()
                .frame(width: 0, height: 0, alignment: .leading)
                .position(x: w + 8, y: y)
        }
        .frame(width: w, height: h)
        .allowsHitTesting(false)
        .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: page.avg)
        .accessibilityHidden(true)
    }
}

/// A quiet press: the label dims while held.
private struct PressDimStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

/// A bar: planned on top, then open, then done at the bottom, 2 points apart, each at least 3 points tall; the top
/// one's corners rounded.
private struct BarStack: View {
    let tally: Stats.Tally
    let scale: Stats.Scale
    let width: CGFloat
    let corner: CGFloat
    /// The plot's height: the scale's top.
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let t = tally
        let top: Int = t.planned > 0 ? 2 : t.open > 0 ? 1 : 0
        VStack(spacing: 2) {
            if t.planned > 0 {
                segment(top: true)
                    .fill(Tokens.chartPlanned.color)
                    .overlay(segment(top: true).strokeBorder(.line, lineWidth: 1))
                    .frame(height: length(t.planned))
            }
            if t.open > 0 {
                segment(top: top == 1)
                    .fill(Tokens.chartOpen.color)
                    .frame(height: length(t.open))
            }
            if t.done > 0 {
                segment(top: top == 0)
                    .fill(.ink)
                    .frame(height: length(t.done))
            }
        }
        .frame(width: width)
        .animation(Motion.choose(Motion.out(0.45), reduceMotion: reduceMotion), value: tally)
        .accessibilityHidden(true)
    }

    private func length(_ n: Int) -> CGFloat {
        max(3, AnalyticsWords.percent(Double(n), of: scale) / 100 * height)
    }

    private func segment(top: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: top ? corner : 0, topTrailingRadius: top ? corner : 0, style: .continuous)
    }
}

/// Nothing in the period: "Nothing planned this week yet. Plan your week" over the empty chart.
private struct EmptyLine: View {
    let sentence: String
    let action: String
    let act: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            Text(sentence)
                .foregroundStyle(.ink2)
            Button(action: act) {
                Text(action)
                    .fontWeight(.medium)
                    .foregroundStyle(.ink)
                    .underline(color: .ink4)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -10)
        }
        .type(Tokens.Typography.body)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(maxWidth: 420)
        .padding(.horizontal, 16)
    }
}

/// One of the legend's items: its swatch (ink, the open gray, the planned paler gray, the average's dashes) and its name.
private struct LegendItem: View {
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            swatch
            Text(name)
        }
        .type(Tokens.Typography.caption)
        .foregroundStyle(.ink2)
        .lineLimit(1)
    }

    @ViewBuilder
    private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        switch name {
        case "Open": shape.fill(Tokens.chartOpen.color).frame(width: 10, height: 10)
        case "Planned":
            shape.fill(Tokens.chartPlanned.color)
                .overlay(shape.strokeBorder(.line, lineWidth: 1))
                .frame(width: 10, height: 10)
        case "Average":
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0.75))
                p.addLine(to: CGPoint(x: 14, y: 0.75))
            }
            .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .frame(width: 14, height: 1.5)
        default: shape.fill(.ink).frame(width: 10, height: 10)
        }
    }
}

/// The chart for VoiceOver's audio graph and its table of data: done, open and planned per day (per month).
private struct AudioGraph: AXChartDescriptorRepresentable {
    let page: Stats.Page
    let bars: [AnalyticsWords.Bar]
    let label: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let names = bars.map(\.name)
        let x = AXCategoricalDataAxisDescriptor(title: page.period == .year ? "Month" : "Day", categoryOrder: names)
        let y = AXNumericDataAxisDescriptor(title: "Tasks", range: 0...Double(page.scale.top),
                                            gridlinePositions: stride(from: 0, through: page.scale.top, by: page.scale.step).map(Double.init)) {
            "\(Int($0))"
        }
        let units = zip(page.units, bars)
        var series = [AXDataSeriesDescriptor(name: "Done", isContinuous: false, dataPoints: units.map { unit, bar in
            AXDataPoint(x: bar.name, y: Double(unit.tally.done), label: bar.lines.first)
        })]
        if page.units.contains(where: { $0.tally.open > 0 }) {
            series.append(AXDataSeriesDescriptor(name: "Open", isContinuous: false, dataPoints: units.map { unit, bar in
                AXDataPoint(x: bar.name, y: Double(unit.tally.open))
            }))
        }
        if page.units.contains(where: { $0.tally.planned > 0 }) {
            series.append(AXDataSeriesDescriptor(name: "Planned", isContinuous: false, dataPoints: units.map { unit, bar in
                AXDataPoint(x: bar.name, y: Double(unit.tally.planned))
            }))
        }
        return AXChartDescriptor(title: AnalyticsWords.chartTitle(page.period), summary: AnalyticsWords.chartSummary(page, label: label),
                                 xAxis: x, yAxis: y, additionalAxes: [], series: series)
    }
}
