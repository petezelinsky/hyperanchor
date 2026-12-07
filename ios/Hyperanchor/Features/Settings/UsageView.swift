import SwiftUI

/// Usage (the web's `UsageSheet`): a window of its own, from the account (the iPad's account panel, the iPhone's side
/// panel), on what the AI has used. Today against the day's allowance and when it starts over, the last two weeks day by
/// day, a few figures drawn from them, and what things cost. (The web's teaser of a plan without the daily limit stays
/// out of the app: the App Store wants nothing announced that can't be had.)
struct UsageView: View {
    static let days = 14

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var usage: Usage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(.horizontal, sizeClass == .regular ? 24 : 20)
                    .padding(.top, 20)
                    .padding(.bottom, 24)
            }
            .background(.elevated)
            .navigationTitle("Usage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.showUsage = false
                    } label: {
                        Image(systemName: Icon.close)
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("usage.close")
                }
            }
        }
        .presentationBackground(.elevated)
        .tint(.ink)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if failed {
            Text("Usage didn’t load. Check your connection and try again.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else {
            let summary = UsageSummary(usage: usage, days: Self.days)
            VStack(alignment: .leading, spacing: 0) {
                today(summary)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Last \(Self.days) days")
                        .font(.token(Tokens.Typography.footnote, weight: .semibold))
                        .foregroundStyle(.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if usage != nil {
                        Text("\(UsageSummary.count(summary.perDay)) a day on average")
                            .font(.token(Tokens.Typography.caption))
                            .monospacedDigit()
                            .foregroundStyle(.ink3)
                    }
                }
                .padding(.top, 28)
                UsageChart(days: usage?.history ?? [], limit: summary.limit, loading: usage == nil)
                    .padding(.top, 20)
                UsageFigures(summary: summary, loaded: usage != nil)
                    .padding(.top, 20)
                Text("Speaking tasks, sorting them, the AI summary and the steps planned for your goals all draw on the same \(UsageSummary.count(summary.limit)) tokens a day. A minute of speech takes about \(UsageSummary.count(1000)), sorting it about \(UsageSummary.count(2000)), a summary about \(UsageSummary.count(3000)), a week of steps for your goals about \(UsageSummary.count(1000)).")
                    .font(.token(Tokens.Typography.caption))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    /// Today, against the day's allowance: the tokens used, large; a bar; what's left and when it starts over.
    private func today(_ summary: UsageSummary) -> some View {
        let today = usage?.today
        return VStack(alignment: .leading, spacing: 0) {
            Text("Today")
                .font(.token(Tokens.Typography.caption, weight: .medium))
                .foregroundStyle(.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(today.map { UsageSummary.count($0.used) } ?? "–")
                    .font(.system(size: 34, weight: .semibold))
                    .tracking(-0.025 * 34)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                Text("of \(UsageSummary.count(summary.limit)) tokens")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
            }
            .padding(.top, 4)
            Capsule()
                .fill(.surface3)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule().fill(.ink).frame(width: g.size.width * summary.share)
                    }
                }
                .animation(Motion.out(Tokens.Motion.data), value: summary.share)
                .padding(.top, 12)
                .accessibilityElement()
                .accessibilityLabel(today.map { "\(UsageSummary.count($0.used)) of \(UsageSummary.count($0.limit)) tokens used today" } ?? "Loading")
            Text(today.map { "\(UsageSummary.count($0.left)) left · starts over at \(UsageSummary.resetsAt())" } ?? " ")
                .font(.token(Tokens.Typography.caption))
                .foregroundStyle(.ink3)
                .padding(.top, 8)
        }
    }

    private func load() async {
        do {
            let answer = try await model.session.backend.usage(history: Self.days)
            usage = answer
            AIOffer.shared.left(answer.today.left)
        } catch APIError.unauthorized {
            router.showUsage = false
            model.session.expired()
        } catch {
            failed = true
        }
    }
}

/// The figures the window draws from the last days (the web's sums, kept apart from the drawing so they can be checked).
struct UsageSummary {
    let limit: Int
    /// Today's share of the allowance, 0…1.
    let share: Double
    /// Tokens a day on average over the days shown.
    let perDay: Int
    /// The last seven days' tokens.
    let week: Int
    /// The day that used the most, if any used anything.
    let busiest: Usage.Day?
    /// Days that used anything, and requests in all.
    let active: Int
    let requests: Int
    let days: Int

