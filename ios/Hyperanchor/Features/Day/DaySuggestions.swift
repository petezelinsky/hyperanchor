import SwiftUI

// "Suggested for today" (the web's `Suggested`): what the day could also hold, one group between its tasks and the earlier
// days'. They aren't tasks yet, so they lie in one dashed outline rather than in cards of their own.

/// One line of the group: a step the AI wrote for a goal, or something the person keeps doing.
enum DayOffer: Identifiable {
    case step(GoalStep)
    case habit(Habit)

    var id: String {
        switch self {
        case .step(let step): step.id
        case .habit(let habit): "habit:\(habit.key)"
        }
    }

    var title: String {
        switch self {
        case .step(let step): step.title
        case .habit(let habit): habit.title
        }
    }

    var goalId: String? {
        switch self {
        case .step(let step): step.goalId
        case .habit(let habit): habit.goalId
        }
    }
}

/// A line of the group: a "+" where a task's circle stands, its words, the ring of the goal it leads to, and a "×" at the
/// end. The whole line adds it to the day; the ring opens the goal; × is "Not now". The two round signs are one button.
/// Swipe right to add, left for not now.
struct DayOfferRow: View {
    let offer: DayOffer
    let goal: Goal?
    let place: GroupOutline.Place
    let add: () -> Void
    let pass: () -> Void

    @Environment(Router.self) private var router
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    /// The signs center on the first line of the words, as a task's do.
    private var firstLine: CGFloat { max(44, (narrow ? 48 : 44) * scale) }
    /// How high the ring and × answer: beside the words the whole first line, under them no more than a finger needs.
    private var end: CGFloat { typeSize.isAccessibilitySize ? 44 : firstLine }

    var body: some View {
        // Large text: the words get the width, the ring and × a line under them.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            line
            HStack(spacing: 0) {
                if let goal { ring(goal) }
                cross
            }
        }
        .padding(.bottom, typeSize.isAccessibilitySize ? 8 : 0)
        // × stands in the column of the tasks' sizes on iPhone, of their "…" on iPad.
        .padding(.trailing, narrow ? 6 : 0)
        .background {
            GroupOutline(place: place)
                .fill(.line2)
                .id(place)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
        .cardRow(wide: !narrow, top: place.first ? TaskCard.gap / 2 : 0, bottom: place.last ? 12 : 0)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: add) { Label("Add", systemImage: Icon.plus) }
                .tint(SwipeTint.neutral)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: pass) { Label("Not now", systemImage: Icon.close) }
                .tint(SwipeTint.neutral)
        }
    }

    private var line: some View {
        Button(action: add) {
            HStack(alignment: .top, spacing: 0) {
                RoundSign(Icon.plus)
                    .frame(width: 42, height: firstLine)
                Text(offer.title)
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink2)
                    .multilineTextAlignment(.leading)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    // The first line of two stays level with the signs, as in a task's row.
                    .padding(.vertical, (narrow ? 13 : 11) * scale)
                    .frame(maxWidth: .infinity, minHeight: firstLine, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RoundSignButtonStyle())
        .accessibilityLabel("Add “\(offer.title)” to Tasks")
        .accessibilityIdentifier("offer.add")
        .accessibilityActions {
            Button("Not now", action: pass)
            if let goal { Button("Open goal") { router.openGoal(goal.id) } }
        }
    }

    private func ring(_ goal: Goal) -> some View {
        Button {
            router.openGoal(goal.id)
        } label: {
            Image(systemName: Icon.goals)
                .font(.icon(13))
                .foregroundStyle(.ink3)
                .frame(width: 44, height: end)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Goal: \(goal.title)")
        .accessibilityIdentifier("offer.goal")
    }

    private var cross: some View {
        Button(action: pass) {
            RoundSign(Icon.close)
                .frame(width: 44, height: end)
                .contentShape(Rectangle())
        }
        .buttonStyle(RoundSignButtonStyle())
        .accessibilityLabel("Not now")
        .accessibilityValue(offer.title)
        .accessibilityIdentifier("offer.pass")
    }
}

/// One line's part of the dashed outline around the group: the lines are rows of their own (each swipes by itself), and
/// their parts meet in one outline. The dashes are fitted to each part, half a dash at either end, so they join whole.
struct GroupOutline: Shape {
    struct Place: Hashable {
        let first: Bool
        let last: Bool
    }

    let place: Place

    func path(in rect: CGRect) -> Path {
        // The line lies inside the edge, as a card's does.
        let r = TaskCard.radius - 0.5
        let left = rect.minX + 0.5, right = rect.maxX - 0.5
        let top = place.first ? rect.minY + 0.5 : rect.minY, bottom = place.last ? rect.maxY - 0.5 : rect.maxY
        let width = right - left, height = bottom - top
        guard width > 2 * r, height > 2 * r else { return Path() }
        let corner = CGFloat.pi * r / 2
        // An end of the group: up one side, across and down the other.
        let bend = 2 * corner + width - 2 * r

        var path = Path()
        switch (place.first, place.last) {
        case (true, true):
            let whole = Path(roundedRect: CGRect(x: left, y: top, width: width, height: height), cornerRadius: r)
            path.addPath(dashed(whole, length: 2 * bend + 2 * (height - 2 * r)))
        case (true, false):
            path.addPath(dashed(cap(left: left, right: right, from: bottom, to: top, r: r), length: bend + 2 * (height - r)))
        case (false, true):
            path.addPath(dashed(cap(left: left, right: right, from: top, to: bottom, r: r), length: bend + 2 * (height - r)))
        case (false, false):
            for x in [left, right] {
                let side = Path { $0.move(to: CGPoint(x: x, y: top)); $0.addLine(to: CGPoint(x: x, y: bottom)) }
                path.addPath(dashed(side, length: height))
            }
        }
        return path
    }

    private func cap(left: CGFloat, right: CGFloat, from open: CGFloat, to closed: CGFloat, r: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: left, y: open))
            p.addArc(tangent1End: CGPoint(x: left, y: closed), tangent2End: CGPoint(x: right, y: closed), radius: r)
            p.addArc(tangent1End: CGPoint(x: right, y: closed), tangent2End: CGPoint(x: right, y: open), radius: r)
            p.addLine(to: CGPoint(x: right, y: open))
        }
    }

    private func dashed(_ path: Path, length: CGFloat) -> Path {
        let step = length / max(1, (length / 7).rounded())
        let dash = step * 4 / 7
        return path.strokedPath(StrokeStyle(lineWidth: 1, dash: [dash, step - dash], dashPhase: dash / 2))
    }
}

