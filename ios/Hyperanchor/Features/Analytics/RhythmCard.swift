import SwiftUI

/// "Rhythm", as the web's Rhythm: the last 16 weeks up to the end of the period (or today) as a patch of sky like
/// Speak's, a week to a column: a star a day, larger and stronger the more got done on it, in five steps of gray (none,
/// 1–2, 3–4, 5–7, 8 or more; a quiet point when nothing did). Days still ahead, and days before the person's first,
/// are small empty rings; today is ringed. The stars come out week by week when the page arrives, and the fullest days
/// twinkle, slowly, each at its own pace (still, with Reduce Motion).
///
/// Pointing at a star — a tap, touch and hold then slide, or the iPad's pointer — rings its place, and the line under
/// the title says its day and what got done on it.
struct RhythmCard: View {
    let weeks: [Stats.RhythmWeek]
    let today: DayKey
    /// A short window (the iPad on its side): smaller places, as on the web.
    var tight = false

    @Environment(\.analyticsWidth) private var room
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card's width inside its padding (`100cqw` on the web).
    @State private var inner: CGFloat = 0
    @State private var pointing = Pointing()
    /// The stars have come out.
    @State private var out = false

    /// Rhythm's five steps of gray, from nothing done to eight or more.
    static let grays: [Color] = [Tokens.rhythm0, Tokens.rhythm1, Tokens.rhythm2, Tokens.rhythm3, Tokens.rhythm4].map(\.color)
    /// How much of its place a star of each step fills.
    static let shares: [CGFloat] = [0.24, 0.42, 0.58, 0.74, 0.9]

    private let gap: CGFloat = 2

    /// A day's place: as the card's width allows, 9 to 18 points (14 on a short window; 24 on a phone, where the card has
    /// the whole width to itself), so all sixteen weeks always fit beside the weekdays' letters.
    private var size: CGFloat {
        let fit = (inner - 18 - gap * CGFloat(Stats.rhythmWeeks - 1)) / CGFloat(Stats.rhythmWeeks)
        return min(tight ? 14 : room <= Fold.phone ? 24 : 18, max(9, fit.rounded(.down)))
    }

    var body: some View {
        let cells = weeks.flatMap(\.cells)
        let picked = pointing.picked.flatMap { cells.indices.contains($0) ? $0 : nil }
        VStack(alignment: .leading, spacing: 0) {
            header
            // The line under the title; while a star is pointed at, its day and what got done on it.
            Text("The last 16 weeks, a star a day")
                .foregroundStyle(.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(picked == nil ? 1 : 0)
                .accessibilityHidden(picked != nil)
                .overlay(alignment: .topLeading) {
                    if let picked {
                        Text(AnalyticsWords.tip(cells[picked], today: today))
                            .foregroundStyle(.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .type(Tokens.Typography.footnote)
                .animation(Motion.choose(Pointed.swap, reduceMotion: reduceMotion), value: picked != nil)
                .padding(.top, 2)
            grid(cells, picked: picked)
                .padding(.top, tight ? 10 : 12)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { inner = $0 }
        .padding(.horizontal, room <= Fold.phone ? 18 : room <= Fold.snug ? 20 : 24)
        .padding(.top, room <= Fold.phone ? 16 : tight ? 14 : 18)
        .padding(.bottom, room <= Fold.phone || tight ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .analyticsCard()
        .onAppear { out = true }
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

    /// Less · • ● More: the five stars, from a quiet point to the fullest day.
    private var key: some View {
        HStack(spacing: 5) {
            Text("Less").padding(.trailing, 2)
            ForEach(Self.grays.indices, id: \.self) { i in
                Circle()
                    .fill(Self.grays[i])
                    .frame(width: CGFloat(3 + 2 * i), height: CGFloat(3 + 2 * i))
            }
            Text("More").padding(.leading, 2)
        }
        .type(Tokens.Typography.caption2)
        .foregroundStyle(.ink3)
        .lineLimit(1)
        .fixedSize()
        .accessibilityHidden(true)
    }

    // MARK: The stars

    private func grid(_ cells: [Stats.Cell], picked: Int?) -> some View {
        let step = size + gap
        let width = step * CGFloat(Stats.rhythmWeeks) - gap
        let height = step * 7 - gap
        let names = Dates.weekdayNames(.letter)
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
                        Star(cell: cell, size: size, week: i / 7, row: i % 7, picked: picked == i, out: out)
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
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .accessibilityElement()
                .accessibilityLabel("Tasks done each day over the last 16 weeks")
                .accessibilityChartDescriptor(RhythmGraph(cells: cells, today: today))
            }
        }
    }
}

/// A day's place and the star in the middle of it: a quiet point when nothing got done, larger and stronger the more
/// did; a small empty ring for a day that doesn't count. Today's place is ringed in ink, a little clear of the star; the
/// place pointed at is ringed in gray, its star a little larger. Coming out, a star grows past its size and settles
/// (week by week, top to bottom); the fullest twinkle.
private struct Star: View {
    let cell: Stats.Cell
    let size: CGFloat
    let week: Int
    let row: Int
    let picked: Bool
    let out: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// When this star comes out, after the page arrives (the web's `120ms + w × 26ms + r × 9ms`).
    private var delay: Double { 0.12 + Double(week) * 0.026 + Double(row) * 0.009 }

    var body: some View {
        let shown = out || reduceMotion
        ZStack {
            if let level = cell.level {
                let side = (size * RhythmCard.shares[level]).rounded()
                if level == 4 {
                    // The fullest days twinkle, each at its own pace, once the stars have come out.
                    Twinkling(side: side, pace: 4.2 + Double((week * 7 + row) % 5) * 0.7,
                              wait: delay + 0.7 + Double((week * 13 + row * 5) % 11) * 0.6)
                } else {
                    Circle()
                        .fill(RhythmCard.grays[level])
                        .frame(width: side, height: side)
                }
            } else {
                let side = max(3, (size * 0.3).rounded())
                Circle()
                    .strokeBorder(.line2, lineWidth: 1)
                    .frame(width: side, height: side)
            }
        }
        // (Each animation holds only what it names: a star grows where it stands, and never travels to its place when
        // the places find their size.)
        .animation(.easeOut(duration: 0.15)) { $0.scaleEffect(picked && !reduceMotion ? 1.18 : 1) }
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.42).delay(delay)) {
            $0.scaleEffect(shown ? 1 : 0.01).opacity(shown ? 1 : 0)
        }
        .frame(width: size, height: size)
        .overlay {
            if cell.today {
                Circle()
                    .strokeBorder(.ink, lineWidth: 1.5)
                    .padding(-2.5)
            } else if picked {
                Circle()
                    .strokeBorder(.ink3, lineWidth: 1)
                    .padding(-1)
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The star of a fullest day: it dims and draws in a little, there and back in `pace` seconds, from `wait` seconds
/// after it appears. Still with Reduce Motion.
private struct Twinkling: View {
    let side: CGFloat
    let pace: Double
    let wait: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var low = false

    var body: some View {
        Circle()
            .fill(RhythmCard.grays[4])
            .frame(width: side, height: side)
            .scaleEffect(low ? 0.9 : 1)
            .opacity(low ? 0.7 : 1)
            // (Started in a turn of its own, after the stars have come out: their coming out is another animation.)
            .task(id: reduceMotion) {
                guard !reduceMotion else {
                    low = false
                    return
                }
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: pace / 2).repeatForever(autoreverses: true)) { low = true }
            }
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
