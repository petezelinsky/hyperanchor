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
    /// The day whose page they are done on, where it is a day's page.
    var page: DayKey?

    var tomorrow: DayKey { today.adding(days: 1) }
    /// The first day of next week (`startOfWeek(today) + 7` on the web).
    var nextWeek: DayKey { today.startOfWeek.adding(days: 7) }

    /// Ticks a task or opens it again. As on the web there's no toast: ⌘Z takes it back. Only one left open on an earlier
    /// day goes from today's page altogether: that is said, with the way back.
    func toggle(_ task: TaskItem) {
        let step = store.toggle(task.id)
        Haptics.ticked(!task.done)
        if !task.done { FirstSteps.shared.did(.tick) }
        if !task.done, page == today, task.date < today {
            show(TaskStore.Notice(message: tr("“{title}” is done", ["title": TaskStore.quoted(task.title)]), undo: step))
        }
    }

    /// To another day: "Moved to tomorrow", with Undo.
    func move(_ task: TaskItem, to date: DayKey) {
        let notice = animated(Self.motion(Motion.settle)) { store.moveTo(task.id, date, today: today) }
        if date > today { FirstSteps.shared.did(.move) }
        show(notice)
    }

    /// "Deleted “Call Mom”", with Undo; the row folds away.
    func delete(_ task: TaskItem) {
        guard let notice = animated(Self.motion(Motion.in(Tokens.Motion.base)), { store.delete(task.id) }) else { return }
        Haptics.remove()
        show(notice)
    }

    /// Tasks left open on earlier days, to today: "Moved 4 tasks to today", with Undo.
    func moveToToday(_ tasks: [TaskItem]) {
        let notice = animated(Self.motion(Motion.travel)) { store.moveAllToToday(tasks.map(\.id), today: today) }
        show(notice)
    }

    /// One place up (-1) or down (+1) its day, in the person's own order. As on the web there's no toast: ⌘Z takes it
    /// back.
    func nudge(_ task: TaskItem, by direction: Int) {
        animated(Self.motion(Motion.settle)) { store.nudge(task.id, by: direction) }
    }

    /// A task dragged to `index` among `date`'s open tasks (the list has already moved it there).
    func place(_ task: TaskItem, on date: DayKey, at index: Int) {
        let notice = store.place(task.id, on: date, at: index, today: today)
        Haptics.move()
        show(notice)
    }

    /// A size picked from the tag or the menu, felt lightly (Claude's guess, picked as it is, becomes the person's own). As
    /// on the web there's no toast: ⌘Z (or a shake) takes it back.
    func setSize(_ task: TaskItem, _ size: TaskSize) {
        guard task.size != size || task.sizeBy != .me else { return }
        store.setSize(task.id, size)
        Haptics.select()
    }

    /// The toast for an action, its Undo opening things up again where they were.
    func show(_ notice: TaskStore.Notice?) {
        guard let notice else { return }
        guard let step = notice.undo else { return toaster.show(notice.message) }
        toaster.show(notice.message, action: tr("Undo")) { [store] in
            animated(Self.motion(Motion.settle)) { _ = store.undo(step) }
        }
    }

    /// `animation`, or the short fade when the person asked for less motion.
    static func motion(_ animation: Animation) -> Animation {
        Motion.choose(animation, reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }
}

