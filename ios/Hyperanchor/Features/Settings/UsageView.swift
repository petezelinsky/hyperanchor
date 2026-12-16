import SwiftUI

/// Usage (UsageSheet.tsx): a window of its own, from the account menu, on what the AI has used. Today against the day's
/// allowance, the last two weeks day by day with a few figures drawn from them, and what things cost. The whole screen
/// on iPhone, a window of its own on iPad.
struct UsageView: View {
    var body: some View {
        NavigationStack {
            UsagePage()
        }
        .settingsLayout()
        .presentationBackground(.elevated)
        .tint(.ink)
    }
}

private struct UsagePage: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.settingsMargin) private var margin
    @State private var failed = false
    /// The last days, oldest first; nil while they're on their way.
    @State private var history: [UsageChart.Day]?
    /// The server didn't send the days (it couldn't be reached, or is older than the history): the chart stays away.
    @State private var noHistory = false
    private let offer = AIOffer.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if failed && offer.usage == nil {
                    Text("Usage didn’t load. Check your connection and try again.")
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .accessibilityIdentifier("usage.failed")
                } else {
                    today
                    if !noHistory {
                        LastDays(days: history, limit: limit)
                    }
                    SettingsNote(text: "Speaking tasks, sorting them, the AI summary and the steps planned for your goals all draw on the same \(UsageChart.count(limit)) tokens a day. A minute of speech takes about 1,000, sorting it about 2,000, a summary about 3,000, a week of steps for your goals about 1,000.")
                        .padding(.top, noHistory ? 28 : 6)
                }
            }
            .padding(.horizontal, margin)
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
        .task { await load() }
    }

    /// The day's allowance (the server's, or the usual 15,000 until it has said).
    private var limit: Int {
        offer.usage?.today.limit ?? UsageChart.allowance
    }

    /// Today, against the day's allowance: the bar is full at the allowance and stays full past it.
    private var today: some View {
        let t = offer.usage?.today
        let fraction = t.map { $0.limit > 0 ? min(1, Double($0.used) / Double($0.limit)) : 0 } ?? 0
        return SettingsGroup(label: "Today", first: true) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(t.map { UsageChart.count($0.used) } ?? "–")
                    .font(.system(.largeTitle, weight: .semibold))
                    .tracking(-0.85)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                Text("of \(UsageChart.count(limit)) tokens")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("usage.used")

            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Tokens.groove.color)
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(.ink)
                            .frame(width: g.size.width * CGFloat(fraction))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .animation(.easeOut(duration: Tokens.Motion.data), value: fraction)
                .padding(.top, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(t.map { "\(UsageChart.count($0.used)) of \(UsageChart.count($0.limit)) tokens used today" } ?? "Loading")

            Text(t.map { "\(UsageChart.count($0.left)) left · starts over at \(UsageChart.resetsAt())" } ?? " ")
                .font(.token(Tokens.Typography.caption))
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .padding(.top, 8)
                .accessibilityIdentifier("usage.left")
        }
    }

    /// Today's figure is the one the whole app shares (the account menu says the same); the days come with their own
    /// question (`GET /api/usage?history=14`).
    private func load() async {
        let backend = model.session.backend
        if await offer.refresh(backend) == nil, offer.usage == nil {
            failed = true
            return
        }
        let answer = try? await backend.usage(history: UsageChart.days)
        if let days = answer?.history {
            history = days.map { UsageChart.Day(day: $0.day.description, tokens: $0.tokens, requests: $0.requests) }
        } else {
            noHistory = true
        }
    }
}

