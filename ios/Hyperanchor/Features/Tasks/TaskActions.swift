import SwiftUI
import UIKit

/// What every view can do with a task: the store's actions, each one undoable, with the web's messages and Undo.
/// Lists answer with the web's motion: a deleted row folds away, tasks brought along travel to their place, a nudged
/// task's neighbours make room, and Undo opens things up again (a short fade with Reduce Motion).
@MainActor
struct TaskActions {
    let store: TaskStore
    let toaster: Toaster
    let today: DayKey

    var tomorrow: DayKey { today.adding(days: 1) }
    /// The first day of next week (`startOfWeek(today) + 7` on the web).
    var nextWeek: DayKey { today.startOfWeek.adding(days: 7) }

    /// Ticks a task or opens it again. As on the web there's no toast: ⌘Z takes it back.
    func toggle(_ task: TaskItem) {
        store.toggle(task.id)
    }

    /// To another day: "Moved to tomorrow", with Undo.
    func move(_ task: TaskItem, to date: DayKey) {
        let notice = withAnimation(Self.motion(Motion.settle)) { store.moveTo(task.id, date, today: today) }
        show(notice)
    }

    /// "Deleted “Call Mom”", with Undo; the row folds away.
    func delete(_ task: TaskItem) {
        guard let notice = withAnimation(Self.motion(Motion.in(Tokens.Motion.base)), { store.delete(task.id) }) else { return }
        Haptics.remove()
        show(notice)
    }

    /// Tasks left open on earlier days, to today: "Moved 4 tasks to today", with Undo.
    func moveToToday(_ tasks: [TaskItem]) {
        let notice = withAnimation(Self.motion(Motion.travel)) { store.moveAllToToday(tasks.map(\.id), today: today) }
        show(notice)
    }

    /// One place up (-1) or down (+1) its day, in the person's own order. As on the web there's no toast: ⌘Z takes it
    /// back.
    func nudge(_ task: TaskItem, by direction: Int) {
        withAnimation(Self.motion(Motion.settle)) { store.nudge(task.id, by: direction) }
    }

    /// A task dragged to `index` among `date`'s open tasks (the list has already moved it there).
    func place(_ task: TaskItem, on date: DayKey, at index: Int) {
        show(store.place(task.id, on: date, at: index, today: today))
    }

    /// A size picked from the tag or the menu, felt lightly. As on the web there's no toast: ⌘Z (or a shake) takes it
    /// back.
    func setSize(_ task: TaskItem, _ size: TaskSize) {
        guard task.size != size else { return }
        store.setSize(task.id, size)
        Haptics.select()
    }

    /// A step a goal suggests becomes a task at the top of its day (today, for a day gone by): "Added to today", with
    /// Undo, which takes the task back and offers the step again.
    /// `rest`: the goal rests until tomorrow (true), or wakes again with Undo (false).
    func takeStep(_ step: GoalStep, goals: GoalStore, rest: @escaping @MainActor (Bool) -> Void = { _ in }) {
        let notice = withAnimation(Self.motion(Motion.travel)) {
            let notice = store.takeStep(step, today: today) {
                goals.giveBack(step)
                rest(false)
            }
            goals.take(step)
            rest(true)
            return notice
        }
        Haptics.add()
        show(notice)
    }

    /// "Not now": the step goes — "Step dismissed", with Undo, which brings it back.
    func dismissStep(_ step: GoalStep, goals: GoalStore, rest: @escaping @MainActor (Bool) -> Void = { _ in }) {
        withAnimation(Self.motion(Motion.in(Tokens.Motion.base))) {
            goals.dismiss(step)
            rest(true)
        }
        let undo = store.remember("Step brought back") {
            goals.offer(step)
            rest(false)
            return true
        }
        show(TaskStore.Notice(message: "Step dismissed", undo: undo))
    }

    /// The toast for an action, its Undo opening things up again where they were.
    private func show(_ notice: TaskStore.Notice?) {
        guard let notice else { return }
        guard let step = notice.undo else { return toaster.show(notice.message) }
        toaster.show(notice.message, action: "Undo") { [store] in
            withAnimation(Self.motion(Motion.settle)) { _ = store.undo(step) }
        }
    }

