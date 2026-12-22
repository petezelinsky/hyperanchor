import SwiftUI

/// Usage (the web's `UsagePage`): a page of Settings (owner, 2026-12-17: out of the side panel), on what the AI has
/// used. Today against the day's allowance and when it starts over, the last two weeks day by day with a few figures
/// drawn from them, and what things cost. (The web's teaser of a plan without the daily limit stays out of the app: the
/// App Store wants nothing announced that can't be had.)
struct UsagePage: View {
    static let days = 14

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The answer with the days; until it comes, today's part is what the app already knows.
    @State private var usage: Usage?
    @State private var failed = false
    private let offer = AIOffer.shared

    var body: some View {
        let known = usage ?? offer.usage
        let summary = UsageSummary(usage: known, days: Self.days)
        ScrollView {
            VStack(spacing: 0) {
                UsedToday(today: known?.today, summary: summary)
                if usage == nil, failed {
                    SettingsGroup(title: "Last \(Self.days) days") { retry }
                } else {
                    LastDays(days: usage.map { $0.history ?? [] }, summary: summary)
                }
                SettingsNote(text: "Speaking tasks, sorting them, the AI summary and the steps planned for your goals all draw on the same \(UsageSummary.count(summary.limit)) tokens a day. A minute of speech takes about \(UsageSummary.count(1000)), sorting it about \(UsageSummary.count(2000)), a summary about \(UsageSummary.count(3000)) and a week of steps for your goals about \(UsageSummary.count(1000)).")
            }
            .padding(.bottom, 24)
        }
        .settingsChrome("Usage")
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await load() } } }
    }

    /// Where the days would be when they didn't come.
    private var retry: some View {
        VStack(spacing: 8) {
            Text("Usage didn’t load. Check your connection and try again.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") {
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { failed = false }
                Task { await load() }
            }
            .buttonStyle(OutlineButtonStyle())
            .accessibilityIdentifier("settings.usage.retry")
        }
        .padding(SettingsMetrics.inset)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        do {
            let answer = try await model.session.backend.usage(history: Self.days)
            usage = answer
            failed = false
            AIOffer.shared.left(answer.today.left)
        } catch APIError.unauthorized {
            model.sessionEnded()
        } catch {
            guard !Task.isCancelled else { return }
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { failed = true }
        }
    }
}

/// Today, against the day's allowance: the tokens used, large; a bar, full at the allowance and past it; what's left and
/// when it starts over.
private struct UsedToday: View {
    /// nil while nothing is known of it.
    let today: Usage.Today?
    let summary: UsageSummary
    /// The day's figure, growing with the text.
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SettingsGroup(title: "Today", first: true) {
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { figure }
                    VStack(alignment: .leading, spacing: 0) { figure }
                }
                Capsule()
                    .fill(Color.ink.opacity(0.08))
                    .frame(height: 8)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(.ink).frame(width: g.size.width * summary.share)
                        }
                    }
                    .clipShape(Capsule())
                    .animation(Motion.choose(Motion.out(Tokens.Motion.data), reduceMotion: reduceMotion), value: summary.share)
                    .padding(.top, 12)
                    .accessibilityElement()
                    .accessibilityLabel(today.map { "\(UsageSummary.count($0.used)) of \(UsageSummary.count($0.limit)) tokens used today" } ?? "Loading")
                Text(today.map { "\(UsageSummary.count($0.left)) left · starts over at \(UsageSummary.resetsAt())" } ?? " ")
                    .font(.token(Tokens.Typography.footnote))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            .padding(SettingsMetrics.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "1,840 of 15,000 tokens": the number large, the rest beside it.
    @ViewBuilder
    private var figure: some View {
        Text(today.map { UsageSummary.count($0.used) } ?? "–")
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.025 * size)
            .monospacedDigit()
            .foregroundStyle(.ink)
        Text("of \(UsageSummary.count(summary.limit)) tokens")
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
    }
}

/// The last two weeks, a bar a day (today last) against the day's allowance (the dashed line, which the bars stand in
/// front of: a day past it rises above it whole), and a few figures. A tap on a day, a finger held on the chart and moving
/// along it, or the iPad's pointer says what the day used in the heading's row, where the average was: nothing floats
/// over the chart. A tapped day stays there until it's tapped again. The darkest bar is the day the heading speaks of:
/// today, until another one is read.
private struct LastDays: View {
    /// nil while loading.
    let days: [Usage.Day]?
    let summary: UsageSummary
    @State private var reading = DayReading()

