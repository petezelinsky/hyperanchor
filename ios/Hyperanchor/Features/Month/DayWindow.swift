import SwiftUI

/// iPad: a day of the month opened in place (`DayWindow` on the web) — its name, a line to add a task, its tasks to tick
/// off, and at the foot how much is done and the way into the day itself (a task's words lead there too, to that task).
struct DayWindow: View {
    let day: DayKey
    let close: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Preferences.self) private var prefs
    /// The order it opened with, which stays while it is open: a task just ticked doesn't jump from under the finger.
    @State private var order: [TaskItem.ID]

    /// `tasks`: the day's, as the month shows them: what's left first, then what's done.
    init(day: DayKey, tasks: [TaskItem], close: @escaping () -> Void) {
        self.day = day
        self.close = close
        _order = State(initialValue: tasks.map(\.id))
    }

    var body: some View {
        let tasks = Self.listed(store.tasks(on: day), as: order)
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

            MonthNewTaskLine(day: day, autofocus: tasks.isEmpty, close: close)
                .hairline(.top)
                .hairline(.bottom)

            Group {
                if tasks.isEmpty {
                    // (a day not read yet isn't called empty)
                    Text(store.knows(day...day) ? "Nothing planned." : store.trouble == .offline ? DayEntry.offline : " ")
                        .font(.token(Tokens.Typography.body))
                        .foregroundStyle(.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                } else if tasks.count > 8 {
                    // A long day scrolls inside the window; a short one sizes it.
                    ScrollView { list(tasks) }
                        .frame(height: 360)
                } else {
                    list(tasks)
                }
            }

            HStack(spacing: 12) {
                if !tasks.isEmpty {
                    Text("\(tasks.count { $0.done }) of \(tasks.count) done")
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .contentTransition(.numericText())
                }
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

    private func list(_ tasks: [TaskItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(tasks) { task in
                MonthTaskRow(task: task) { open(task) }
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
    }

    /// The day's own page, with the task picked (where its words can be written).
    private func open(_ task: TaskItem) {
        close()
        if task.done { prefs.completedExpanded = true }
        router.open(task)
    }

    /// The day's tasks as the window lists them: in the order it opened with, those added meanwhile first.
    static func listed(_ tasks: [TaskItem], as order: [TaskItem.ID]) -> [TaskItem] {
        let own = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        let known = Set(order)
        return TaskSorting.inOrder(tasks.filter { !known.contains($0.id) }) + order.compactMap { own[$0] }
    }
}

/// The line a new task is written on, above a day's tasks in its window. Return adds it at the top of the day — a run of
/// them in the order written — and leaves the field ready for the next. What is typed and not yet entered is added as
/// the window closes; Esc drops it. (iPhone writes new tasks in the bar at the bottom of the page.)
struct MonthNewTaskLine: View {
    let day: DayKey
    /// An empty day's window starts here, ready to type.
    var autofocus = false
    /// Closes the window.
    let close: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(TodayClock.self) private var clock

    @State private var title = ""
    /// The task written just before: the next lands after it.
    @State private var after: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            MarkTile(Icon.plus)
                .frame(width: 30, alignment: .leading)
            LineField(text: $title, prompt: "New task", style: .subheadline, most: TaskItem.titleMax, returnKey: .next,
                      spoken: "New task on \(Dates.long(day))", identifier: "daysheet.new", onReturn: add) {
                title = ""
                close()
            }
            .focused($focused)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .task {
            guard autofocus else { return }
            // After the window has come up.
            try? await Task.sleep(for: .milliseconds(350))
            focused = true
        }
        .onDisappear(perform: add)
    }

    private func add() {
        let words = title
        title = ""
        let actions = PlannerActions(store: store, toaster: toaster, today: clock.today)
        animated(TaskActions.motion(Motion.travel)) {
            if let task = actions.create(words, on: day, after: after) { after = task.id }
        }
    }
}

/// A task of a day in its window: its box and its title, whole (no card, no size). A tap on its words opens the day with it
/// picked; hold it for its menu (the same as in Week).
struct MonthTaskRow: View {
    let task: TaskItem
    let open: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    /// The box is centred on the title's first line, however large the text.
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            TaskCheckbox(task: task, size: 18) { actions.toggle(task) }
                .padding(-13)
                .frame(width: 30, height: line, alignment: .leading)
                .padding(.vertical, 9)
            Button(action: open) {
                Text(task.title)
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(task.done ? .ink3 : .ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(Motion.out(Tokens.Motion.base), value: task.done)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityValue(task.done ? "Done" : "Open")
            .accessibilityHint("Opens the day")
            .accessibilityActions { menu.spoken }
        }
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
        .contextMenu { menu }
        .accessibilityElement(children: .contain)
    }

    private var actions: PlannerActions { PlannerActions(store: store, toaster: toaster, today: clock.today) }

    private var menu: TaskMenuItems {
        // Its words are written where it stands whole: on its day's own page.
        TaskMenuItems(task: task, today: clock.today, router: router, goals: goals,
                      toggle: { actions.toggle(task) },
                      edit: {
                          open()
                          router.editRequest = TaskRequest(id: task.id)
                      },
                      writePart: {
                          open()
                          router.writingPart = task.id
                      },
                      setSize: { actions.setSize(task, $0) },
                      move: { day in animated(motion) { actions.move(task, to: day) } },
                      delete: { animated(motion) { actions.delete(task) } },
                      inWindow: true)
    }

    private var motion: Animation { TaskActions.motion(Motion.in(Tokens.Motion.base)) }
}