    /// `animation`, or the short fade when the person asked for less motion.
    static func motion(_ animation: Animation) -> Animation {
        Motion.choose(animation, reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }
}

/// A task's menu, the same wherever a task has one (the long press, and "…" on iPad). From the top: the day it goes to,
/// what is done with it, its size and its goal with what is chosen under them, and Delete apart. Its order in the day is
/// for dragging (VoiceOver and the keyboard have Move up and Move down); the goals open in a room of their own
/// (`TaskGoalSheet`).
struct TaskMenuItems: View {
    let task: TaskItem
    let today: DayKey
    let router: Router
    let goals: GoalStore
    let toggle: () -> Void
    var edit: (() -> Void)?
    /// "Split into parts" (or "Add a part"): the line for its next part opens inside the task. Nil: not offered.
    var writePart: (() -> Void)?
    let setSize: (TaskSize) -> Void
    let move: (DayKey) -> Void
    let delete: () -> Void
    /// The task is in a day's window over Month (iPad).
    var inWindow = false

    var body: some View {
        ControlGroup {
            Button("Today", systemImage: "sun.max") { move(today) }
                .disabled(task.date == today)
            Button("Tomorrow", systemImage: "arrow.right") { move(tomorrow) }
                .disabled(task.date == tomorrow)
            Button("Next week", systemImage: "calendar") { move(nextWeek) }
                .disabled(task.date == nextWeek)
        }
        Section {
            Button(task.done ? "Mark as open" : "Mark as done", systemImage: task.done ? "circle" : "checkmark.circle", action: toggle)
            if let edit {
                Button("Edit", systemImage: "pencil", action: edit)
            }
            // By hand any open task can be split: the line for its first part (or the next one) opens inside it.
            if let writePart, !task.done {
                Button(partWords, systemImage: "list.bullet.indent", action: writePart)
                    .disabled(!roomForParts)
            }
        }
        Section {
            SizeMenu(task: task, pick: setSize)
            if offersGoals {
                Button(action: pickGoal) {
                    Label("Goal", systemImage: Icon.goals)
                    if let goal { Text(goal.title) }
                }
            }
        }
        Section {
            Button(role: .destructive, action: delete) { DestructiveMenuLabel("Delete", systemImage: "trash") }
        }
    }

    /// The same for VoiceOver's actions on the task itself, each said in full, with the way to its goal.
    @ViewBuilder
    var spoken: some View {
        Button(task.done ? "Mark as open" : "Mark as done", action: toggle)
        if let edit { Button("Edit", action: edit) }
        if let writePart, !task.done, roomForParts { Button(partWords, action: writePart) }
        if task.date != today { Button("Move to today") { move(today) } }
        if task.date != tomorrow { Button("Move to tomorrow") { move(tomorrow) } }
        if task.date != nextWeek, nextWeek != tomorrow { Button("Move to next week") { move(nextWeek) } }
        if offersGoals { Button("Choose a goal", action: pickGoal) }
        if let goal { Button("Open goal") { router.openGoal(goal.id) } }
        Button("Delete", action: delete)
    }

    private var tomorrow: DayKey { today.adding(days: 1) }
    private var nextWeek: DayKey { today.startOfWeek.adding(days: 7) }
    private var goal: Goal? { goals.goal(task.goalId) }
    /// There is a goal to choose, or one to let go.
    private var offersGoals: Bool { goal != nil || !goals.active.isEmpty }
    private var partWords: String { task.parts == nil ? "Split into parts" : "Add a part" }
    private var roomForParts: Bool { (task.parts?.count ?? 0) < Parts.most }

    private func pickGoal() { router.goalPick = GoalPick(task: task.id, inWindow: inWindow) }
}

/// The same menu on a task left open on an earlier day, as far as it applies: its words and parts aren't changed there.
struct EarlierTaskMenu: ViewModifier {
    let task: TaskItem
    let today: DayKey
    let toggle: () -> Void
    let delete: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals

