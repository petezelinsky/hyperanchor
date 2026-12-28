import SwiftUI

/// The day's AI tokens, on Analytics' cards. How many are left, on its bar; what takes how
/// many of them (a tap shows how far the bar would go back for it); and what was used on each of the last days. The profile's
/// card grows into it; in Settings it is one of the pages.
struct TokensPage: View {
    static let days = 14

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The answer with the days; until it comes, today's part is what the app already knows.
    @State private var usage: Usage?
    @State private var failed = false
    @State private var taking: Taking?
    private let offer = AIOffer.shared

    var body: some View {
        // (What a call has used since is known at once: the offer's figure is the newest.)
        let today = offer.usage?.today ?? usage?.today
        let summary = UsageSummary(usage: usage ?? offer.usage, days: Self.days)
        ScrollView {
            VStack(spacing: 12) {
                LeftToday(today: today, taking: taking).modifier(Paper())
                VStack(alignment: .leading, spacing: 8) {
                    Takes(taking: $taking).modifier(Paper(bare: true))
                    Text(tr("The Agent has tokens of its own, enough for about ten plans a day."))
                        .analyticsNote()
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                }
                Group {
                    if usage == nil, failed { retry } else { LastDays(days: usage.map { $0.history ?? [] }, summary: summary) }
                }
                .modifier(Paper())
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await load() } } }
    }

    /// Where the days would be when they didn't come.
    private var retry: some View {
        VStack(spacing: 8) {
            Text(tr("The last days didn’t load. Check your connection and try again."))
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(tr("Try again")) {
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { failed = false }
                Task { await load() }
            }
            .buttonStyle(OutlineButtonStyle())
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        do {
            let answer = try await model.session.backend.usage(history: Self.days)
            usage = answer
            failed = false
            offer.left(answer.today.left)
        } catch APIError.unauthorized {
            model.sessionEnded()
        } catch {
            guard !Task.isCancelled else { return }
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { failed = true }
        }
    }

    private struct Paper: ViewModifier {
        /// It goes to the card's edges.
        var bare = false

        func body(content: Content) -> some View {
            content
                .padding(bare ? EdgeInsets() : EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
                .analyticsCard()
        }
    }
}

/// The tokens' own sheet, out of the profile's card.
struct TokensSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TokensPage()
                .background(.surface)
                .navigationTitle(tr("Tokens"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.surface, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { CloseToolbarButton { dismiss() } }
                }
        }
        .tint(.ink)
        .sheetSurface(.surface)
    }
}

// MARK: - The page's cards

extension Usage.Today {
    /// How much of the day's is left, 0…1.
    var shareLeft: Double { limit > 0 ? min(1, max(0, Double(left) / Double(limit))) : 0 }
}

/// What the tokens go to, and about how many of them.
private enum Taking: CaseIterable {
    case speak, summary, plan, type

    var name: String {
        switch self {
        case .speak: tr("Speak for a minute")
        case .summary: tr("Get a summary")
        case .plan: tr("Plan a week of steps")
        case .type: tr("Type a task")
        }
    }

    var tokens: Int {
        switch self {
        case .speak, .summary: 3000
        case .plan: 1000
        case .type: 0
        }
    }

    /// Over the number, while it says what would be left then.
    var after: String {
        switch self {
        case .speak: tr("After a minute of speaking")
        case .summary: tr("After a summary")
        case .plan: tr("After planning a week")
        case .type: tr("After typing a task")
        }
    }
}

/// What is left of the day: the number, the bar, and what that is enough for.
private struct LeftToday: View {
    /// nil while nothing is known of it.
    let today: Usage.Today?
    /// What is being tried out.
    let taking: Taking?

