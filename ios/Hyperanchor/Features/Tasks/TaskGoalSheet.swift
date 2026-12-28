import SwiftUI

// "A step towards": which goal a task leads to, chosen in a room of its own, as high as what it holds. A task's menu
// (`TaskMenuItems`) opens it from any page through the Router.

/// The task something is being chosen for in a sheet: its goal, its day, or the days it is on.
struct GoalPick: Equatable {
    enum What { case goal, day, run }

    let task: String
    /// Asked for from a day's window over Month (iPad) or from the Roadmap's panel (iPhone), which shows the goals over itself.
    var inWindow = false
    var what = What.goal
}

extension View {
    /// Shows the goals a task can lead to when a menu asks for them (`Router.goalPick`): once on the page, and once in a
    /// day's window, since the page can't show anything over a window it has open.
    func taskGoalSheet(inWindow: Bool = false) -> some View {
        modifier(TaskGoalPresenter(inWindow: inWindow))
    }
}

private struct TaskGoalPresenter: ViewModifier {
    let inWindow: Bool
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { shown }, set: { if !$0, shown { router.goalPick = nil } })) {
                if let pick = router.goalPick {
                    switch pick.what {
                    case .goal: TaskGoalSheet(id: pick.task, rows: goals.active.count + 1)
                    case .day: TaskDaySheet(id: pick.task)
                    case .run: TaskDaysSheet(id: pick.task)
                    }
                }
            }
            .feelsOpening(shown)
    }

    private var shown: Bool { router.goalPick.map { $0.inWindow == inWindow } ?? false }
}

/// The open goals, one to a line, each with its whole name and when it is due; "No goal" first. One tap ties the task and
/// the sheet closes (⌘Z or a shake takes it back). It closes by itself if the task goes meanwhile.
struct TaskGoalSheet: View {
    let id: String

    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(\.dismiss) private var dismiss
    @State private var headHeight: CGFloat = 84
    @State private var listHeight: CGFloat
    /// The task's words, kept while the sheet goes away after its task.
    @State private var title = ""

    /// `rows`: how many lines there will be, so the sheet comes up close to its height from the start.
    init(id: String, rows: Int) {
        self.id = id
        _listHeight = State(initialValue: CGFloat(rows) * TaskGoalRow.least + 16)
    }

    var body: some View {
        let task = store.task(id)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("A step towards"))
                    .type(Tokens.Typography.title2, weight: .semibold)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(task?.title ?? title)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 8)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
            ScrollView {
                VStack(spacing: 0) {
                    TaskGoalRow(title: tr("No goal"), name: "No goal", chosen: task?.goalId == nil) { tie(nil) }
                    ForEach(offered(task)) { goal in
                        TaskGoalRow(title: goal.title, due: due(goal), mark: Icon.goals, chosen: task?.goalId == goal.id) { tie(goal.id) }
                    }
                }
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .fittedSheet(height: headHeight + listHeight)
        .modifier(FormHeight())
        .onChange(of: task?.title, initial: true) { _, now in if let now { title = now } }
        .onChange(of: task == nil, initial: true) { _, gone in if gone { dismiss() } }
        .accessibilityIdentifier("taskGoal")
    }

    /// The open goals, and the task's own whatever became of it.
    private func offered(_ task: TaskItem?) -> [Goal] {
        goals.goals.filter { !$0.reached || $0.id == task?.goalId }
    }

    /// When a goal is due, as its page says it: "Around August"; for an exact day, with the days left: "By April 14, 114
    /// days left". Nil: no deadline.
    private func due(_ goal: Goal) -> String? {
        let due = GoalMath.Due(of: goal)
        guard due.due != nil else { return nil }
        let words = GoalWords.dueLong(due, today: clock.today)
        guard due.kind == .day, let left = GoalFaceModel.big(due: due, today: clock.today) else { return words }
        return "\(words), \(left.number) \(left.words)"
    }

    private func tie(_ goalId: String?) {
        if let undo = store.link(id, to: goalId), router.tab == .roadmap {
            // (There it leaves the road it stood on: that is said, with the way back.)
            let goal = goals.goals.first { $0.id == goalId }
            let words = goal.map { tr("Moved to “{title}”", ["title": TaskStore.quoted($0.title)]) } ?? tr("Taken off the Roadmap")
            TaskActions(store: store, toaster: toaster, today: clock.today).show(.init(message: words, undo: undo))
        }
        Haptics.select()
        dismiss()
    }
}

/// A goal to choose: its ring, its whole name with when it is due under it, and a check at the end of the one chosen.
private struct TaskGoalRow: View {
    static let least: CGFloat = 52

    let title: String
    /// What it is known by in any language ("No goal"); nil: the goal's own title.
    var name: String?
    var due: String?
    /// The goal's ring; for "No goal" an empty one.
    var mark = "circle"
    let chosen: Bool
    let pick: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// How high the name's capitals stand.
    @ScaledMetric(relativeTo: .callout) private var capitals: CGFloat = 11.5

    var body: some View {
        Button(action: pick) {
            // Large text: the ring and the check stand in the middle of the name's first line.
            HStack(alignment: typeSize.isAccessibilitySize ? .firstTextBaseline : .center, spacing: 14) {
                Image(systemName: mark)
                    .font(.icon(20))
                    .foregroundStyle(mark == "circle" ? .ink4 : .ink2)
                    .frame(width: 22)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + capitals / 2 }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .type(Tokens.Typography.callout)
                        .foregroundStyle(.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    if let due {
                        Text(due)
                            .type(Tokens.Typography.footnote)
                            .foregroundStyle(.ink3)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark")
                    .font(.icon(15))
                    .foregroundStyle(.ink)
                    .opacity(chosen ? 1 : 0)
                    // The tap's answer: the check is on its new line at once, not fading in with the row's release.
                    .animation(nil, value: chosen)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + capitals / 2 }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(minHeight: Self.least)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .hoverEffect(.highlight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(due.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("taskGoal.\(name ?? title)")
    }
}

/// iPad: a form sheet no taller than what it holds.
private struct FormHeight: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.presentationSizing(.form.fitted(horizontal: false, vertical: true))
        } else {
            content
        }
    }
}
