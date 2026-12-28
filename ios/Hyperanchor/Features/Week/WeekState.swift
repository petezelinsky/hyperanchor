import SwiftUI

/// Which of Week's fields has the keyboard: a task's title being edited, or the new task being written on a day.
enum WeekField: Hashable {
    case title(String)
    case composer(DayKey)
}

/// A day of the week on screen: what's left (with tasks ticked a moment ago, until their tick has played), then what's
/// done, each in the day's own order.
struct WeekDay: Identifiable {
    let day: DayKey
    let open: [TaskItem]
    let done: [TaskItem]

    var id: Int { day.ordinal }
    var total: Int { open.count + done.count }
    var finished: Int { done.count + open.count { $0.done } }

    @MainActor
    static func week(from start: DayKey, store: TaskStore, settling: Set<String>) -> [WeekDay] {
        (0..<7).map { i in
            let day = start.adding(days: i)
            let list = TaskSorting.inOrder(store.tasks(on: day))
            return WeekDay(day: day,
                           open: list.filter { !$0.done || settling.contains($0.id) },
                           done: list.filter { $0.done && !settling.contains($0.id) })
        }
    }
}

/// Where a task dragged over a lane would land: the day, its place among the day's open tasks (in the person's own
/// order), and where the line that shows it is drawn.
struct LaneDropSpot: Equatable {
    let day: DayKey
    let index: Int?
    let lineY: CGFloat?
}

/// What Week keeps while the person works in it: the task being written or edited, ticks still playing, rows leaving
/// for days off screen, and a drag in progress.
@MainActor
@Observable
final class WeekState {
    /// iPhone: when a day's + last picked the day the bar writes to (that tap keeps the keyboard).
    @ObservationIgnored var pickedDayAt = Date.distantPast

    /// iPad: the day a new task is being written on, at the top of its list.
    var composerDay: DayKey?
    var composerText = ""
    /// The task written just before in this composer: the next one lands after it, so a run keeps the order written.
    var composerAfter: String?
    @ObservationIgnored var lastSubmit = Date.distantPast

    /// The task whose title is being edited, and the task as it was (for Undo and for an emptied title).
    var editing: String?
    @ObservationIgnored var editBefore: TaskItem?

    /// Just ticked: still among the open tasks while the ticks play, then they travel down to the done ones together.
    let ticked = JustTicked()
    var settling: Set<String> { ticked.ids }
    /// Rows leaving for a day that isn't on screen slide toward it: +1 later, -1 earlier.
    var exits: [String: Int] = [:]

    /// The task being dragged (lanes), and where it would land.
    var dragging: String?
    var dropSpot: LaneDropSpot?
    /// Each lane's open rows and where its list starts, in the lane's own coordinates (for working out a drop's place).
    @ObservationIgnored var rowFrames: [DayKey: [String: CGRect]] = [:]
    @ObservationIgnored var listTops: [DayKey: CGFloat] = [:]
}

/// What Week does, for both of its layouts (lanes and the list of days): the web's `TableActions` with Week's motion.
@MainActor
struct WeekWork {
    let store: TaskStore
    let router: Router
    let state: WeekState
    let actions: PlannerActions
    /// The days on screen.
    let week: ClosedRange<DayKey>
    let reduceMotion: Bool
    let focus: FocusState<WeekField?>.Binding
    /// iPhone (compact width): new tasks are written in the bar at the bottom, on the day picked (`router.selected`);
    /// `bar` is that field's keyboard. Elsewhere a day's + opens a field at the top of the day, as on the web.
    let phone: Bool
    let bar: FocusState<TaskField?>.Binding

    var today: DayKey { actions.today }
    /// iPhone: a new task is being written in the bar.
    var writing: Bool { phone && bar.wrappedValue == .newTitle }

    /// What a task's parts can do here: a task its last part ticks stays a moment, as a ticked one does.
    var parts: PartsWork {
        PartsWork(store: store, toaster: actions.toaster) { hold($0) }
    }

