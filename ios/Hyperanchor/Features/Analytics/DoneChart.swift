import SwiftUI

/// The period as bars (`DoneChart`): a bar a day (a month, for a year), done in ink, what was left open in gray, what is
/// planned paler; the average of the days gone by as a dashed line that says its number at its end; today named and
/// bold. A tap on a bar (the pointer, on an iPad) says what it held; a second tap opens that day, or that month of the
/// year. VoiceOver reads each bar whole and opens it at once.
struct DoneChart: View {
    let page: Analytics.Page
    let today: DayKey
    /// The period's name, for the chart's description and the empty sentence.
    let label: String
    /// Nothing in the period: a sentence over the empty chart, with the way to plan it (or back to now).
    let empty: Bool
    let layout: AnalyticsLayout
    /// The chart has a height of its own (beside the cards): its plot takes what is left.
    let fill: Bool
    let open: (Analytics.Unit) -> Void
    let plan: () -> Void
    let back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Int?
    @State private var grown = false
    @State private var tipSize: CGSize = .zero

    var body: some View {
        let units = page.units
        let title = AnalyticsWords.chartTitle(page.view)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                CardTitle(title)
                Spacer(minLength: 0)
                legend(open: units.contains { $0.tally.open > 0 }, planned: units.contains { $0.tally.planned > 0 })
            }
            .padding(.leading, layout.narrow ? 6 : 4)
            .padding(.bottom, 14)
            plot
                .padding(.top, 8)
                .padding(.leading, layout.narrow ? 30 : 38)
                .padding(.trailing, layout.narrow ? 40 : 50)
                .padding(.bottom, layout.narrow ? 30 : 34)
                .frame(maxHeight: fill ? .infinity : nil)
        }
        .padding(.leading, layout.narrow ? 10 : 20)
        .padding(.trailing, layout.narrow ? 14 : 24)
        .padding(.top, layout.narrow ? 16 : 18)
        .padding(.bottom, layout.narrow ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        .analyticsCard()
        // A tap beside the bars puts the picked bar's card away.
        .contentShape(Rectangle())
        .onTapGesture { picked = nil }
        .onAppear { grown = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("analytics.chart")
    }

    // MARK: The legend

    private func legend(open: Bool, planned: Bool) -> some View {
        HStack(spacing: layout.narrow ? 12 : 16) {
            swatch(.ink, "Done")
            if open { swatch(Tokens.chartOpen.color, "Open") }
            if planned { swatch(Tokens.chartPlanned.color, "Planned", ring: true) }
        }
        .type(Tokens.Typography.caption)
        .foregroundStyle(.ink2)
        .lineLimit(1)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }

    private func swatch(_ color: Color, _ label: String, ring: Bool = false) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color)
                .overlay {
                    if ring { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(.line, lineWidth: 1) }
                }
                .frame(width: 10, height: 10)
            Text(label)
        }
    }

    // MARK: The plot

    private var plot: some View {
        GeometryReader { g in
            let h = g.size.height
            let w = g.size.width
            let units = page.units
            let slot = units.isEmpty ? w : w / CGFloat(units.count)
            let top = CGFloat(max(1, page.scale.top))
            ZStack(alignment: .topLeading) {
                grid(height: h, width: w)
                HStack(spacing: 0) {
                    ForEach(Array(units.enumerated()), id: \.element.id) { k, u in
                        bar(u, index: k, height: h, slot: slot, top: top)
                    }
                }
                if page.avg > 0 {
                    averageLine(y: h - h * CGFloat(page.avg) / top, width: w)
                }
                if let picked, units.indices.contains(picked) {
                    tip(units[picked], index: picked, height: h, width: w, slot: slot, top: top)
                }
                if empty {
                    emptyNote
                        .frame(width: w, height: h)
                }
            }
        }
        .frame(minHeight: fill ? 90 : nil)
        .frame(height: fill ? nil : (layout.narrow ? 190 : 220))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Another period's bars grow in again.
        .id("\(page.view.rawValue) \(page.start)")
    }

    private func grid(height h: CGFloat, width w: CGFloat) -> some View {
        let top = max(1, page.scale.top)
        let ticks = Array(stride(from: 0, through: top, by: max(1, page.scale.step)))
        return ZStack(alignment: .topLeading) {
            ForEach(ticks, id: \.self) { v in
                let y = h - h * CGFloat(v) / CGFloat(top)
                Rectangle().fill(v == 0 ? Color.line2 : .line).frame(width: w, height: 1)
                    .offset(y: y)
                Text(AnalyticsWords.num(v))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .fixedSize()
                    .frame(width: 30, alignment: .trailing)
                    .offset(x: -40, y: y - 8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func averageLine(y: CGFloat, width w: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: w, y: 0))
            }
            .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .frame(width: w, height: 1.5)
            Text("avg \(AnalyticsWords.average(page.avg))")
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.ink2)
                .fixedSize()
                .offset(x: w + 8, y: -9)
        }
        .offset(y: y)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: A bar

    private func bar(_ u: Analytics.Unit, index k: Int, height h: CGFloat, slot: CGFloat, top: CGFloat) -> some View {
        let t = u.tally
        let words = AnalyticsWords.bar(u, view: page.view, today: today)
        let style = barStyle
        let width = min(style.width, slot * 0.64)
        let minor = page.view == .year && (u.start.month - 1) % 2 == 1 && !u.now
        let x = layout.narrow ? words.short : words.wide
        let grow = Motion.choose(Motion.out(0.62), reduceMotion: reduceMotion).delay(reduceMotion ? 0 : Double(min(k, 31)) * 0.018)
        let isPicked = picked == k

        return ZStack(alignment: .bottom) {
            Color.clear
            VStack(spacing: 2) {
                if t.planned > 0 {
                    part(Tokens.chartPlanned.color, height: h * CGFloat(t.planned) / top, round: true, radius: style.radius, ring: true)
                }
                if t.open > 0 {
                    part(Tokens.chartOpen.color, height: h * CGFloat(t.open) / top, round: t.planned == 0, radius: style.radius)
                }
                if t.done > 0 {
                    part(.ink, height: h * CGFloat(t.done) / top, round: t.planned == 0 && t.open == 0, radius: style.radius)
                }
            }
            .frame(width: width)
            .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
            .animation(grow, value: grown)
        }
        .frame(width: slot, height: h)
        .background {
            // The band behind a picked bar, its label included.
            RoundedRectangle(cornerRadius: page.view == .month ? 7 : 12, style: .continuous)
                .fill(.surface3)
                .padding(.horizontal, slot * (layout.narrow ? 0.02 : page.view == .month ? 0.04 : 0.12))
                .padding(.top, -10)
                .padding(.bottom, -30)
                .opacity(isPicked ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: isPicked)
        }
        .overlay(alignment: .bottom) {
            Text(minor && layout.narrow ? "" : x)
                .font(.system(size: 12, weight: u.now ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(u.now ? Color.ink : .ink3)
                .lineLimit(1)
                .fixedSize()
                .frame(width: slot + 40)
                .offset(y: 26)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            // The first tap shows what the bar holds, the second opens it.
            if picked == k {
                picked = nil
                open(u)
            } else {
                picked = k
            }
        }
        .onHover { inside in
            if inside { picked = k } else if picked == k { picked = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(words.name): \(words.lines.joined(separator: ", "))")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(page.view == .year ? "Opens the month" : "Opens the day")
        .accessibilityAction { open(u) }
        .accessibilityIdentifier("analytics.bar.\(u.start)")
    }

    /// A part of a bar: at least 3 points tall; the top one rounded.
    private func part(_ color: Color, height: CGFloat, round: Bool, radius: CGFloat, ring: Bool = false) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: round ? radius : 0, topTrailingRadius: round ? radius : 0, style: .continuous)
        return shape.fill(color)
            .overlay {
                if ring { shape.strokeBorder(.line, lineWidth: 1) }
            }
            .frame(height: max(3, height))
    }

    /// The bars' widths and corners: wide for a week, slim for a month's days, between for a year's months.
    private var barStyle: (width: CGFloat, radius: CGFloat) {
        switch page.view {
        case .week: (44, 7)
        case .month: (15, 4)
        case .year: (30, 6)
        }
    }

    // MARK: What a bar held

    private func tip(_ u: Analytics.Unit, index k: Int, height h: CGFloat, width w: CGFloat, slot: CGFloat, top: CGFloat) -> some View {
        let words = AnalyticsWords.bar(u, view: page.view, today: today)
        let t = u.tally
        let where_ = (CGFloat(k) + 0.5) / CGFloat(max(1, page.units.count))
        let center = (CGFloat(k) + 0.5) * slot
        let x: CGFloat = where_ > 0.72 ? w * 0.92 - tipSize.width : where_ < 0.2 ? w * 0.08 : center - tipSize.width / 2
        let stackTop = h - h * CGFloat(t.done + t.open + t.planned) / top
        return VStack(alignment: .leading, spacing: 1) {
            Text(words.name).font(.system(size: 12.5, weight: .semibold))
            ForEach(Array(words.lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 12)).opacity(0.78)
            }
        }
        .foregroundStyle(.surface)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 11)
        .padding(.top, 8)
        .padding(.bottom, 9)
        .background(.ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .elevation(Tokens.Shadow.float, cornerRadius: 11)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { tipSize = $0 }
        .offset(x: x, y: stackTop - 14 - tipSize.height)
        .allowsHitTesting(false)
        .transition(.opacity)
        .accessibilityHidden(true)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    // MARK: Nothing in the period

    private var emptyNote: some View {
        let words = AnalyticsWords.empty(page, label: label)
        var link = AttributedString(words.action)
        link.link = URL(string: "hyperanchor-analytics:action")
        link.underlineStyle = Text.LineStyle(pattern: .solid, color: .ink4)
        link.foregroundColor = .ink
        link.font = .token(Tokens.Typography.body, weight: .medium)
        return Text(AttributedString(words.sentence + " ") + link)
            .type(Tokens.Typography.body)
            .foregroundStyle(.ink2)
            .tint(.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 16)
            .environment(\.openURL, OpenURLAction { _ in
                page.current ? plan() : back()
                return .handled
            })
            .accessibilityIdentifier("analytics.empty")
    }
}
