import SwiftUI

/// How Analytics lays itself out, from the width of the page (not of the window: the sidebars on either side fold it
/// the same way), as analytics.css does: the result and its four numbers in one row on a wide page, the numbers under
/// it on a narrower one and two by two on a phone; the effort and the rhythm side by side once there is room, the chart
/// and the two then one height.
struct AnalyticsLayout: Equatable {
    /// The result and the four numbers side by side (wider than 939).
    var headInRow = false
    /// A phone's width (600 or less): the numbers two by two, a little less air.
    var narrow = true
    /// The effort and the rhythm side by side (wider than 720).
    var twoAcross = false
    /// The chart's and the cards' height when they stand side by side (nil: each its own).
    var cardHeight: CGFloat?

    var margin: CGFloat { narrow ? 12 : 24 }
    var gap: CGFloat { narrow ? 12 : 14 }
    var top: CGFloat { narrow ? 12 : 20 }
    var bottom: CGFloat { narrow ? 28 : 24 }

    init(width: CGFloat, large: Bool) {
        narrow = width <= 600 || large
        headInRow = width > 939 && !large
        twoAcross = width > 720 && !large
    }
}

extension View {
    /// A card of the page: white, a hairline frame, round corners (`.an-card`).
    func analyticsCard() -> some View {
        background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.line, lineWidth: 1))
    }
}

/// A card's heading: "Done per day", "Effort", "Rhythm".
struct CardTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .type(Tokens.Typography.callout, weight: .semibold)
            .foregroundStyle(.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The line under a card's heading.
struct CardSub: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
    }
}

// MARK: - The period's result

/// The period's result, one comparison under it, and four plain numbers beside it (`Head`): one block, a hairline
/// between them.
struct AnalyticsHead: View {
    let page: Analytics.Page
    /// "This week", "Last month", "Nov 9 – 15".
    let name: String
    let layout: AnalyticsLayout

    @ScaledMetric(relativeTo: .caption) private var statWidth: CGFloat = 148

