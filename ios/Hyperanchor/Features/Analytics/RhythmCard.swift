import SwiftUI

/// "Rhythm": the last 16 weeks up to the end of the period (or today), a square a day, a week to a column: darker for
/// more done (none, 1–2, 3–4, 5–7, 8 or more), outlined for days ahead or before the person's first, today ringed.
/// Pointing at a square — a tap, touch and hold then slide, or the iPad's pointer — says what that day held.
struct RhythmCard: View {
    let rhythm: Stats.Page.Rhythm
    /// The squares' size: the board's 14 points; nil, as big as the card's width allows, 12 to 18 (phones).
    var cell: CGFloat?

    @Environment(\.narrowWindow) private var narrow
    @ScaledMetric(relativeTo: .caption2) private var monthLine: CGFloat = 14
    @State private var room: CGFloat = 0
    @State private var letters: CGFloat = 0
    @State private var pointing = Pointing()

    private static let gap: CGFloat = 4
    private static let weeks = 16

    /// The squares' size here.
    private var size: CGFloat {
        if let cell { return cell }
        let fit = (room - letters - 8 - Self.gap * CGFloat(Self.weeks - 1)) / CGFloat(Self.weeks)
        return min(18, max(12, fit.rounded(.down)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Text("The last 16 weeks, a square a day")
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            grid
                .padding(.top, 12)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .padding(.horizontal, narrow ? 20 : 24)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .analyticsCard()
        .sensoryFeedback(.selection, trigger: pointing.picked) { _, new in new != nil }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text("Rhythm").analyticsTitle()
                Spacer(minLength: 0)
                key
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Rhythm").analyticsTitle()
                key
            }
        }
    }

    /// Less ■■■■■ More
    private var key: some View {
        HStack(spacing: 4) {
            Text("Less").padding(.trailing, 3)
            ForEach(AnalyticsInk.rhythm.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(AnalyticsInk.rhythm[i])
                    .frame(width: 10, height: 10)
            }
            Text("More").padding(.leading, 3)
        }
        .type(Tokens.Typography.caption2)
        .foregroundStyle(.ink3)
        .lineLimit(1)
        .fixedSize()
        .accessibilityHidden(true)
    }

    // MARK: The squares

    private var grid: some View {
        let step = size + Self.gap
        let width = step * CGFloat(Self.weeks) - Self.gap
        let height = step * 7 - Self.gap
        let names = Dates.weekdayNames(.letter)
        return HStack(alignment: .top, spacing: 8) {
            // Every other weekday's letter, beside its row.
            VStack(alignment: .leading, spacing: Self.gap) {
                ForEach(0..<7, id: \.self) { i in
                    Text(names[i])
                        .frame(height: size)
                        .opacity(i % 2 == 0 ? 1 : 0)
                }
            }
            .type(Tokens.Typography.caption2)
            .foregroundStyle(.ink3)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { letters = $0 }
            .padding(.top, monthLine + 6)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                // The month that begins in a week, over its column.
                ZStack(alignment: .topLeading) {
                    ForEach(Array(rhythm.months.enumerated()), id: \.offset) { w, name in
                        if !name.isEmpty {
                            Text(name)
                                .fixedSize()
                                .offset(x: step * CGFloat(w))
                        }
                    }
                }
                .type(Tokens.Typography.caption2)
                .foregroundStyle(.ink3)
                .frame(width: width, height: monthLine, alignment: .topLeading)
                .accessibilityHidden(true)

                ZStack(alignment: .topLeading) {
                    ForEach(Array(rhythm.cells.enumerated()), id: \.element.id) { i, cell in
                        Square(cell: cell, size: size, picked: pointing.picked == i)
                            .offset(x: step * CGFloat(i / 7), y: step * CGFloat(i % 7))
                    }
                    PointerPad { event in
                        pointing.apply(event) { p in
                            let w = Int(p.x / step)
                            let d = Int(p.y / step)
                            guard (0..<Self.weeks).contains(w), (0..<7).contains(d) else { return nil }
                            return rhythm.cells.indices.contains(w * 7 + d) ? w * 7 + d : nil
                        }
                    }
                    .frame(width: width, height: height)
                    if let i = pointing.picked, rhythm.cells.indices.contains(i) {
                        PointCard(title: rhythm.cells[i].tip)
                            .modifier(PointCardPlacement(
                                anchor: CGPoint(x: step * CGFloat(i / 7) + size / 2, y: step * CGFloat(i % 7) - 6),
                                bounds: -(letters + 8)...max(width, room - letters - 8)
                            ))
                            .onTapGesture { pointing.clear() }
                            .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.fast)))
                            .id(i)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .accessibilityElement()
                .accessibilityLabel("Tasks done each day over the last 16 weeks")
                .accessibilityChartDescriptor(RhythmGraph(rhythm: rhythm))
            }
        }
    }
}

/// A day's square: its gray, or an outline for a day that doesn't count; today ringed. Pointed at, a little larger.
private struct Square: View {
    let cell: Stats.Page.Rhythm.Cell
    let size: CGFloat
    let picked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Group {
            if let shade = cell.shade {
                shape.fill(AnalyticsInk.rhythm[shade])
            } else {
                shape.strokeBorder(.line, lineWidth: 1)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if cell.today {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(.surface, lineWidth: 1.5)
                    .padding(-1.5)
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(.ink, lineWidth: 1.5)
                    .padding(-3)
            }
        }
        .scaleEffect(picked && !reduceMotion ? 1.18 : 1)
        .animation(.easeOut(duration: 0.15), value: picked)
        .accessibilityHidden(true)
    }
}

/// Rhythm for VoiceOver's audio graph and its table: tasks done each day.
private struct RhythmGraph: AXChartDescriptorRepresentable {
    let rhythm: Stats.Page.Rhythm

    func makeChartDescriptor() -> AXChartDescriptor {
        let days = rhythm.cells.filter { $0.shade != nil }
        let names = days.map { $0.today ? "Today" : "\(Dates.dayShort($0.day)), \(Dates.short($0.day))" }
        let most = Double(max(1, days.map(\.done).max() ?? 0))
        let x = AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: names)
        let y = AXNumericDataAxisDescriptor(title: "Tasks done", range: 0...most, gridlinePositions: []) { "\(Int($0))" }
        let series = AXDataSeriesDescriptor(name: "Done", isContinuous: false, dataPoints: zip(days, names).map { day, name in
            AXDataPoint(x: name, y: Double(day.done))
        })
        return AXChartDescriptor(title: "Rhythm", summary: "Tasks done each day over the last 16 weeks", xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}