    var body: some View {
        let limit = max(1, today?.limit ?? UsageSummary.allowance), left = max(0, (today?.left ?? 0) - (taking?.tokens ?? 0))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(taking?.after ?? tr("Today")).analyticsTitle()
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
                Text(tr("Full again at {time}", ["time": UsageSummary.resetsAt()])).analyticsNote()
            }
            CardNumber(number: today == nil ? nil : left, words: tr("left of {n}", ["n": num(limit)]))
                .padding(.top, 12)
            ShareBar(share: today?.shareLeft ?? 0, after: taking == nil ? nil : Double(left) / Double(limit))
                .padding(.top, 14)
            Text(today == nil ? " " : Self.enough(left))
                .type(Tokens.Typography.body)
                .foregroundStyle(.ink2)
                .contentTransition(.opacity)
                .padding(.top, 12)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }

    /// In what a person does with them: a minute of speaking takes about three thousand, sorting it included.
    static func enough(_ left: Int) -> String {
        let minutes = left / 3000
        if minutes > 1 { return trn(minutes, "Enough for about {n} minute of speaking", "Enough for about {n} minutes of speaking") }
        let seconds = Int(Speaking.seconds(left: left)) / 5 * 5
        if minutes == 1 || seconds >= 60 { return tr("Enough for about a minute of speaking") }
        if TimeInterval(seconds) >= Speaking.least { return trn(seconds, "Enough for about {n} second of speaking", "Enough for about {n} seconds of speaking") }
        return left > 0 ? tr("Too few to speak a task today") : tr("All of today’s are spent")
    }
}

/// What takes how many of them, a row each. A tap on one tries it out on the bar above, for a moment.
private struct Takes: View {
    @Binding var taking: Taking?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tries = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("What it takes")).analyticsTitle()
                .padding(.horizontal, 16)
                .frame(height: TaskCard.line)
            ForEach(Taking.allCases, id: \.self) { one in
                RowLine()
                Button { show(one) } label: {
                    HStack(spacing: 12) {
                        Text(one.name).foregroundStyle(.ink)
                        Spacer(minLength: 0)
                        Text(one.tokens == 0 ? tr("Nothing|tokens") : tr("About {n}", ["n": num(one.tokens)]))
                            .monospacedDigit()
                            .foregroundStyle(taking == one ? .ink : .ink3)
                    }
                    .type(Tokens.Typography.callout)
                    .padding(.horizontal, 16)
                    .frame(minHeight: TaskCard.line)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .buttonStyle(SettingsGoStyle(last: true))
        .clipShape(Card.shape)
        .task(id: tries) {
            guard taking != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { taking = nil }
        }
    }

    private func show(_ one: Taking) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { taking = one }
        tries += 1
    }
}

/// The last two weeks, on Usage's own chart: what was used on each day, against as much as a day has. A tap on a day, or a
/// finger along them, says what it was, in the heading's place of the average.
private struct LastDays: View {
    /// nil while loading.
    let days: [Usage.Day]?
    let summary: UsageSummary
    @State private var reading = DayReading()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(tr("Last {n} days", ["n": num(TokensPage.days)])).analyticsTitle()
                Spacer(minLength: 0)
                said
                    .type(Tokens.Typography.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
            }
            // (One line in every language: «Последние 14 дней», «в среднем 5 400 в день».)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                DashedLine().frame(width: 14)
                Text(tr("The day’s {n}", ["n": num(summary.limit)])).monospacedDigit()
            }
            .padding(.top, 14)
            .padding(.bottom, 10)
            DayChart(days: days, scale: UsageScale(days: days ?? [], limit: summary.limit), reading: $reading)
            HStack {
                Text(days?.first.map { UsageSummary.dayLabel($0.day) } ?? " ")
                Spacer(minLength: 0)
                Text(days == nil ? "" : tr("Today"))
            }
            .padding(.top, 6)
            .accessibilityHidden(true)
        }
        .type(Tokens.Typography.caption2)
        .foregroundStyle(.ink3)
    }

    /// The day being read ("Nov 28: **5,400 tokens**"), or a day on average.
    private var said: Text {
        guard let days else { return Text(" ") }
        guard let i = reading.day, days.indices.contains(i) else {
            return Text(tr("{n} a day on average", ["n": num(summary.perDay)]))
        }
        let tokens = Text(UsageSummary.tokens(days[i].tokens)).fontWeight(.semibold).foregroundStyle(Color.ink)
        return Text("\(i == days.count - 1 ? tr("Today") : UsageSummary.dayLabel(days[i].day)): \(tokens)")
    }
}