    var body: some View {
        let stats = AnalyticsWords.stats(page)
        Group {
            if layout.headInRow {
                HStack(alignment: .top, spacing: 0) {
                    result
                        .padding(.leading, 24)
                        .padding(.trailing, 20)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(stats, id: \.name) { s in
                        stat(s)
                            .padding(.horizontal, 20)
                            .padding(.top, 40)
                            .padding(.bottom, 18)
                            .frame(width: statWidth, alignment: .leading)
                            .overlay(alignment: .leading) { rule.padding(.vertical, 22) }
                    }
                }
                .padding(.trailing, 4)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    result
                        .padding(.horizontal, layout.narrow ? 18 : 24)
                        .padding(.top, layout.narrow ? 16 : 18)
                        .padding(.bottom, layout.narrow ? 14 : 16)
                    Rectangle().fill(.line).frame(height: 1)
                        .padding(.horizontal, layout.narrow ? 18 : 24)
                    if layout.narrow {
                        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                            GridRow {
                                cell(stats[0])
                                cell(stats[1]).overlay(alignment: .leading) { rule.padding(.vertical, 16) }
                            }
                            GridRow {
                                cell(stats[2]).overlay(alignment: .top) { Rectangle().fill(.line).frame(height: 1).padding(.leading, 18).padding(.trailing, 12) }
                                cell(stats[3])
                                    .overlay(alignment: .top) { Rectangle().fill(.line).frame(height: 1).padding(.leading, 12).padding(.trailing, 18) }
                                    .overlay(alignment: .leading) { rule.padding(.vertical, 16) }
                            }
                        }
                    } else {
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(Array(stats.enumerated()), id: \.element.name) { i, s in
                                stat(s)
                                    .padding(.horizontal, 16)
                                    .padding(.top, 15)
                                    .padding(.bottom, 17)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .overlay(alignment: .leading) {
                                        if i > 0 { rule.padding(.vertical, 16) }
                                    }
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics.head")
    }

    private var rule: some View {
        Rectangle().fill(.line).frame(width: 1)
    }

    private func cell(_ s: AnalyticsWords.Stat) -> some View {
        stat(s)
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var result: some View {
        let vs = AnalyticsWords.versus(page)
        let done = page.total.done
        let big: CGFloat = layout.narrow ? 48 : 58
        return VStack(alignment: .leading, spacing: 0) {
            Text(name)
                .type(Tokens.Typography.footnote, weight: .medium)
                .foregroundStyle(.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(AnalyticsWords.num(done))
                    .font(.system(size: big, weight: .light))
                    .tracking(-0.055 * big)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: Double(done)))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                Text(done == 1 ? "task done" : "tasks done")
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.leading, -3)
            .padding(.top, 2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if vs.direction != .none {
                    Image(systemName: vs.direction == .up ? "arrow.up" : "arrow.down")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.ink)
                }
                Text(vs.text)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(AnalyticsWords.plural(done, "{n} task done", "{n} tasks done")). \(vs.text).")
        .accessibilityAddTraits(.isHeader)
    }

    private func stat(_ s: AnalyticsWords.Stat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(s.name)
                .type(Tokens.Typography.caption, weight: .medium)
                .foregroundStyle(.ink3)
            Text(s.value)
                .font(.system(size: 26, weight: .regular))
                .tracking(-0.52)
                .monospacedDigit()
                .foregroundStyle(.ink)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.top, 6)
            Text(s.note)
                .type(Tokens.Typography.caption)
                .foregroundStyle(.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.name): \(s.value == "–" ? "none yet" : s.value), \(s.note)")
    }
}

// MARK: - Effort

/// The effort of the period (`Effort`): its done tasks by size, XS to XXL, a bar each, the count on top and the size with
/// its word under it. Only done tasks that have a size count; the line under the title says how many those are and who
/// sized them.
struct EffortCard: View {
    let total: Analytics.Tally
    let current: Bool
    let layout: AnalyticsLayout
    /// The card has a height of its own (beside the rhythm): the bars reach up as far as it allows.
    let fill: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false
    /// The size's word on up to two lines, so the bars all stand on one line.
    @ScaledMetric(relativeTo: .caption2) private var words: CGFloat = 30

    var body: some View {
        let most = max(1, total.levels.max() ?? 0)
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Effort")
            CardSub(AnalyticsWords.effortLine(total, current: current))
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<Sizes.names.count, id: \.self) { i in
                    level(i, count: total.levels[i], most: most)
                }
            }
            .padding(.horizontal, -6)
            .padding(.top, 12)
            .frame(maxHeight: fill ? .infinity : nil, alignment: .bottom)
        }
        .padding(.horizontal, layout.narrow ? 18 : 24)
        .padding(.top, layout.narrow ? 16 : 18)
        .padding(.bottom, layout.narrow ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        .analyticsCard()
        .onAppear { grown = true }
        .accessibilityElement(children: .contain)
    }

    private func level(_ i: Int, count n: Int, most: Int) -> some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                let room = max(0, g.size.height - 22)
                VStack(spacing: 6) {
                    Text(AnalyticsWords.num(n))
                        .type(Tokens.Typography.caption, weight: n > 0 ? .semibold : .medium)
                        .foregroundStyle(n > 0 ? Color.ink : .ink4)
                        .monospacedDigit()
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    if n > 0 {
                        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6, style: .continuous)
                            .fill(.ink)
                            .frame(width: 30, height: max(3, room * CGFloat(n) / CGFloat(most)))
                            .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0, anchor: .bottom)
                            .animation(Motion.choose(Motion.out(Tokens.Motion.data), reduceMotion: reduceMotion).delay(reduceMotion ? 0 : 0.12), value: grown)
                    } else {
                        Capsule().fill(.line2).frame(width: 30, height: 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(minHeight: fill ? 52 : 86, maxHeight: fill ? .infinity : 86)
            VStack(spacing: 4) {
                Text(Sizes.names[i])
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.2)
                    .monospacedDigit()
                    .foregroundStyle(.ink2)
                    .frame(width: 32, height: 18)
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                Text(Sizes.words[i])
                    .type(Tokens.Typography.caption2)
                    .foregroundStyle(.ink3)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(height: words, alignment: .top)
                    .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(.line2).frame(height: 1) }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Size: \(Sizes.names[i]), \(AnalyticsWords.sizeTip(i)): \(AnalyticsWords.plural(n, "{n} task", "{n} tasks"))")
    }
}

// MARK: - Rhythm

/// The rhythm of the last sixteen weeks up to the end of the period (or today), as a patch of sky like Speak's
/// (`Rhythm`): a star a day, larger and stronger the more got done on it, in five steps of gray (a quiet point when
/// nothing did). Days still ahead, and days before the first one, are small empty rings; today is ringed.
struct RhythmCard: View {
    let weeks: [Analytics.RhythmWeek]
    let today: DayKey
    let layout: AnalyticsLayout
    /// The card has a height of its own (beside the effort): the stars grow as large as it allows, at its foot.
    let fill: Bool