/// The last two weeks, a bar a day (today last, in ink) against the day's allowance (the dashed line), and a few figures.
/// Tapping a day says what it used in the heading's row, where the average was; nothing floats over the chart. VoiceOver
/// reads each day as a button with its numbers.
private struct LastDays: View {
    /// nil while loading.
    let days: [UsageChart.Day]?
    let limit: Int
    @State private var at: Int?
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let list = days ?? []
        let scale = UsageChart.scale(list, limit: limit)
        let figures = UsageChart.figures(list)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Last \(UsageChart.days) days")
                    .font(.token(Tokens.Typography.caption, weight: .semibold))
                    .foregroundStyle(.ink3)
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                reading(list, average: figures.average)
                    .font(.token(Tokens.Typography.caption))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                    .accessibilityIdentifier("usage.reading")
            }

            HStack(spacing: 6) {
                DashedRule()
                    .stroke(Color.ink3, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 14, height: 1)
                Text("The day’s \(UsageChart.count(limit))")
            }
            .font(.token(Tokens.Typography.caption2))
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .padding(.top, 12)
            .accessibilityElement(children: .combine)

            chart(list, scale: scale)
                .padding(.top, 8)

            HStack {
                Text(list.first.map { UsageChart.label($0.day) } ?? " ")
                Spacer(minLength: 0)
                Text(days == nil ? "" : "Today")
            }
            .font(.token(Tokens.Typography.caption2))
            .foregroundStyle(.ink3)
            .padding(.top, 6)
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                SettingsRow(title: "Last 7 days") {
                    SettingsValue(text: days == nil ? "–" : UsageChart.tokens(figures.week))
                }
                SettingsRow(title: "Busiest day", sep: true) {
                    SettingsValue(text: busiest(figures.busiest))
                }
                SettingsRow(title: "Days with AI", sep: true) {
                    SettingsValue(text: days == nil ? "–" : "\(UsageChart.count(figures.active)) of \(UsageChart.count(UsageChart.days)) · \(UsageChart.requests(figures.requests))")
                }
            }
            .padding(.top, 16)
        }
        .padding(.top, 28)
        .onAppear { if days != nil { grow() } }
        .onChange(of: days == nil) { _, loading in if !loading { grow() } }
    }

    /// The day reached, or the average.
    @ViewBuilder
    private func reading(_ list: [UsageChart.Day], average: Int) -> some View {
        if let at, list.indices.contains(at) {
            let day = list[at]
            let used = Text(UsageChart.tokens(day.tokens)).fontWeight(.semibold).foregroundStyle(.ink)
            let asked: String = day.requests > 0 ? " · \(UsageChart.requests(day.requests))" : ""
            Text("\(name(at, in: list)) · \(used)\(asked)")
                .accessibilityHidden(true)
        } else if days != nil {
            Text("\(UsageChart.count(average)) a day on average")
        }
    }

    private func busiest(_ day: UsageChart.Day?) -> String {
        guard days != nil else { return "–" }
        guard let day else { return "nothing yet" }
        return "\(UsageChart.label(day.day)) · \(UsageChart.tokens(day.tokens))"
    }

    private func name(_ i: Int, in list: [UsageChart.Day]) -> String {
        i == list.count - 1 ? "Today" : UsageChart.label(list[i].day)
    }

    /// The bars, the allowance's dashed line over them, and the baseline. While loading, quiet gray bars of no meaning.
    private func chart(_ list: [UsageChart.Day], scale: UsageChart.Scale) -> some View {
        let count = days == nil ? UsageChart.days : max(1, list.count)
        return GeometryReader { g in
            let column = (g.size.width + 6) / CGFloat(count)
            let width = min(19, (column - 6) * 0.7)
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { i in
                    bar(i, list: list, scale: scale, width: width)
                        .frame(width: column)
                }
            }
            .offset(x: -3)
        }
        .frame(height: CGFloat(UsageChart.plot))
        .overlay(alignment: .top) {
            // The allowance, as the line the bars reach for; over the bars, so a day past it still shows where it is.
            DashedRule()
                .stroke(Color.ink4, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .frame(height: 1)
                .offset(y: CGFloat(scale.line))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(.line2).frame(height: 1).accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Last \(UsageChart.days) days")
        .accessibilityIdentifier("usage.chart")
    }

    @ViewBuilder
    private func bar(_ i: Int, list: [UsageChart.Day], scale: UsageChart.Scale, width: CGFloat) -> some View {
        if days == nil {
            UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                .fill(.surface3)
                .frame(width: width, height: CGFloat(UsageChart.plot) * CGFloat(18 + (i * 37) % 46) / 100)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .accessibilityHidden(true)
        } else if i < list.count {
            let day = list[i]
            let lit = at == i
            let dark = i == list.count - 1 || lit
            let asked: String = day.requests > 0 ? ", \(UsageChart.requests(day.requests))" : ""
            let spoken: String = "\(name(i, in: list)): \(UsageChart.tokens(day.tokens))\(asked)"
            Button {
                at = lit ? nil : i
            } label: {
                ZStack(alignment: .bottom) {
                    UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5, style: .continuous)
                        .fill(lit ? Color.surface3 : Color.clear)
                        .padding(.horizontal, 3)
                    if day.tokens > 0 {
                        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                            .fill(dark ? Color.ink : Color.ink3)
                            .frame(width: width, height: CGFloat(scale.bar(day.tokens)))
                            .scaleEffect(x: 1, y: grown || reduceMotion ? 1 : 0.001, anchor: .bottom)
                            .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.data).delay(0.018 * Double(i)), value: grown)
                    } else {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(.line2)
                            .frame(width: width, height: 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: Tokens.Motion.fast), value: lit)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(lit ? .isSelected : [])
        }
    }

    private func grow() {
        guard !grown else { return }
        grown = true
    }
}

/// A straight line across the middle of its frame, to stroke dashed.
private struct DashedRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
