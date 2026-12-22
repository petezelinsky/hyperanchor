import SwiftUI

/// "Rhythm", as the web's Rhythm: the last 16 weeks up to the end of the period (or today), a square a day, a week to a
/// column: darker for more done (none, 1–2, 3–4, 5–7, 8 or more), outlined for days ahead or before the person's first,
/// today ringed. Pointing at a square — a tap, touch and hold then slide, or the iPad's pointer — says what that day
/// held.
struct RhythmCard: View {
    let weeks: [Stats.RhythmWeek]
    let today: DayKey
    /// A short window (the iPad on its side): smaller squares, closer together, as on the web.
    var tight = false

    @Environment(\.analyticsWidth) private var room
    /// The card's width inside its padding (`100cqw` on the web).
    @State private var inner: CGFloat = 0
    @State private var pointing = Pointing()

    /// Rhythm's five steps of gray, from nothing done to eight or more.
    static let grays: [Color] = [Tokens.rhythm0, Tokens.rhythm1, Tokens.rhythm2, Tokens.rhythm3, Tokens.rhythm4].map(\.color)

    private var gap: CGFloat { tight ? 3 : 4 }

    /// The squares' size: as the card's width allows, 9 to 14 points (12 on a short window), so all sixteen weeks
    /// always fit beside the weekdays' letters.
    private var size: CGFloat {
        let fit = (inner - 18 - gap * CGFloat(Stats.rhythmWeeks - 1)) / CGFloat(Stats.rhythmWeeks)
        return min(tight ? 12 : 14, max(9, fit))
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
                .padding(.top, tight ? 10 : 12)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { inner = $0 }
        .padding(.horizontal, room <= Fold.phone ? 18 : room <= Fold.snug ? 20 : 24)
        .padding(.top, room <= Fold.phone ? 16 : tight ? 14 : 18)
        .padding(.bottom, room <= Fold.phone || tight ? 12 : 14)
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
            ForEach(Self.grays.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Self.grays[i])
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
        let step = size + gap
        let width = step * CGFloat(Stats.rhythmWeeks) - gap
        let height = step * 7 - gap
        let names = Dates.weekdayNames(.letter)
        let cells = weeks.flatMap(\.cells)
        return HStack(alignment: .top, spacing: 8) {
            // Every other weekday's letter, beside its row.
            VStack(alignment: .leading, spacing: gap) {
                ForEach(0..<7, id: \.self) { i in
                    Text(names[i])
                        .frame(height: size)
                        .opacity(i % 2 == 0 ? 1 : 0)
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.ink3)
            .frame(width: 10, alignment: .leading)
            .padding(.top, 20)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                // The month that begins in a week, over its column.
                ZStack(alignment: .topLeading) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { w, week in
                        if let month = week.month {
                            Text(Dates.monthsShort[month - 1])
                                .fixedSize()
                                .offset(x: step * CGFloat(w))
                        }
                    }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.ink3)
                .frame(width: width, height: 14, alignment: .topLeading)
                .accessibilityHidden(true)

                ZStack(alignment: .topLeading) {
                    ForEach(Array(cells.enumerated()), id: \.element.id) { i, cell in
                        Square(cell: cell, size: size, picked: pointing.picked == i)
                            .offset(x: step * CGFloat(i / 7), y: step * CGFloat(i % 7))
                    }
                    PointerPad { event in
                        pointing.apply(event) { p in
                            let w = Int(p.x / step)
                            let d = Int(p.y / step)
                            guard (0..<Stats.rhythmWeeks).contains(w), (0..<7).contains(d) else { return nil }
                            return cells.indices.contains(w * 7 + d) ? w * 7 + d : nil
                        }
                    }
                    .frame(width: width, height: height)
                    if let i = pointing.picked, cells.indices.contains(i) {
                        PointCard(title: AnalyticsWords.tip(cells[i], today: today))
                            .modifier(PointCardPlacement(
                                anchor: CGPoint(x: step * CGFloat(i / 7) + size / 2, y: step * CGFloat(i % 7) - 6),
                                bounds: -18...max(width, inner - 18)
                            ))
                            .allowsHitTesting(false)
                            .transition(.opacity.animation(.easeOut(duration: 0.16)))
                            .id(i)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .accessibilityElement()
                .accessibilityLabel("Tasks done each day over the last 16 weeks")
                .accessibilityChartDescriptor(RhythmGraph(cells: cells, today: today))
            }
        }
    }
}

/// A day's square: its gray, or an outline for a day that doesn't count; today ringed. Pointed at, a little larger.
private struct Square: View {
    let cell: Stats.Cell
    let size: CGFloat
    let picked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let radius = size * 0.29
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if let level = cell.level {
                shape.fill(RhythmCard.grays[level])
            } else {
                shape.strokeBorder(.line, lineWidth: 1)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if cell.today {
                RoundedRectangle(cornerRadius: radius + 1.5, style: .continuous)
                    .strokeBorder(.surface, lineWidth: 1.5)
                    .padding(-1.5)
                RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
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
    let cells: [Stats.Cell]
    let today: DayKey

    func makeChartDescriptor() -> AXChartDescriptor {
        let days = cells.filter { $0.level != nil }
        let names = days.map { $0.today ? "Today" : Dates.medium($0.day) }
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