/// A task's menu, the same wherever a task has one (the long press, and "…" on iPad). It is short: the day it goes to, Focus, its words,
/// its size, Delete. What is needed once in a while (its days, its goal, its parts) is one level in. A day of a goal has its name, its
/// rhythm and its goal from there, so it has the way to it instead. Its order in the day is for dragging (VoiceOver and the keyboard have
/// Move up and Move down); the month, the days and the goals open in a room of their own (`TaskDaySheet`, `TaskDaysSheet`,
/// `TaskGoalSheet`).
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

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster

    /// Focus stands on the task, and starts with it.
    private var focuses: Bool { !task.done }

    var body: some View {
        Section {
            ControlGroup {
                day(tr("Today"), "sun.max", today)
                day(tr("Tomorrow"), "arrow.right", tomorrow)
                Button(tr("Pick a day"), systemImage: "calendar", action: pickDay)
            }
        }
        Section {
            if focuses {
                Button(tr("Focus"), systemImage: Icon.focus) { router.startFocus(on: task.date, hasOpen: true, first: task.id) }
            }
            // (Ticking it is what its box is for, a tap away: here it would only make the menu longer.)
            if let edit, daily == nil {
                Button(tr("Edit"), systemImage: "pencil", action: edit)
            }
            SizeMenu(task: task, pick: setSize)
            if let daily {
                Button(tr("Open goal"), systemImage: Icon.goals) { router.openGoal(daily.id) }
            } else {
                Menu {
                    Button(tr("Repeat"), systemImage: "repeat", action: pickDays)
                    if offersGoals { Button(tr("Goal"), systemImage: Icon.goals, action: pickGoal) }
                    // By hand any open task can be split: the line for its first part (or the next one) opens inside it.
                    if let writePart, !task.done, roomForParts {
                        Button(partWords, systemImage: "list.bullet.indent", action: writePart)
                    }
                } label: {
                    Label(tr("More"), systemImage: "ellipsis")
                }
            }
        }
        Section {
            if repeats {
                Menu {
                    Button(tr("Only this one"), role: .destructive, action: delete)
                    Button(tr("This one and all that follow"), role: .destructive, action: stop)
                } label: {
                    DestructiveMenuLabel(tr("Delete"), systemImage: "trash")
                }
            } else {
                Button(role: .destructive, action: delete) { DestructiveMenuLabel(tr("Delete"), systemImage: "trash") }
            }
        }
    }

    /// The same for VoiceOver's actions on the task itself, each said in full, with the way to its goal.
    @ViewBuilder
    var spoken: some View {
        Button(task.done ? tr("Mark as open") : tr("Mark as done"), action: toggle)
        if let edit { Button(tr("Edit"), action: edit) }
        if let writePart, !task.done, roomForParts { Button(partWords, action: writePart) }
        if task.date != today { Button(tr("Move to today")) { move(today) } }
        if task.date != tomorrow { Button(tr("Move to tomorrow")) { move(tomorrow) } }
        if task.date != nextWeek, nextWeek != tomorrow { Button(tr("Move to next week")) { move(nextWeek) } }
        Button(tr("Pick a day"), action: pickDay)
        Button(tr("Repeat"), action: pickDays)
        if offersGoals { Button(tr("Choose a goal"), action: pickGoal) }
        if let goal { Button(tr("Open goal")) { router.openGoal(goal.id) } }
        Button(tr("Delete"), action: delete)
        if repeats { Button(tr("Stop repeating"), action: stop) }
    }

    /// It comes back by itself, and leads to no goal of its own (that one is given up in the goal).
    private var repeats: Bool { daily == nil && Run.Mark(task.id) != nil }

    /// It goes, and with it all the days ahead; what was done stays.
    private func stop() {
        guard let run = store.run(of: task) else { return delete() }
        let actions = TaskActions(store: store, toaster: toaster, today: today)
        let notice = animated(TaskActions.motion(Motion.in(Tokens.Motion.base))) { store.giveUp(run) }
        Haptics.remove()
        actions.show(notice)
    }

    /// Off to that day; where it is already, there is nothing to press.
    private func day(_ word: String, _ symbol: String, _ day: DayKey) -> some View {
        Button { move(day) } label: { MenuLabel(word, systemImage: symbol, off: task.date == day) }
            .disabled(task.date == day)
    }

    private var tomorrow: DayKey { today.adding(days: 1) }
    private var nextWeek: DayKey { today.startOfWeek.adding(days: 7) }
    private var goal: Goal? { goals.goal(task.goalId) }
    /// There is a goal to choose, or one to let go.
    private var offersGoals: Bool { goal != nil || !goals.active.isEmpty }
    private var partWords: String { task.parts == nil ? tr("Split into parts") : tr("Add a part") }
    private var roomForParts: Bool { (task.parts?.count ?? 0) < Parts.most }

    private func pickGoal() { pick(.goal) }
    private func pickDays() { pick(.run) }
    private func pickDay() { pick(.day) }
    private func pick(_ what: GoalPick.What) { router.goalPick = GoalPick(task: task.id, inWindow: inWindow || router.roadmapSheet, what: what) }
    /// The goal it is one of the days of.
    private var daily: Goal? { goals.runDay?(task) == nil ? nil : goal }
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
    /// The day the task goes to, and whether how often its words say it comes was taken back.
    let day: DayKey
    @Binding var once: Bool
    var cancel: (() -> Void)?

    @Environment(\.narrowWindow) private var narrow
    /// The first line as high as a task's on iPad (the web's 48 from md up).
    @ScaledMetric(relativeTo: .callout) private var firstLine: CGFloat = 48
    @ScaledMetric(relativeTo: .callout) private var padding: CGFloat = 13
    @State private var shown = 1.0

    init(title: Binding<String>, notes: Binding<String>, day: DayKey, once: Binding<Bool>, focus: FocusState<TaskField?>.Binding, run: Int = 0,
         cancel: (() -> Void)? = nil, submit: @escaping () -> Void) {
        _title = title
        _notes = notes
        _once = once
        self.day = day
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
                LineField(text: $title.sized(), prompt: tr("New task"), style: .callout, most: TaskItem.titleMax, returnKey: .next,
                          spoken: tr("New task title"), identifier: "composer.title", onReturn: submit) { cancel?() }
                    .focused(focus, equals: .newTitle)
                LineField(text: $notes, prompt: tr("Notes"), style: .subheadline, ink: Tokens.ink2, most: TaskItem.notesMax, returnKey: .next,
                          spoken: tr("New task notes"), identifier: "composer.notes", onReturn: submit) { cancel?() }
                    .focused(focus, equals: .newNotes)
                if let rhythm = Rhythm.read(title) { RhythmChip(rhythm: rhythm, day: day, on: !once) { once.toggle() }.transition(.opacity) }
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
                .overlay { card.strokeBorder(.ink4, lineWidth: 1) }
        }
        .opacity(shown)
        .onChange(of: run) { _, _ in
            // The field that was here just became a task; a new one appears in its place.
            shown = 0
            Task {
                await NextFrame.drawn()
                withAnimation(Motion.out(Tokens.Motion.fast)) { shown = 1 }
            }
        }
        .cardRow(wide: !narrow)
        .sizeGuesses()
        .onAppear { SizeGuesser.shared.write(title) }
    }
}