    func body(content: Content) -> some View {
        let actions = TaskActions(store: store, toaster: toaster, today: today)
        content.contextMenu {
            TaskMenuItems(task: task, today: today, router: router, goals: goals, toggle: toggle,
                          setSize: { actions.setSize(task, $0) },
                          move: { actions.move(task, to: $0) },
                          delete: delete)
        }
    }
}

/// Which text field has the keyboard.
enum TaskField: Hashable {
    case title(String)
    case notes(String)
    case newTitle
    case newNotes
}

/// The new task being written, at the top of its day (the web's composer, raised as a card): an empty box, "New task",
/// "Notes" under it, and — as the words rest — Claude's guess of its size at the end of the line, a tap away from the six
/// sizes. Return adds the task there and keeps the row open for the next one, which fades in; Esc lets it go.
struct ComposerRow: View {
    @Binding var title: String
    @Binding var notes: String
    var focus: FocusState<TaskField?>.Binding
    let submit: () -> Void
    /// Changes each time the row starts afresh: the field fades in.
    var run = 0
    var cancel: (() -> Void)?

    @Environment(\.narrowWindow) private var narrow
    /// The first line as high as a task's on iPad (the web's 48 from md up).
    @ScaledMetric(relativeTo: .callout) private var firstLine: CGFloat = 48
    @ScaledMetric(relativeTo: .callout) private var padding: CGFloat = 13
    @State private var shown = 1.0

    init(title: Binding<String>, notes: Binding<String>, focus: FocusState<TaskField?>.Binding, run: Int = 0,
         cancel: (() -> Void)? = nil, submit: @escaping () -> Void) {
        _title = title
        _notes = notes
        self.focus = focus
        self.run = run
        self.cancel = cancel
        self.submit = submit
    }

    var body: some View {
        let card = RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
        HStack(alignment: .top, spacing: 0) {
            CheckCircle(checked: false, size: 18)
                .frame(width: 30, height: firstLine, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                TextField("New task", text: $title, prompt: Text("New task").foregroundStyle(.ink3))
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink)
                    .focused(focus, equals: .newTitle)
                    .submitLabel(.next)
                    .onSubmit(submit)
                    .onKeyPress(.escape) { escape() }
                    .accessibilityLabel("New task title")
                    .accessibilityIdentifier("composer.title")
                TextField("Notes", text: $notes, prompt: Text("Notes").foregroundStyle(.ink3))
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(.ink2)
                    .focused(focus, equals: .newNotes)
                    .submitLabel(.next)
                    .onSubmit(submit)
                    .onKeyPress(.escape) { escape() }
                    .accessibilityLabel("New task notes")
                    .accessibilityIdentifier("composer.notes")
            }
            .padding(.vertical, padding - 1)
            .padding(.trailing, 8)
            SizeGuessChip(guesser: .shared, look: .full)
                .frame(height: firstLine)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(minHeight: firstLine)
        .background {
            card.fill(.surface)
                .elevation(Self.raised, in: card)
                .overlay { card.strokeBorder(.ink4, lineWidth: 1) }
        }
        .opacity(shown)
        .onChange(of: run) { _, _ in
            // The field that was here just became a task; a new one appears in its place.
            shown = 0
            Task {
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(Motion.out(Tokens.Motion.fast)) { shown = 1 }
            }
        }
        .cardRow(wide: !narrow)
        .sizeGuesses()
        .onAppear { SizeGuesser.shared.write(title) }
        .onChange(of: title) { _, t in
            if t.count > TaskItem.titleMax { title = String(t.prefix(TaskItem.titleMax)) }
            SizeGuesser.shared.write(title)
        }
        .onChange(of: notes) { _, n in if n.count > TaskItem.notesMax { notes = String(n.prefix(TaskItem.notesMax)) } }
    }

    /// The card stands a little off the page while it's written in (`.hx-new` on the web).
    private static let raised = ThemeShadow(
        light: [ShadowLayer(x: 0, y: 8, blur: 22, spread: -12, color: RGBA(hex: 0x000000, opacity: 0.22))],
        dark: [ShadowLayer(x: 0, y: 8, blur: 22, spread: -12, color: RGBA(hex: 0x000000, opacity: 0.7))]
    )

    private func escape() -> KeyPress.Result {
        guard let cancel else { return .ignored }
        cancel()
        return .handled
    }
}