    /// A task about to be done stays where it is while the tick plays.
    private func hold(_ id: String) {
        state.ticked.hold(id, in: store, router) { [state] in state.editing != nil }
    }

    /// "Split into parts" / "Add a part": the task is picked and the line for its next part opens inside it.
    func writePart(_ task: TaskItem) {
        if focus.wrappedValue != nil { focus.wrappedValue = nil }
        animate(Motion.out(Tokens.Motion.base)) {
            router.selectedTask = task.id
            router.writingPart = task.id
        }
    }

    private func animate(_ animation: Animation, _ change: () -> Void) {
        animated(Motion.choose(animation, reduceMotion: reduceMotion), change)
    }

    /// A day gone by steps back a little, and comes forward while the person is at work in it: something in it is
    /// picked, edited or given a part, a task is written there or carried over it.
    func stepsBack(_ day: WeekDay) -> Bool {
        guard day.day < today, state.composerDay != day.day, state.dropSpot?.day != day.day,
              !(phone && router.selected == day.day) else { return false }
        let held = [router.selectedTask, state.editing, router.writingPart]
        return !(day.open + day.done).contains { held.contains($0.id) }
    }

    // MARK: Picking and editing

    /// The first tap picks a task (its title shows whole and its ⋯ appears); a tap on the picked task edits it.
    func tap(_ task: TaskItem) {
        guard state.editing != task.id else { return }
        // iPhone: while a new task is being written, a tap on the list only puts the keyboard away (`tapOutside`).
        guard !writing else { return }
        if router.selectedTask == task.id {
            startEditing(task)
        } else {
            closeFields()
            router.selectedTask = task.id
        }
    }

    /// A tap on a day's free space: the selection goes, and what was being written is kept.
    func clearSelection() {
        closeFields()
        router.selectedTask = nil
    }

    /// A tap on a day's head: the day on its own page.
    func open(_ day: DayKey) {
        // iPhone: while a new task is being written, a tap on the list only puts the keyboard away (`tapOutside`).
        guard !writing else { return }
        closeFields()
        router.open(day)
    }

    func startEditing(_ task: TaskItem) {
        if state.composerDay != nil { closeComposer() }
        if let editing = state.editing, editing != task.id { finishEditing() }
        if state.editing != task.id { state.editBefore = task }
        state.editing = task.id
        router.selectedTask = task.id
        Task { focus.wrappedValue = .title(task.id) }
    }

    /// The title as it's typed: saved after a pause, as on the web.
    func titleBinding(_ id: String) -> Binding<String> {
        let (store, state) = (store, state)
        return Binding(
            get: { store.task(id)?.title ?? "" },
            set: { next in
                // (a field on its way out writes its words once more, the edit already over)
                guard state.editing == id else { return }
                store.edit(id, TaskPatch(title: next.cut(to: TaskItem.titleMax)), debounce: true)
            }
        )
    }

    /// The check in an edited row, and Return: the keyboard leaves the field, and leaving it ends the edit
    /// (`focusChanged`). The field never goes while it still has the keyboard (see `ListEditor.endEditing`); where the
    /// keyboard never came to it, the edit ends here.
    func endEditing() {
        guard let id = state.editing else { return }
        if focus.wrappedValue == .title(id) { focus.wrappedValue = nil } else { finishEditing() }
    }

    /// The end of an edit: the title is trimmed, an emptied one goes back to what it was, and Undo can restore the words.
    func finishEditing() {
        guard let id = state.editing else { return }
        state.editing = nil
        defer { state.editBefore = nil }
        guard let before = state.editBefore, let task = store.task(id) else { return }
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fixed = title.isEmpty ? (before.title.isEmpty ? tr("Untitled") : before.title) : title
        if fixed != task.title { store.edit(id, TaskPatch(title: fixed)) }
        store.finishedEditing(id, before: before)
    }

