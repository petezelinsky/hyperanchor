import SwiftUI

/// Goals before the first one. The agent asks what it is to be; under it stand three to begin with, dashed like everything that is
/// only offered, and a place for one's own. Each opens the goal's sheet with that written in, to be changed and kept.
struct FirstGoal: View {
    struct Start: Identifiable, Hashable {
        let title: String
        /// By when, as one of the slider's stops (`GoalMath.dueStops`); or a tick a day, so many days.
        var stop = 0
        var days: Int?

        var id: String { "start-\(title)" }

        @MainActor
        func draft(today: DayKey) -> GoalDraft {
            var draft = GoalDraft(nil)
            draft.title = tr(title)
            draft.due = GoalMath.dueStops(today: today)[stop]
            draft.run = days.map { GoalDraft.Days(count: $0) }
            return draft
        }
    }

    /// (One of each kind first: a tick a day, and steps.)
    private static let starts = [Start(title: mark("30 days of sport"), days: 30), Start(title: mark("Run 10 km"), stop: 3), Start(title: mark("Speak Spanish"), stop: 5)]

    let today: DayKey
    /// The room there is for all of it.
    let size: CGSize
    let zoom: Namespace.ID
    /// Its own id on the page, which the sheet grows out of (`Opened.id`).
    let own: String
    let open: (Start?) -> Void

    static let gap: CGFloat = 10

    var body: some View {
        let width = min(size.width - 2 * GoalGrid.side, 460), side = (width - Self.gap) / 2, small = size.height < 520
        let high = min(side * 0.84, small ? 112 : 148)
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            AgentHead(words: .init(lead: tr("Something bigger?"), says: tr("What’s your first goal?"), note: tr("A tick a day, or step by step.")),
                      look: .down, size: AgentHead.greets(size.height), page: .goals)
                .padding(.horizontal, 16)
            Spacer(minLength: 16)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: Self.gap), count: 2), spacing: Self.gap) {
                ForEach(Array(Self.starts.enumerated()), id: \.element.id) { i, start in
                    square(tr(start.title), start.days == nil ? GoalWords.dueLong(start.draft(today: today).due, today: today) : tr("One tick a day"), id: start.id, at: i, high: high) { open(start) }
                }
                square(tr("Your own"), tr("Anything you want"), id: own, at: Self.starts.count, high: high) { open(nil) }
            }
            .frame(width: width)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: size.height)
    }

    private func square(_ title: String, _ about: String, id: String, at i: Int, high: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    DashedBox(size: GoalSquare.box)
                    Spacer()
                    TakeSign()
                }
                Spacer(minLength: 8)
                Text(title)
                    .type(Tokens.Typography.callout, weight: .medium)
                    .foregroundStyle(.ink)
                Text(about)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                    .padding(.top, 1)
            }
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.leading)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: high)
            .background {
                RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                    .fill(.surface)
                    .strokeBorder(.ink4, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
            }
            .contentShape(Rectangle())
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .modifier(GoalZoomSource(id: id, namespace: zoom))
        }
        .buttonStyle(GoalCardPress())
        .modifier(AgentHead.ComesIn(page: .goals, after: 0.62 + Double(i) * 0.08))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(id == own ? tr("New goal") : title)
        .accessibilityValue(about)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(id == own ? "goals.new" : "goals.start")
    }
}
