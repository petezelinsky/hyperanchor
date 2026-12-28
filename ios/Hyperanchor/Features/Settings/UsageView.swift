import SwiftUI

/// The chart: the bars in front of the allowance's line, over the tile of the day being read, on a hairline.
struct DayChart: View {
    /// nil while loading.
    let days: [Usage.Day]?
    let scale: UsageScale
    @Binding var reading: DayReading
    /// Between two columns.
    static let gap: CGFloat = 6

    var body: some View {
        let count = max(1, days?.count ?? TokensPage.days)
        VStack(spacing: 0) {
            GeometryReader { geo in
                // A day's column and the gap after it.
                let slot = (geo.size.width + Self.gap) / CGFloat(count)
                let column = max(0, slot - Self.gap)
                ZStack(alignment: .topLeading) {
                    if let i = reading.day {
                        UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5, style: .continuous)
                            .fill(.press)
                            .frame(width: column)
                            .offset(x: slot * CGFloat(i))
                            .id(i)
                            .transition(.opacity)
                    }
                    DashedLine()
                        .offset(y: scale.line)
                    if let days {
                        DayBars(days: days, scale: scale, column: column, read: reading.day)
                        if !days.isEmpty {
                            // (the pad reaches half a gap past the first and the last column, so every point is a day's)
                            PointerPad { event in read(event, slot: slot, count: count) }
                                .padding(.horizontal, -Self.gap / 2)
                        }
                    } else {
                        waiting(count, column: column)
                    }
                }
                .animation(.easeOut(duration: Tokens.Motion.fast), value: reading.day)
            }
            .frame(height: UsageScale.plot)
            Rectangle().fill(.line2).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Last {n} days", ["n": num(TokensPage.days)]))
        .sensoryFeedback(.selection, trigger: reading.kept) { _, now in now != nil }
    }

    private func read(_ event: PointerPad.Event, slot: CGFloat, count: Int) {
        let day = { (p: CGPoint) in min(count - 1, max(0, Int(p.x / max(1, slot)))) }
        switch event {
        case .tap(let p): reading.press(day(p))
        case .hold(let p): reading.slide(to: day(p))
        case .hover(let p): reading.point(at: day(p))
        case .leave: reading.leave()
        case .down, .up, .lift, .away: break
        }
    }

    /// Where the bars will stand while they are on their way.
    private func waiting(_ count: Int, column: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                    .fill(.press)
                    .frame(width: DayBars.width(in: column), height: UsageScale.plot * CGFloat(18 + (i * 37) % 46) / 100)
                    .frame(width: column, height: UsageScale.plot, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The bars. The day being read is the darkest one (today, until another is read); a day without AI leaves a short line.
/// They grow from the foot as they come.
private struct DayBars: View {
    let days: [Usage.Day]
    let scale: UsageScale
    let column: CGFloat
    let read: Int?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Seven tenths of the column, and never wider than 19 points.
    static func width(in column: CGFloat) -> CGFloat { min(19, column * 0.7) }

    var body: some View {
        HStack(alignment: .bottom, spacing: DayChart.gap) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                bar(i, day.tokens)
                    .frame(width: column, height: UsageScale.plot, alignment: .bottom)
                    .accessibilityElement()
                    .accessibilityLabel(said(i, day))
            }
        }
        .onAppear { grown = true }
    }

    @ViewBuilder
    private func bar(_ i: Int, _ tokens: Int) -> some View {
        let width = Self.width(in: column)
        if tokens > 0 {
            // (As round as Analytics' own; the band behind it says which one is read.)
            UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5, style: .continuous)
                .fill(.ink)
                .frame(width: width, height: scale.bar(tokens))
                .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
                .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.data).delay(Double(i) * 0.018), value: grown)
        } else {
            Capsule()
                .fill(i == read ? Color.ink : Color.ink.opacity(0.12))
                .frame(width: width, height: 2)
        }
    }

    /// "Nov 28: 5,400 tokens, 4 requests".
    private func said(_ i: Int, _ day: Usage.Day) -> String {
        let name = i == days.count - 1 ? tr("Today") : UsageSummary.dayLabel(day.day)
        return "\(name): \(UsageSummary.tokens(day.tokens))" + (day.requests > 0 ? ", \(UsageSummary.requests(day.requests))" : "")
    }
}

/// The day's allowance, in dashes: across the chart, and in its key.
struct DashedLine: View {
    var body: some View {
        Line()
            .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// A straight line across.
private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}