    // MARK: Writing a new task

    /// Opens the composer at the top of `day` (the + in its header, N on a keyboard, a double tap on a lane). On iPhone
    /// the day becomes the one new tasks go to, and the bar at the bottom takes the keyboard.
    func openComposer(on day: DayKey) {
        finishEditing()
        guard !phone else {
            state.pickedDayAt = .now
            if focus.wrappedValue != nil { focus.wrappedValue = nil }
            if router.selected != day { router.select(day) } else { router.selectedTask = nil }
            if bar.wrappedValue != .newTitle {
                Task { bar.wrappedValue = .newTitle }
            }
            return
        }
        if state.composerDay != day {
            closeComposer()
            focus.wrappedValue = nil
        }
        router.selectedTask = nil
        animate(Motion.out(Tokens.Motion.fast)) { state.composerDay = day }
        Task { focus.wrappedValue = .composer(day) }
    }

    /// Return in the composer: the task lands at the top of its day, after the one written just before it, and a new
    /// field takes its place. Return on an empty field closes it.
    func submitComposer() {
        guard let day = state.composerDay else { return }
        let text = state.composerText
        // A second Return right behind the one that added a task (a key that repeats, a system that sends it twice),
        // on the field just emptied, is not a Return on an empty field.
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, Date.now.timeIntervalSince(state.lastSubmit) < 0.5 { return }
        state.lastSubmit = .now
        state.composerText = ""
        var created: TaskItem?
        let size = SizeGuesser.shared.taken
        animate(Motion.travel) { created = actions.create(text, on: day, after: state.composerAfter, size: size) }
        SizeGuesser.shared.clear()
        if let created {
            state.composerAfter = created.id
            // The field stays for the next one (a list redrawing around it can take the keyboard for a moment).
            Task { focus.wrappedValue = .composer(day) }
        } else {
            closeComposer()
            focus.wrappedValue = nil
        }
    }

    /// The composer closes when the keyboard leaves it: what was typed is kept as a task.
    func closeComposer() {
        guard let day = state.composerDay else { return }
        let text = state.composerText
        let size = SizeGuesser.shared.taken
        animate(Motion.travel) {
            actions.create(text, on: day, after: state.composerAfter, size: size)
            state.composerText = ""
            state.composerAfter = nil
            state.composerDay = nil
        }
        SizeGuesser.shared.clear()
    }

    /// iPhone: Return or the arrow in the bar adds the task at the end of the picked day's open tasks (a run keeps
    /// the order it was written in), in the place kept for it just above the bar; the place moves on for the next one.
    func addFromBar(_ title: String, size: SizeChange?) {
        actions.createAtEnd(title, on: router.selected, size: size)
    }

    /// iPhone: a tap anywhere in the list while a new task is being written puts the keyboard away; what's written
    /// stays in the bar. A tap on a day's + is the exception: it only changes the day. (The two can arrive in either
    /// order, so this waits for the tap to have been dealt with.)
    func tapOutside() {
        guard writing else { return }
        let state = state
        let bar = bar
        Task {
            guard Date.now.timeIntervalSince(state.pickedDayAt) > 0.3, bar.wrappedValue == .newTitle else { return }
            bar.wrappedValue = nil
        }
    }

    /// Esc: the composer closes without adding anything.
    func cancelComposer() {
        state.composerText = ""
        SizeGuesser.shared.clear()
        state.composerAfter = nil
        animate(Motion.exit) { state.composerDay = nil }
        focus.wrappedValue = nil
    }

    /// (The keyboard leaves the field before the field goes, see `ListEditor.endEditing`.)
    private func closeFields() {
        if focus.wrappedValue != nil { focus.wrappedValue = nil }
        finishEditing()
        closeComposer()
        router.stopTypingPart()
    }

