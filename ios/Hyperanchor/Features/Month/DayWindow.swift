import SwiftUI

/// iPad: a day of the month opened in place (`DayPopover` on the web) — its name, a line to add a task, its tasks to tick
/// off, and at the foot how much is done and the way into the day itself.
struct DayWindow: View {
    let day: DayKey
    let close: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let tasks = TaskSorting.sorted(store.tasks(on: day), by: .manual)
        let done = tasks.count { $0.done }
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(Dates.long(day))
                    .font(.token(Tokens.Typography.callout, weight: .semibold))
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(action: close) {
                    Image(systemName: Icon.close)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.ink2)
                        .frame(width: 32, height: 32)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Close")
            }
            .padding(.leading, 16)
            .padding(.trailing, 2)
            .frame(minHeight: 48)

            MonthNewTaskLine(day: day, autofocus: tasks.isEmpty)
                .hairline(.top)
                .hairline(.bottom)

            Group {
                if tasks.isEmpty {
                    Text("Nothing planned.")
                        .font(.token(Tokens.Typography.body))
                        .foregroundStyle(.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                } else if tasks.count > 6 {
                    // A long day scrolls inside the window; a short one sizes it.
                    ScrollView {
                        MonthDayTasks(tasks: tasks)
                    }
                    .frame(height: 380)
                } else {
                    MonthDayTasks(tasks: tasks)
                }
            }

            HStack(spacing: 12) {
                Text(tasks.isEmpty ? "No tasks" : "\(done) of \(tasks.count) done")
                    .font(.token(Tokens.Typography.caption))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .contentTransition(.numericText())
                Spacer(minLength: 8)
                Button {
                    close()
                    router.open(day)
                } label: {
                    HStack(spacing: 6) {
                        Text("Open day")
                        Image(systemName: "arrow.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.ink3)
                    }
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .frame(minHeight: 44)
                .accessibilityIdentifier("daysheet.open")
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(minHeight: 52)
            .hairline(.top)
        }
        .frame(width: 340)
        .presentationBackground(.elevated)
        .presentationDetents([.medium, .large])
    }
}

/// The line a new task is written on, above a day's tasks in its window (`NewTaskLine` on the web). Return adds it at
/// the top of the day — a run of them in the order written — and leaves the field ready for the next. Once the words
/// rest, Claude's guess of the task's size shows at the line's end, a tap away from the sizes. (iPhone writes new tasks
/// in the bar at the bottom of the page.)
struct MonthNewTaskLine: View {
    let day: DayKey
    /// An empty day's window starts here, ready to type.
    var autofocus = false

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var title = ""
    /// The task written just before: the next lands after it.
    @State private var after: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            PlusTile()
                .frame(width: 30, height: 22, alignment: .leading)
            TitleField("New task", text: $title) { add() }
                .font(.token(Tokens.Typography.body))
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.return)
                .accessibilityLabel("New task on \(Dates.long(day))")
                .accessibilityIdentifier("daysheet.new")
            SizeGuessChip(guesser: .shared, look: .compact)
                .frame(height: 22)
                .padding(.trailing, -8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .sizeGuesses()
        .onAppear { SizeGuesser.shared.write(title) }
        .onChange(of: title) { _, words in SizeGuesser.shared.write(words) }
        .onDisappear { if !title.isEmpty { SizeGuesser.shared.clear() } }
        .task {
            guard autofocus else { return }
            // After the window has come up.
            try? await Task.sleep(for: .milliseconds(350))
            focused = true
        }
    }

    private func add() {
        let actions = PlannerActions(store: store, toaster: toaster, today: clock.today)
        let guesser = SizeGuesser.shared
        let size = guesser.size
        withAnimation(Motion.choose(Motion.travel, reduceMotion: reduceMotion)) {
            if let task = actions.create(title, on: day, after: after, size: size) {
                after = task.id
                guesser.added(task.title, sized: size != nil) { [store] in store.fillSize(task.id, $0) }
            } else {
                guesser.clear()
            }
        }
        title = ""
        // The field stays ready for the next one.
        Task { focused = true }
    }
}

/// A day's tasks to tick off in its window, each a card as in Day; long titles wrap. Hold one for its menu.
struct MonthDayTasks: View {
    let tasks: [TaskItem]

    var body: some View {
        VStack(spacing: TaskCard.gap) {
            ForEach(tasks) { task in
                MonthTaskRow(task: task)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, TaskCard.margin)
        .padding(.vertical, 10)
    }
}

/// A task of a day in Month, as a card: its box, its title whole, the goal it leads to as a gray word, and its size as a
/// tag at its right end (a tap changes it). Hold it for its menu. A card of the day's window (iPad, where the goal's name
/// opens the goal) or of the list under the numbers (iPhone).
struct MonthTaskRow: View {
    let task: TaskItem
    /// iPhone's list: 16-point titles on 50-point cards, as in Week and Day; the window: 15.
    var large = false

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let actions = PlannerActions(store: store, toaster: toaster, today: clock.today)
        let goal = goals.goal(task.goalId)
        HStack(alignment: .top, spacing: 0) {
            TaskCheckbox(task: task, size: 18) { actions.toggle(task) }
                .padding(-13)
                .frame(width: 30, height: 22, alignment: .leading)
            TaskLine(title: task.title, goal: goal?.title, done: task.done, whole: true,
                     titleStep: large ? Tokens.Typography.callout : Tokens.Typography.body,
                     openGoal: large ? nil : goal.map { goal in { router.openGoal(goal.id) } })
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .padding(.trailing, 8)
                .animation(Motion.out(Tokens.Motion.base), value: task.done)
                .accessibilityElement(children: .combine)
                .accessibilityValue(task.done ? "Done" : "Open")
                .accessibilityActions {
                    menu(actions)
                    if let goal { Button("Open goal") { router.openGoal(goal.id) } }
                }
            SizeButton(task: task, height: 44) { actions.setSize(task, $0) }
                .padding(.vertical, -11)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, large ? 14 : 11)
        .frame(minHeight: large ? 50 : 44)
        .background { TaskCardFace(done: task.done, picked: false, fill: large ? .surface : .elevated) }
        .contentShape(.interaction, Rectangle())
        .cardShape()
        .contextMenu { menu(actions) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.\(task.title)")
    }

    private func menu(_ actions: PlannerActions) -> some View {
        PlannerTaskMenu(task: task, today: clock.today,
                        toggle: { actions.toggle(task) },
                        setSize: { actions.setSize(task, $0) },
                        move: { day in withAnimation(motion) { actions.move(task, to: day) } },
                        goals: goals.goals,
                        link: { actions.link(task, to: $0) },
                        openGoal: { router.openGoal($0) },
                        delete: { withAnimation(motion) { actions.delete(task) } })
    }

    private var motion: Animation { Motion.choose(Motion.in(Tokens.Motion.base), reduceMotion: reduceMotion) }
}
