import SwiftUI

// "From your goals" (the web's `FromGoals`): the steps the AI wrote for the goals with "Plan with AI" on, as dashed
// rows (not tasks yet), one a day for each goal. Add makes one a task on its day, tied to its goal and sized from its
// minutes; × ("Not now") waves it away, and the goal rests until tomorrow. Both answer with a toast and Undo. On a touch
// screen the swipes do the same: right adds, left waves it away.

/// A step the AI suggests for a goal: the spark where a task's box would be, its words, how long it takes (and on
/// which day, when it isn't for today) with its goal, then Add and ×.
struct GoalStepRow: View {
    let step: GoalStep
    let goal: Goal?
    let today: DayKey
    let add: () -> Void
    let dismiss: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .callout) private var minHeight: CGFloat = 50

    var body: some View {
        let wide = sizeClass == .regular
        HStack(spacing: 0) {
            Image(systemName: "sparkle")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.ink3)
                .frame(width: 30, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(step.title)
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink2)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                HStack(spacing: 8) {
                    Text(when)
                        .fixedSize()
                    if let goal {
                        HStack(spacing: 4) {
                            Image(systemName: Icon.goals)
                                .font(.system(size: 9, weight: .medium))
                            Text(goal.title)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Goal: \(goal.title)")
                    }
                }
                .font(.token(Tokens.Typography.caption))
                .foregroundStyle(.ink3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            Button(action: add) {
                Label("Add", systemImage: Icon.plus)
            }
            .buttonStyle(OutlineButtonStyle())
            .accessibilityLabel("Add “\(step.title)” to Tasks")
            .accessibilityIdentifier("step.add")
            Button(action: dismiss) {
                Image(systemName: Icon.close)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.ink2)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Not now")
            .accessibilityIdentifier("step.dismiss")
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .frame(minHeight: minHeight - 4)
        .background {
            RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
                .strokeBorder(Color.line2, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        // The spark stands where the tasks' boxes stand.
        .padding(.leading, wide ? 4 : 8)
        .padding(.trailing, wide ? 4 : 8)
        .padding(.vertical, 3)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.surface)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: add) { Label("Add", systemImage: Icon.plus) }
                .tint(SwipeTint.neutral)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(action: dismiss) { Label("Not now", systemImage: Icon.close) }
                .tint(SwipeTint.neutral)
        }
        .contextMenu {
            Button("Add", systemImage: Icon.plus, action: add)
            Button("Not now", systemImage: Icon.close, action: dismiss)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("step.\(step.title)")
    }

    /// "20 min", or for a day ahead "Tomorrow · 45 min" (a step meant for a day gone by is for today now).
    private var when: String {
        let length = "\(step.minutes) min"
        guard step.day > today else { return length }
        return "\(Dates.relative(step.day, today: today) ?? Dates.dayName(step.day)) · \(length)"
    }
}

/// Under the goals' steps: where they come from, in one quiet line.
struct GoalStepsNote: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "sparkle")
                .font(.system(size: 10))
                .accessibilityHidden(true)
            Text("One step a day for each goal with “Plan with AI” on. Add what fits.")
        }
        .font(.token(Tokens.Typography.caption))
        .foregroundStyle(.ink3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, sizeClass == .regular ? 16 : 20)
        .padding(.trailing, 16)
        .padding(.top, 5)
        .padding(.bottom, 12)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.surface)
    }
}