    /// Before anything else is done to a task its title is closed, if it was being written: the task as it is then (see
    /// `ListEditor.kept`).
    private func kept(_ task: TaskItem) -> TaskItem {
        guard state.editing == task.id else { return task }
        if focus.wrappedValue == .title(task.id) { focus.wrappedValue = nil }
        finishEditing()
        return store.task(task.id) ?? task
    }

    /// The keyboard moved on: leaving a title ends its edit, leaving the composer keeps what was typed.
    func focusChanged(from old: WeekField?, to new: WeekField?) {
        switch old {
        case .title(let id):
            if new != old, state.editing == id { finishEditing() }
        case .composer(let day):
            // Only the composer that lost the keyboard closes (opening one on another day moves the keyboard there).
            guard new != old, state.composerDay == day else { return }
            guard new == nil else { return closeComposer() }
            // A task landing can take the keyboard away for a moment: the composer closes only if it stays away.
            let state = state
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard focus.wrappedValue == nil, state.composerDay == day else { return }
                closeComposer()
            }
        case nil:
            break
        }
    }

    // MARK: Changing tasks

    /// Ticked: the tick plays where the task is, then it travels down to what's done, with the others ticked meanwhile.
    /// Opened again: it travels back up at once.
    func toggle(_ given: TaskItem) {
        let task = kept(given)
        if task.done {
            animate(Motion.travel) { actions.toggle(task) }
        } else {
            hold(task.id)
            actions.toggle(task)
        }
    }

    /// To a day on screen the task travels to its new place; to one off screen it slides toward it and fades.
    func move(_ given: TaskItem, to day: DayKey) {
        guard day != given.date else { return }
        let task = kept(given)
        if week.contains(day) {
            animate(Motion.travel) { actions.move(task, to: day) }
            return
        }
        if router.selectedTask == task.id { router.selectedTask = nil }
        state.exits[task.id] = reduceMotion ? 0 : (day > task.date ? 1 : -1)
        let state = state
        let actions = actions
        let leave = Motion.choose(Motion.in(Tokens.Motion.base), reduceMotion: reduceMotion)
        Task {
            // Once the row has learned which way it leaves, it goes.
            await NextFrame.drawn()
            animated(leave) { actions.move(task, to: day) }
            try? await Task.sleep(for: .seconds(Tokens.Motion.move))
            state.exits[task.id] = nil
        }
    }

    /// The row folds away; the selection moves on to its neighbour, as on the web.
    func delete(_ given: TaskItem) {
        let task = kept(given)
        if router.selectedTask == task.id {
            let ids = router.visibleTaskIDs
            if let i = ids.firstIndex(of: task.id) {
                router.selectedTask = i + 1 < ids.count ? ids[i + 1] : (i > 0 ? ids[i - 1] : nil)
            } else {
                router.selectedTask = nil
            }
        }
        animate(Motion.in(Tokens.Motion.base)) { actions.delete(task) }
    }

    /// A dropped task takes the place it was dropped in, and stays picked.
    func drop(_ id: String, on day: DayKey, at index: Int?) {
        state.dragging = nil
        state.dropSpot = nil
        if let task = store.task(id) { _ = kept(task) }
        animate(Motion.travel) { actions.place(id, on: day, at: index) }
        router.selectedTask = id
    }

    /// A size picked from the tag or the menu (no toast, as on the web: ⌘Z takes it back).
    func setSize(_ task: TaskItem, _ size: TaskSize) {
        actions.setSize(task, size)
    }

    /// ⌥↑ / ⌥↓: the picked task one place up or down its day, in the person's own order.
    func nudge(_ direction: Int) {
        guard let id = router.selectedTask else { return }
        animate(Motion.travel) { store.nudge(id, by: direction) }
    }

    /// Another week, or another page: whatever was being written or edited is kept, and the ticks in flight land.
    func reset() {
        closeFields()
        state.ticked.clear()
        state.dropSpot = nil
    }
}