extension TaskActions {
    /// What a day is offered becomes tasks of that day, at its top, in the order offered: the goals' steps (each taken
    /// up; on today's page its goal then rests until tomorrow) and the things the person keeps doing. The lines go and
    /// the tasks come in one motion; one Undo takes them all back, and they are on offer again.
    func add(_ offers: [DayOffer], to day: DayKey, goals: GoalStore, habits: HabitStore) {
        guard !offers.isEmpty else { return }
        let made = withAnimation(Self.motion(Motion.settle)) {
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
                }
                last = task.id
                return (id: task.id, offer: offer)
            }
        }
        let n = made.count
        var done = n == 1 ? "Task removed" : "\(n) tasks removed"
        if n == 1, case .step = offers[0] { done = "Step taken back" }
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
                }
            }
            return !left.isEmpty
        }
        Haptics.add()
        let said = n > 1 ? "Added \(n) tasks" : day == today ? "Added to today" : "Added for \(TaskStore.dayLabel(day, today: today))"
        show(TaskStore.Notice(message: said, undo: undo))
    }

    /// "Not now": the line goes, with Undo. A step's goal rests until tomorrow (on today's page); a habit isn't offered
    /// for that day again.
    func pass(_ offer: DayOffer, on day: DayKey, goals: GoalStore, habits: HabitStore) {
        withAnimation(Self.motion(Motion.settle)) {
            switch offer {
            case .step(let step):
                goals.dismiss(step)
                Self.rest(step, on: day, today: today, habits, true)
                habits.waved(step, on: day, true)
            case .habit(let habit):
                habits.pass(habit, on: day, true)
            }
        }
        let undo = store.remember("Suggestion brought back") { [today] in
            switch offer {
            case .step(let step):
                goals.offer(step)
                Self.rest(step, on: day, today: today, habits, false)
                habits.waved(step, on: day, false)
            case .habit(let habit):
                habits.pass(habit, on: day, false)
            }
            return true
        }
        show(TaskStore.Notice(message: "Suggestion dismissed", undo: undo))
    }

    /// Only what is done on today's page rests a goal: a day ahead offers its own steps, whatever today did.
    /// Static: the store keeps the undo steps that call it, and through `self` they would keep the store.
    private static func rest(_ step: GoalStep, on day: DayKey, today: DayKey, _ habits: HabitStore, _ on: Bool) {
        if day == today { habits.rest(step.goalId, today: today, on) }
    }
}