    /// The web's `DAILY_TOKENS`, until the server says.
    static let allowance = 15_000

    init(usage: Usage?, days: Int) {
        let history = usage?.history ?? []
        let today = usage?.today
        self.days = days
        limit = today.map { $0.limit > 0 ? $0.limit : Self.allowance } ?? Self.allowance
        share = today.map { $0.limit > 0 ? min(1, Double($0.used) / Double($0.limit)) : 0 } ?? 0
        let total = history.reduce(0) { $0 + $1.tokens }
        perDay = Int((Double(total) / Double(max(1, days))).rounded())
        week = history.suffix(7).reduce(0) { $0 + $1.tokens }
        busiest = history.reduce(nil as Usage.Day?) { best, day in day.tokens > (best?.tokens ?? 0) ? day : best }
        active = history.count { $0.tokens > 0 }
        requests = history.reduce(0) { $0 + $1.requests }
    }

    /// "4,480", as the web writes it.
    static func count(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// "Nov 14" for a UTC day key.
    static func dayLabel(_ key: String) -> String {
        DayKey(key).map(Dates.short) ?? key
    }

    /// When the allowance starts over (midnight UTC), on the person's own clock: "1:00 AM".
    static func resetsAt(now: Date = .now) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let next = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now)) ?? now
        return next.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US")))
    }
}

/// A bar a day (today last, in ink), against the day's allowance as a dashed line; a tap on a day says what it used.
private struct UsageChart: View {
    let days: [Usage.Day]
    let limit: Int
    let loading: Bool

    @State private var picked: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let height: CGFloat = 132

    var body: some View {
        let top = CGFloat(max(limit, days.map(\.tokens).max() ?? 0))
        VStack(alignment: .leading, spacing: 0) {
            // What the dashed line is, said above the bars rather than on the line (a day over the allowance reaches past it).
            HStack(spacing: 6) {
                Line()
                    .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 14, height: 1)
                Text("The day’s \(UsageSummary.count(limit))")
                    .monospacedDigit()
            }
            .font(.token(Tokens.Typography.caption2))
            .foregroundStyle(.ink3)
            .padding(.bottom, 10)
            .accessibilityHidden(true)

            GeometryReader { geo in
                let count = loading ? UsageView.days : days.count
                let gap: CGFloat = 6
                let slot = count > 0 ? (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count) : 0
                ZStack(alignment: .bottomLeading) {
                    Line()
                        .stroke(Color.ink4, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .frame(height: 1)
                        .offset(y: -height * CGFloat(limit) / max(1, top))
                    Rectangle().fill(.line2).frame(height: 1)
                    HStack(alignment: .bottom, spacing: gap) {
                        ForEach(0..<count, id: \.self) { i in
                            bar(i, of: count, top: top)
                                .frame(width: max(0, slot), height: height, alignment: .bottom)
                                .background {
                                    if picked == i {
                                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.surface2)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard !loading else { return }
                                    picked = picked == i ? nil : i
                                }
                                .accessibilityElement()
                                .accessibilityLabel(loading ? "" : "\(UsageSummary.dayLabel(days[i].day)): \(tokens(days[i].tokens))")
                                .accessibilityHidden(loading)
                        }
                    }
                }
                .frame(height: height)
                .overlay(alignment: .topLeading) {
                    if let picked, !loading, picked < days.count {
                        callout(days[picked])
                            .fixedSize()
                            .position(x: min(max(70, (CGFloat(picked) + 0.5) * (slot + gap)), geo.size.width - 70),
                                      y: max(18, height - height * CGFloat(days[picked].tokens) / max(1, top) - 26))
                            .transition(.opacity)
                    }
                }
                .animation(Motion.out(Tokens.Motion.fast), value: picked)
            }
            .frame(height: height)
            .sensoryFeedback(.selection, trigger: picked) { _, now in now != nil }

            HStack {
                Text(loading || days.isEmpty ? " " : UsageSummary.dayLabel(days[0].day))
                Spacer()
                Text(loading ? "" : "Today")
            }
            .font(.token(Tokens.Typography.caption2))
            .foregroundStyle(.ink3)
            .padding(.top, 6)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func bar(_ i: Int, of count: Int, top: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
        if loading {
            shape
                .fill(.surface3)
                .frame(maxWidth: 18)
                .frame(height: height * CGFloat(18 + (i * 37) % 46) / 100)
        } else if days[i].tokens > 0 {
            shape
                .fill(i == count - 1 ? Color.ink : Color.ink3)
                .frame(maxWidth: 18)
                .frame(height: max(2, height * CGFloat(days[i].tokens) / max(1, top)))
        } else {
            Capsule()
                .fill(.line2)
                .frame(maxWidth: 18)
                .frame(height: 2)
        }
    }

    /// What a day used: its date, its tokens and requests, in a small dark card above its bar.
    private func callout(_ day: Usage.Day) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(UsageSummary.dayLabel(day.day))
                .opacity(0.7)
            (Text(tokens(day.tokens)).fontWeight(.semibold) + Text(" · \(requests(day.requests))").foregroundStyle(.surface.opacity(0.7)))
                .monospacedDigit()
        }
        .font(.token(Tokens.Typography.caption))
        .foregroundStyle(.surface)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ink, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private func tokens(_ n: Int) -> String { "\(UsageSummary.count(n)) \(n == 1 ? "token" : "tokens")" }
    private func requests(_ n: Int) -> String { "\(UsageSummary.count(n)) \(n == 1 ? "request" : "requests")" }
}

/// Three figures under the chart, in a framed block: side by side where there's room, a line each on a phone.
private struct UsageFigures: View {
    let summary: UsageSummary
    let loaded: Bool
    @State private var width: CGFloat = 0