    var body: some View {
        SettingsGroup(title: "Last \(UsagePage.days) days", trail: said) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    DashedLine().frame(width: 14)
                    Text("The day’s \(UsageSummary.count(summary.limit))")
                        .monospacedDigit()
                }
                .padding(.bottom, 10)
                DayChart(days: days, scale: UsageScale(days: days ?? [], limit: summary.limit), reading: $reading)
                HStack {
                    Text(days?.first.map { UsageSummary.dayLabel($0.day) } ?? " ")
                    Spacer(minLength: 0)
                    Text(days == nil ? "" : "Today")
                }
                .padding(.top, 6)
                .accessibilityHidden(true)
            }
            .font(.token(Tokens.Typography.caption2))
            .foregroundStyle(.ink3)
            .padding(SettingsMetrics.inset)
        }
        SettingsGroup {
            figure("Last 7 days", days == nil ? "–" : UsageSummary.tokens(summary.week))
            figure("Busiest day", summary.busiest.map { "\(UsageSummary.dayLabel($0.day)) · \(UsageSummary.tokens($0.tokens))" } ?? (days == nil ? "–" : "Nothing yet"))
            figure("Days with AI", days == nil ? "–" : "\(summary.active) of \(summary.days) · \(UsageSummary.requests(summary.requests))", last: true)
        }
    }

    /// The heading's row: the day being read ("Nov 28 · **5,400 tokens** · 4 requests"), or a day on average.
    private var said: Text? {
        guard let days else { return nil }
        guard let i = reading.day, days.indices.contains(i) else {
            return Text("\(UsageSummary.count(summary.perDay)) a day on average")
        }
        let day = i == days.count - 1 ? "Today" : UsageSummary.dayLabel(days[i].day)
        let tokens: Text = Text(UsageSummary.tokens(days[i].tokens)).fontWeight(.semibold).foregroundStyle(Color.ink)
        let requests = days[i].requests > 0 ? " · \(UsageSummary.requests(days[i].requests))" : ""
        return Text("\(day) · \(tokens)\(requests)")
    }

    /// (the longest value goes under its name before it would squeeze it)
    private func figure(_ title: String, _ value: String, last: Bool = false) -> some View {
        SettingsRow(title: title, last: last, stacksFrom: .xxLarge) { SettingsValue(text: value) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
    }
}

/// The chart: the bars in front of the allowance's line, over the tile of the day being read, on a hairline.
private struct DayChart: View {
    /// nil while loading.
    let days: [Usage.Day]?
    let scale: UsageScale
    @Binding var reading: DayReading
    /// Between two columns.
    static let gap: CGFloat = 6

    var body: some View {
        let count = max(1, days?.count ?? UsagePage.days)
        VStack(spacing: 0) {
            GeometryReader { geo in
                // A day's column and the gap after it.
                let slot = (geo.size.width + Self.gap) / CGFloat(count)
                let column = max(0, slot - Self.gap)
                ZStack(alignment: .topLeading) {
                    if let i = reading.day {
                        UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5, style: .continuous)
                            .fill(Color.ink.opacity(0.06))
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
            Rectangle().fill(Color.ink.opacity(0.12)).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Last \(UsagePage.days) days")
        .sensoryFeedback(.selection, trigger: reading.kept) { _, now in now != nil }
    }

    private func read(_ event: PointerPad.Event, slot: CGFloat, count: Int) {
        let day = { (p: CGPoint) in min(count - 1, max(0, Int(p.x / max(1, slot)))) }
        switch event {
        case .tap(let p): reading.press(day(p))
        case .hold(let p), .move(let p): reading.slide(to: day(p))
        case .hover(let p): reading.point(at: day(p))
        case .leave: reading.leave()
        case .lift, .away: break
        }
    }

    /// Where the bars will stand while they are on their way.
    private func waiting(_ count: Int, column: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: Self.gap) {
            ForEach(0..<count, id: \.self) { i in
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                    .fill(Color.ink.opacity(0.06))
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
            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                .fill(i == read ?? days.count - 1 ? Color.ink : .ink3)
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
        let name = i == days.count - 1 ? "Today" : UsageSummary.dayLabel(day.day)
        return "\(name): \(UsageSummary.tokens(day.tokens))" + (day.requests > 0 ? ", \(UsageSummary.requests(day.requests))" : "")
    }
}

/// The day's allowance, in dashes: across the chart, and in its key.
private struct DashedLine: View {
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
