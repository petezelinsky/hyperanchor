import SwiftUI

// "From your goals" (the web's `FromGoals`): the steps the AI wrote for the goals with "Plan with AI" on, between the
// day's tasks and the earlier days'. They aren't tasks yet, so they are dashed outlines rather than cards: each with its
// words, when it's meant for and how long it takes, its goal, "Add" and "Not now".

/// A step a goal suggests. Add makes it a task on its day (today, for a day gone by); × waves it away. iPhone: swipe
/// right to add, left for not now. Hold it for the same, and the way to its goal (on iPad its goal's name leads there).
struct DayStepRow: View {
    let step: GoalStep
    let goal: Goal?
    let today: DayKey
    let add: () -> Void
    let dismiss: () -> Void

    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .callout) private var scale: CGFloat = 1

    var body: some View {
        let wide = sizeClass == .regular
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    words.padding(.leading, 30)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        buttons
                    }
                }
            } else {
                HStack(spacing: 0) {
                    // Where a task's box would be: the step's words start where the tasks' do.
                    Color.clear.frame(width: 30, height: 1)
                    words
                    buttons
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: (wide ? 48 : 50) * scale)
        .background {
            RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
                .strokeBorder(.line2, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .accessibilityHidden(true)
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous))
        .cardRow(wide: wide)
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

    private var words: some View {
        let wide = sizeClass == .regular
        return VStack(alignment: .leading, spacing: 1) {
            Text(step.title)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink2)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
            HStack(spacing: 0) {
                Text(DayEntry.when(step, today: today))
                    .fixedSize()
                if let goal {
                    Text(verbatim: " · ")
                    if wide {
                        Text(goal.title)
                            .lineLimit(1)
                            .contentShape(Rectangle().inset(by: -8))
                            .onTapGesture { router.openGoal(goal.id) }
                            .hoverEffect(.highlight)
                            .accessibilityAddTraits(.isLink)
                    } else {
                        Text(goal.title).lineLimit(1)
                    }
                }
            }
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
        }
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            Button("Add", action: add)
            Button("Not now", action: dismiss)
            if let goal { Button("Open goal") { router.openGoal(goal.id) } }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: add) {
            Text("Add")
        }
        .buttonStyle(StepAddStyle())
        .accessibilityLabel("Add “\(step.title)” to Tasks")
        .accessibilityIdentifier("step.add")
        Button(action: dismiss) {
            Image(systemName: Icon.close)
                .font(.system(size: 12, weight: .medium))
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

/// "Add" on a step: the web's small plain button (the page's color, a hairline ring), answering in 44 points.
private struct StepAddStyle: ButtonStyle {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minHeight: sizeClass == .regular ? 28 : 32)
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
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Text("Suggested for goals with “Plan with AI” on. Add what fits your day.")
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, sizeClass == .regular ? 12 : 24)
            .padding(.trailing, 16)
            .padding(.top, 8 - TaskCard.gap / 2)
            .padding(.bottom, 12)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