    var body: some View {
        let busy = summary.busiest.flatMap { $0.tokens > 0 ? $0 : nil }
        let figures: [(String, String, String)] = [
            ("Last 7 days", loaded ? UsageSummary.count(summary.week) : "–", "tokens"),
            ("Busiest day", busy.map { UsageSummary.dayLabel($0.day) } ?? "–",
             busy.map { "\(UsageSummary.count($0.tokens)) \($0.tokens == 1 ? "token" : "tokens")" } ?? "nothing yet"),
            ("Days with AI", loaded ? "\(summary.active) of \(summary.days)" : "–",
             "\(UsageSummary.count(summary.requests)) \(summary.requests == 1 ? "request" : "requests")"),
        ]
        let wide = width >= 420
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Group {
            if wide {
                HStack(spacing: 0) {
                    ForEach(Array(figures.enumerated()), id: \.offset) { i, f in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.0).font(.token(Tokens.Typography.caption)).foregroundStyle(.ink3)
                            Text(f.1).font(.token(Tokens.Typography.callout, weight: .semibold)).monospacedDigit().foregroundStyle(.ink)
                            Text(f.2).font(.token(Tokens.Typography.caption)).foregroundStyle(.ink3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .overlay(alignment: .leading) { if i > 0 { Rectangle().fill(.line).frame(width: 1) } }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(figures.enumerated()), id: \.offset) { i, f in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(f.0).font(.token(Tokens.Typography.caption)).foregroundStyle(.ink3)
                            Spacer(minLength: 8)
                            Text(f.1).font(.token(Tokens.Typography.footnote, weight: .semibold)).monospacedDigit().foregroundStyle(.ink)
                            Text(f.2).font(.token(Tokens.Typography.caption)).foregroundStyle(.ink3)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .overlay(alignment: .top) { if i > 0 { Rectangle().fill(.line).frame(height: 1) } }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .overlay { shape.strokeBorder(.line, lineWidth: 1) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// A straight line across, for strokes with dashes.
private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// The row that opens Usage: its sign, "Usage", and at its end how many of today's tokens are left ("4,480 left
/// today"; nothing while the figure loads). In the iPad's account panel and the iPhone's side panel.
struct UsageRow: View {
    /// nil while it loads.
    let usage: Usage?
    var height: CGFloat = 44
    var font: TypeStep = Tokens.Typography.footnote
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.ink2)
                    .frame(width: 16)
                Text("Usage")
                    .font(.token(font, weight: .medium))
                    .foregroundStyle(.ink)
                Spacer(minLength: 8)
                if let usage {
                    Text("\(UsageSummary.count(usage.today.left)) left today")
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityLabel("Usage")
        .accessibilityValue(usage.map { "\(UsageSummary.count($0.today.left)) tokens left today" } ?? "")
        .accessibilityIdentifier("account.usage")
    }
}