    @State private var size: CGSize = .zero

    private let gap: CGFloat = 2
    /// The five stars' sizes, as parts of a day's place.
    private static let stars: [CGFloat] = [0.24, 0.42, 0.58, 0.74, 0.9]
    private static let colors = [Tokens.rhythm0, Tokens.rhythm1, Tokens.rhythm2, Tokens.rhythm3, Tokens.rhythm4]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                CardTitle("Rhythm")
                Spacer(minLength: 0)
                key
            }
            CardSub("The last 16 weeks, a star a day")
            if fill { Spacer(minLength: 12) }
            sky
                .padding(.top, fill ? 0 : 12)
        }
        .padding(.horizontal, layout.narrow ? 18 : 24)
        .padding(.top, layout.narrow ? 16 : 18)
        .padding(.bottom, layout.narrow ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .analyticsCard()
    }

    /// Less · five stars · More.
    private var key: some View {
        HStack(spacing: 5) {
            Text("Less").padding(.trailing, 2)
            ForEach(0..<5, id: \.self) { i in
                Circle().fill(Self.colors[i].color).frame(width: CGFloat(3 + 2 * i), height: CGFloat(3 + 2 * i))
            }
            Text("More").padding(.leading, 2)
        }
        .font(.system(size: 11))
        .foregroundStyle(.ink3)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }

    /// A place a day, 18 points with a 2-point gap (up to 24 when the card has room), smaller when the card is narrow,
    /// so all sixteen weeks always fit.
    private var cell: CGFloat {
        let inner = size.width - (layout.narrow ? 36 : 48)
        let byWidth = (inner - 18 - 15 * gap) / 16
        if fill {
            let byHeight = (size.height - 75 - 32 - 6 * gap) / 7
            return max(9, min(byWidth, byHeight, 24))
        }
        return max(9, min(byWidth, 18))
    }

    private var sky: some View {
        let c = cell
        let letters = Dates.weekdayNames(.letter)
        let days = weeks.flatMap(\.cells)
        let active = days.count { !$0.ahead && $0.done > 0 }
        let counted = days.count { !$0.ahead }
        return HStack(alignment: .top, spacing: 8) {
            VStack(spacing: gap) {
                ForEach(0..<7, id: \.self) { r in
                    Text(letters[r])
                        .opacity(r % 2 == 0 ? 1 : 0)
                        .frame(height: c)
                }
            }
            .frame(width: 10)
            .padding(.top, 20)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: gap) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, w in
                        Color.clear.frame(width: c, height: 14)
                            .overlay(alignment: .leading) {
                                if let m = w.month {
                                    Text(Dates.monthsShort[m]).fixedSize()
                                }
                            }
                    }
                }
                HStack(spacing: gap) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { wi, w in
                        VStack(spacing: gap) {
                            ForEach(Array(w.cells.enumerated()), id: \.element.id) { ri, day in
                                Star(cell: day, size: c, delay: 0.12 + Double(wi) * 0.026 + Double(ri) * 0.009)
                            }
                        }
                    }
                }
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.ink3)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tasks done each day over the last 16 weeks")
        .accessibilityValue("\(active) of \(counted) days with something done")
        .accessibilityIdentifier("analytics.rhythm")
    }

    /// A day's place, and the star in the middle of it.
    private struct Star: View {
        let cell: Analytics.Cell
        let size: CGFloat
        let delay: Double
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var shown = false

        var body: some View {
            ZStack {
                if let level = cell.level {
                    Circle().fill(RhythmCard.colors[level].color)
                        .frame(width: size * RhythmCard.stars[level], height: size * RhythmCard.stars[level])
                } else {
                    Circle().strokeBorder(.line2, lineWidth: 1)
                        .frame(width: max(3, size * 0.3), height: max(3, size * 0.3))
                }
            }
            .scaleEffect(shown || reduceMotion ? 1 : 0)
            .opacity(shown || reduceMotion ? 1 : 0)
            .frame(width: size, height: size)
            .overlay {
                if cell.today {
                    Circle().strokeBorder(.ink, lineWidth: 1.5).padding(-2.5)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.spring(duration: 0.5, bounce: 0.35).delay(delay)) { shown = true }
            }
        }
    }
}
