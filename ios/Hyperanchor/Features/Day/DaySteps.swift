import SwiftUI

// "From your goals" (the web's `FromGoals`): the steps the AI wrote for the goals with "Plan with AI" on, between the
// day's tasks and the earlier days'. They aren't tasks yet, so they are dashed outlines rather than cards: each with
// Claude's spark where a task's box would be, its words, how long it takes (and for which day, if not today), its
// goal, "Add" and "Not now".

/// A step a goal suggests. Add makes it a task on its day (today, for a day gone by); × waves it away; its goal's name
/// leads to the goal. iPhone: swipe right to add, left for not now. Hold it for the same, and the way to its goal.
struct DayStepRow: View {
    let step: GoalStep
    let goal: Goal?
    let today: DayKey
    let add: () -> Void
    let dismiss: () -> Void

    @Environment(Router.self) private var router
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        spark
                        words
                    }
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        buttons
                    }
                }
            } else {
                HStack(spacing: 0) {
                    spark
                    words
                    buttons
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: (narrow ? 50 : 48) * scale)
        .background {
            RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
                .strokeBorder(.line2, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .accessibilityHidden(true)
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous))
        .cardRow(wide: !narrow)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: add) { Label("Add", systemImage: "plus") }
                .tint(SwipeTint.neutral)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: dismiss) { Label("Not now", systemImage: "xmark") }
                .tint(SwipeTint.neutral)
        }
        .contextMenu {
            Button("Add", systemImage: "plus", action: add)
            Button("Not now", systemImage: "xmark", action: dismiss)
            if let goal {
                Divider()
                Button("Open goal", systemImage: "arrow.up.right") { router.openGoal(goal.id) }
            }
        }
    }

    /// Claude's spark where a task's box would be: the step's words start where the tasks' do.
    private var spark: some View {
        Image(systemName: Icon.agent)
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(.ink3)
            .frame(width: 30, alignment: .leading)
            .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(step.title)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink2)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
            HStack(spacing: 8) {
                Text(DayEntry.when(step, today: today))
                    .fixedSize()
                if let goal {
                    // The goal's mark and name: they lead to the goal.
                    HStack(spacing: 4) {
                        Image(systemName: Icon.goals)
                            .font(.system(size: 9, weight: .regular))
                            .accessibilityHidden(true)
                        Text(goal.title)
                            .lineLimit(1)
                    }
                    .contentShape(GoalReach())
                    .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 5, style: .continuous).inset(by: -4))
                    .onTapGesture { router.openGoal(goal.id) }
                    .hoverEffect(.highlight)
                }
            }
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
        }
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityActions {
            Button("Add", action: add)
            Button("Not now", action: dismiss)
            if let goal { Button("Open goal") { router.openGoal(goal.id) } }
        }
    }

    /// "Easy 4 km before breakfast, 30 min, Goal: Half-marathon in April".
    private var spoken: String {
        [step.title, DayEntry.when(step, today: today), goal.map { "Goal: \($0.title)" }].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: add) {
            HStack(spacing: 4) {
                Image(systemName: Icon.plus)
                    .font(.system(size: 10, weight: .medium))
                    .accessibilityHidden(true)
                Text("Add")
            }
        }
        .buttonStyle(StepAddStyle())
        .accessibilityLabel("Add “\(step.title)” to Tasks")
        .accessibilityIdentifier("step.add")
        Button(action: dismiss) {
            Image(systemName: Icon.close)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.ink2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(.vertical, -6)
        .padding(.leading, -4)
        .padding(.trailing, -6)
        .accessibilityLabel("Not now")
        .accessibilityIdentifier("step.dismiss")
    }
}

/// "Add" on a step: the web's small button (the page's color, a hairline ring, 28 points high), answering in 44.
private struct StepAddStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(minHeight: 28)
            .background(configuration.isPressed ? Color.surface3 : .surface, in: shape)
            .overlay { shape.strokeBorder(.line2, lineWidth: 1) }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Under the steps: where they come from.
struct DayStepsNote: View {
    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: Icon.agent)
                .font(.system(size: 10, weight: .regular))
                .accessibilityHidden(true)
            Text("One step a day for each goal with “Plan with AI” on. Add what fits.")
        }
        .font(.token(Tokens.Typography.caption))
        .foregroundStyle(.ink3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, narrow ? 24 : 12)
        .padding(.trailing, 16)
        .padding(.top, 8 - TaskCard.gap / 2)
        .padding(.bottom, 12)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// The goals whose step for today was added or waved away: Day offers them nothing more until tomorrow
/// (`readRested` / `saveRested` on the web). Kept for the day it was written on; another day starts afresh.
struct RestedGoals: Equatable {
    var day: DayKey?
    var goals: Set<String> = []

    private static let key = "restedGoals"

    /// Today's resting goals: `known` when the screen has them, otherwise what was kept for today.
    static func goals(on today: DayKey, _ known: Set<String>?, defaults: UserDefaults) -> Set<String> {
        if let known { return known }
        guard let saved = defaults.dictionary(forKey: key), saved["day"] as? String == today.description,
              let goals = saved["goals"] as? [String] else { return [] }
        return Set(goals)
    }

    static func save(_ rested: RestedGoals, defaults: UserDefaults) {
        guard let day = rested.day else { return }
        defaults.set(["day": day.description, "goals": Array(rested.goals).sorted()], forKey: key)
    }
}
