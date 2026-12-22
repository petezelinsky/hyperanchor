import SwiftUI

/// iPad: a day of the month opened in place (`DayPopover` on the web) — its name, a line to add a task, its tasks to tick
/// off, and at the foot how much is done and the way into the day itself.
struct DayWindow: View {
    let day: DayKey
    let close: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let tasks = TaskSorting.inOrder(store.tasks(on: day))
        let done = tasks.count { $0.done }
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(Dates.long(day))
                    .font(.token(Tokens.Typography.callout, weight: .semibold))
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                SheetCloseButton(action: close)
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .padding(.top, 8)
            .frame(minHeight: 56)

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
                } else if tasks.count > 8 {
                    // A long day scrolls inside the window; a short one sizes it.
                    ScrollView {
                        MonthDayTasks(tasks: tasks).padding(.vertical, 4)
                    }
                    .frame(height: 360)
                } else {
                    MonthDayTasks(tasks: tasks).padding(.vertical, 4)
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
                            .font(.icon(11))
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
        .taskGoalSheet(inWindow: true)
        .sheetSurface(.elevated)
        .presentationDetents([.medium, .large])
    }
}

/// The line a new task is written on, above a day's tasks in its window (`NewTaskLine` on the web). Return adds it at
/// the top of the day — a run of them in the order written — and leaves the field ready for the next. (iPhone writes
/// new tasks in the bar at the bottom of the page.)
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .task {
            guard autofocus else { return }
            // After the window has come up.
            try? await Task.sleep(for: .milliseconds(350))
            focused = true
        }
    }

    private func add() {
        let actions = PlannerActions(store: store, toaster: toaster, today: clock.today)
        withAnimation(Motion.choose(Motion.travel, reduceMotion: reduceMotion)) {
            if let task = actions.create(title, on: day, after: after) { after = task.id }
        }
        title = ""
        // The field stays ready for the next one.
        Task { focused = true }
    }
}

/// A day's tasks to tick off in its window, each on its own line; long titles wrap. Hold one for its menu.
struct MonthDayTasks: View {
    let tasks: [TaskItem]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(tasks) { task in
                MonthTaskRow(task: task)
                    .transition(.opacity)
            }
        }
    }
}

/// A task of a day in Month: its box and its title, whole (as the web's Month: no card, no size). Hold it for its menu
/// (the same as in Week). A line of the day's window (iPad) or of the list under the numbers (iPhone).
struct MonthTaskRow: View {
    let task: TaskItem
    /// iPhone's list: 16-point titles on 50-point lines, as in Week and Day; the window: 15.
    var large = false

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The box is centred on the title's first line, however large the text.
    @ScaledMetric(relativeTo: .callout) private var line: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TaskCheckbox(task: task, size: 18) { actions.toggle(task) }
                .padding(-13)
                .frame(height: line)
            Text(task.title)
                .font(.token(large ? Tokens.Typography.callout : Tokens.Typography.body))
                .foregroundStyle(task.done ? .ink3 : .ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(Motion.out(Tokens.Motion.base), value: task.done)
                .accessibilityActions { menu.spoken }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, large ? 14 : 9)
        .frame(minHeight: large ? 50 : nil)
        .contentShape(Rectangle())
        .contextMenu { menu }
        .accessibilityElement(children: .contain)
    }

    private var actions: PlannerActions { PlannerActions(store: store, toaster: toaster, today: clock.today) }

    private var menu: TaskMenuItems {
        TaskMenuItems(task: task, today: clock.today, router: router, goals: goals,
                      toggle: { actions.toggle(task) },
                      setSize: { actions.setSize(task, $0) },
                      move: { day in withAnimation(motion) { actions.move(task, to: day) } },
                      delete: { withAnimation(motion) { actions.delete(task) } },
                      // The window's lines are the small ones.
                      inWindow: !large)
    }

    private var motion: Animation { Motion.choose(Motion.in(Tokens.Motion.base), reduceMotion: reduceMotion) }
}
