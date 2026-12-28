import SwiftUI

// "Suggested" (the web's `Suggested`): what the day could also hold. They aren't tasks yet, so their cards are only dashed.

/// One line of the group: a step the AI wrote for a goal, or something the person keeps doing. On the first visit, something to
/// begin with.
enum DayOffer: Identifiable {
    case step(GoalStep)
    case habit(Habit)
    case start(FirstSteps.Start)

    var id: String {
        switch self {
        case .step(let step): step.id
        case .habit(let habit): "habit:\(habit.key)"
        case .start(let start): start.id
        }
    }

    var title: String {
        switch self {
        case .step(let step): step.title
        case .habit(let habit): habit.title
        case .start(let start): start.title
        }
    }

    var goalId: String? {
        switch self {
        case .step(let step): step.goalId
        case .habit(let habit): habit.goalId
        case .start: nil
        }
    }
}

/// A line of the group: a card like a task's, its edge and its box still dashed, the goal it leads to under it; "+" at its end
/// takes it. (Not now: swipe it away, or the long press.)
struct DayOfferRow: View {
    let offer: DayOffer
    let goal: Goal?
    let add: () -> Void
    let pass: () -> Void

    @Environment(Router.self) private var router
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        Button(action: add) {
            HStack(spacing: 0) {
                DashedBox(size: TaskCard.box)
                    .frame(width: TaskCard.column, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(offer.title)
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink2)
                    if let goal {
                        Text(goal.title)
                            .font(.token(Tokens.Typography.footnote))
                            .foregroundStyle(.ink3)
                    }
                }
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                // (in the middle of the column the tasks' sizes stand in)
                TakeSign()
                    .frame(width: 56)
            }
            .padding(.leading, 12)
            .padding(.vertical, 6)
            .frame(minHeight: (narrow ? TaskCard.line : 48) * scale)
            .background {
                RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
                    .fill(.surface)
                    .strokeBorder(.ink4, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(tr("Add “{title}” to Tasks", ["title": offer.title]))
        .accessibilityIdentifier("offer.add")
        .accessibilityAction(named: tr("Not now"), pass)
        .contextMenu {
            Button(tr("Add"), systemImage: Icon.plus, action: add)
            if let goal { Button(tr("Open goal"), systemImage: Icon.goals) { router.openGoal(goal.id) } }
            Button(tr("Not now"), systemImage: Icon.close, action: pass)
        }
        .cardShape()
        .cardRow(wide: !narrow)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: add) { Label(tr("Add"), systemImage: Icon.plus) }
                .tint(SwipeTint.neutral)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: pass) { Label(tr("Not now"), systemImage: Icon.close) }
                .tint(SwipeTint.neutral)
        }
    }
}

extension TaskActions {
    /// What a day is offered becomes tasks of that day, at its top, in the order offered: the goals' steps (each taken
    /// up; on today's page its goal then rests until tomorrow) and the things the person keeps doing. The lines go and
    /// the tasks come in one motion; one Undo takes them all back, and they are on offer again.
    func add(_ offers: [DayOffer], to day: DayKey, goals: GoalStore, habits: HabitStore) {
        guard !offers.isEmpty else { return }
        let made = animated(Self.motion(Motion.settle)) {
            var last: String?
            return offers.map { offer in
                let task: TaskItem
                switch offer {
                case .step(let step):
                    task = store.createAtTop(title: step.title, date: day, after: last, goalId: step.goalId, size: TaskSize(minutes: step.minutes),
                                             sizeBy: .ai, stepId: step.id)
                    goals.take(step)
                    Self.rest(step, on: day, today: today, habits, true)
                    habits.took(step, as: task.id, on: day)
                case .habit(let habit):
                    task = store.createAtTop(title: habit.title, date: day, after: last, goalId: habit.goalId)
                    habits.took(habit: habit, as: task.id, on: day)
                case .start(let start):
                    // (It stays where it stands.)
                    task = store.create(id: start.id, title: start.title, date: day, position: start.place, size: start.size, sizeBy: .ai)
                    FirstSteps.shared.leave(start)
                }
                last = task.id
                return (id: task.id, offer: offer)
            }
        }
        let n = made.count
        var done = trn(n, "Task removed", "{n} tasks removed")
        if n == 1, case .step = offers[0] { done = tr("Step taken back") }
        let undo = store.remember(done) { [weak store, today] in
            guard let store else { return false }
            let left = made.filter { store.tasks[$0.id] != nil }
            for (id, offer) in left {
                if case .step(let step) = offer {
                    store.removeStep(id)
                    goals.giveBack(step)
                    Self.rest(step, on: day, today: today, habits, false)
                } else {
                    store.remove(id)
                    if case .start(let start) = offer { FirstSteps.shared.bring(start) }
                }
            }
            return !left.isEmpty
        }
        Haptics.add()
        // (Something to begin with is a task where it stood: that is seen.)
        if case .start = offers[0] { return }
        let said = n > 1 ? trn(n, "Added {n} task", "Added {n} tasks")
            : day == today ? tr("Added to today") : tr("Added for {day}", ["day": TaskStore.dayLabel(day, today: today)])
        show(TaskStore.Notice(message: said, undo: undo))
    }

    /// "Not now": the line goes, with Undo. A step's goal rests until tomorrow (on today's page); a habit isn't offered
    /// for that day again.
    func pass(_ offer: DayOffer, on day: DayKey, goals: GoalStore, habits: HabitStore) {
        animated(Self.motion(Motion.settle)) {
            switch offer {
            case .step(let step):
                goals.dismiss(step)
                Self.rest(step, on: day, today: today, habits, true)
                habits.waved(step, on: day, true)
            case .habit(let habit):
                habits.pass(habit, on: day, true)
            case .start(let start):
                FirstSteps.shared.leave(start)
            }
        }
        let undo = store.remember(tr("Suggestion brought back")) { [today] in
            switch offer {
            case .step(let step):
                goals.offer(step)
                Self.rest(step, on: day, today: today, habits, false)
                habits.waved(step, on: day, false)
            case .habit(let habit):
                habits.pass(habit, on: day, false)
            case .start(let start):
                FirstSteps.shared.bring(start)
            }
            return true
        }
        show(TaskStore.Notice(message: tr("Suggestion dismissed"), undo: undo))
    }

    /// Only what is done on today's page rests a goal: a day ahead offers its own steps, whatever today did.
    /// Static: the store keeps the undo steps that call it, and through `self` they would keep the store.
    private static func rest(_ step: GoalStep, on day: DayKey, today: DayKey, _ habits: HabitStore, _ on: Bool) {
        if day == today { habits.rest(step.goalId, today: today, on) }
    }
}
