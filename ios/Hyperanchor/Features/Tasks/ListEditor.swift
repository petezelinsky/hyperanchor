import SwiftUI
import UIKit

/// Editing state shared by the task lists: the task being edited in place, the new task being written (and the run of
/// tasks written one after another), tasks that were just ticked and stay where they are while the ticks play, and tasks
/// on their way to another day.
@MainActor
@Observable
final class ListEditor {
    private(set) var editing: String?
    /// The day whose new-task row is open.
    private(set) var composerDay: DayKey?
    var newTitle = ""
    var newNotes = ""
    /// Its words say how often ("every Monday"), and the person took that back.
    var once = false
    /// Changes each time the new-task row starts afresh (the next one fades in).
    private(set) var composerRun = 0
    /// Just ticked: still listed with what's left while the ticks play, then they travel into Done together.
    private let ticked = JustTicked()
    var settling: Set<String> { ticked.ids }
    /// On their way to another day: still listed (as they were) while they slide 24 pt toward it and fade.
    private(set) var leaving: [String: Leaving] = [:]
    /// Gone from the list, which is closing over their place.
    private var left: [String: Leaving] = [:]

    struct Leaving {
        let task: TaskItem
        /// 1: to a later day (the row slides right), -1: to an earlier one.
        let direction: Int
    }

    /// The words a task had when its edit began, for Undo and Esc.
    @ObservationIgnored private var snapshot: TaskItem?
    /// The task the open new-task row added last: the next one goes right after it, so a run lands in the order written.
    @ObservationIgnored private var lastAdded: String?
    /// Return in the new-task row can take the keyboard away just before the row is submitted (the on-screen keyboard
    /// does): losing focus closes the row only if it stays lost for a moment.
    @ObservationIgnored private var pendingClose: Task<Void, Never>?

    /// Whether a row is leaving for another day, and which way. One the list has just let go of still is: the list draws it
    /// until its place has closed, and it must not come back to go a second time. (Taken back meanwhile, it is simply there.)
    func leaves(_ task: TaskItem, _ store: TaskStore) -> Leaving? {
        leaving[task.id] ?? left[task.id].flatMap { store.task(task.id)?.date == task.date ? nil : $0 }
    }

    // MARK: Ticking

    /// Ticks a task: the box fills where the task is, and once the ticks have played it travels into Done with the others
    /// ticked meanwhile, while the rest close up. Opening a done task again sends it straight back up to what's left.
    /// Reduce Motion: short fades, no travel.
    func toggle(_ given: TaskItem, actions: TaskActions, router: Router, focus: FocusState<TaskField?>.Binding) {
        let task = kept(given, store: actions.store, focus: focus)
        if task.done {
            animated(TaskActions.motion(Motion.travel)) { actions.toggle(task) }
        } else {
            hold(task.id, in: actions.store, router)
            actions.toggle(task)
        }
    }

    /// A task about to be done (ticked, or its last part was): it stays where it is while the tick plays.
    func hold(_ id: String, in store: TaskStore, _ router: Router) {
        ticked.hold(id, in: store, router) { [weak self] in self?.editing != nil }
    }

    // MARK: Moving to another day

    /// Moves a task to another day: it stays in the list a moment longer, sliding 24 pt toward that day as it fades
    /// (240 ms, easing in), then the list closes up. The move itself (and its toast, with Undo) happens at once.
    func leave(_ task: TaskItem, to date: DayKey, actions: TaskActions) {
        guard task.date != date else { return }
        let reduce = UIAccessibility.isReduceMotionEnabled
        animated(reduce ? Motion.reduced : Motion.in(Tokens.Motion.base)) {
            leaving[task.id] = Leaving(task: task, direction: date > task.date ? 1 : -1)
        }
        actions.move(task, to: date)
        Task {
            try? await Task.sleep(for: .seconds(reduce ? Tokens.Motion.reduced : Tokens.Motion.base))
            animated(Motion.choose(Motion.settle, reduceMotion: reduce)) { left[task.id] = leaving.removeValue(forKey: task.id) }
            try? await Task.sleep(for: .seconds(2 * Tokens.Motion.move))
            left[task.id] = nil
        }
    }

    /// The tasks on their way from `day`: they show a moment longer, where they were. (`here`: what the day holds by now; one
    /// taken back meanwhile is among it.)
    func leaving(_ day: DayKey, besides here: [TaskItem]) -> [TaskItem] {
        let here = Set(here.map(\.id))
        return leaving.values.map(\.task).filter { $0.date == day && !here.contains($0.id) }
    }

    // MARK: Editing a task's words

    func startEditing(_ task: TaskItem, field: TaskField, store: TaskStore, focus: FocusState<TaskField?>.Binding) {
        if let editing, editing != task.id { finishEditing(store: store) }
        closeComposer(store: store)
        if editing != task.id { snapshot = task }
        editing = task.id
        Task { focus.wrappedValue = field }
    }

    /// Saves the edit: titles and notes are trimmed, an emptied title falls back to what it was, and the words it had
    /// before can be taken back (⌘Z).
    func finishEditing(store: TaskStore) {
        guard let id = editing else { return }
        editing = nil
        let before = snapshot
        snapshot = nil
        guard let t = store.task(id) else { return }
        var patch = TaskPatch()
        let title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = before.map(\.title).flatMap { $0.isEmpty ? nil : $0 } ?? tr("Untitled")
        let fixed = title.isEmpty ? fallback : title
        if fixed != t.title { patch.title = fixed }
        let notes = t.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if notes != t.notes { patch.notes = notes }
        if !patch.isEmpty { store.edit(id, patch) }
        if let before, before.id == id { store.finishedEditing(id, before: before) } else { store.flush(id) }
    }

    /// Before anything else is done to a task its words are closed, if they were being written: the task as it is then
    /// (`kept` on the web). So Undo takes back one thing at a time, and an edit never outlives its row.
    func kept(_ task: TaskItem, store: TaskStore, focus: FocusState<TaskField?>.Binding) -> TaskItem {
        guard editing == task.id else { return task }
        if focus.wrappedValue == .title(task.id) || focus.wrappedValue == .notes(task.id) { focus.wrappedValue = nil }
        finishEditing(store: store)
        return store.task(task.id) ?? task
    }

    /// The check: the keyboard leaves the field, and leaving it ends the edit (`focusChanged`), as Return does. The field
    /// must not go while it still has the keyboard: the focus would stay on a field that is no longer there, and the next
    /// edit would fail. Where the keyboard never came to the row, the edit ends here.
    func endEditing(store: TaskStore, focus: FocusState<TaskField?>.Binding) {
        guard let id = editing else { return }
        if focus.wrappedValue == .title(id) || focus.wrappedValue == .notes(id) {
            focus.wrappedValue = nil
        } else {
            finishEditing(store: store)
        }
    }

    /// Esc: the words go back to what they were when the edit began.
    func cancelEditing(store: TaskStore, focus: FocusState<TaskField?>.Binding) {
        guard let id = editing else { return }
        if let before = snapshot, let t = store.task(id), t.title != before.title || t.notes != before.notes {
            store.edit(id, TaskPatch(title: before.title, notes: before.notes))
        }
        endEditing(store: store, focus: focus)
    }

    // MARK: The new task

    func openComposer(on day: DayKey, store: TaskStore, focus: FocusState<TaskField?>.Binding) {
        finishEditing(store: store)
        if composerDay != day { closeComposer(store: store) }
        if composerDay == nil { composerRun += 1 }
        composerDay = day
        Task { focus.wrappedValue = .newTitle }
    }

    /// Return: adds the task at the top of its day's open tasks (after the one added just before it), with the size
    /// picked or Claude's guess for its very words, and keeps the row open for the next one. Answers how often it comes, where its
    /// words said so.
    @discardableResult
    func submitComposer(store: TaskStore, keepOpen: Bool, focus: FocusState<TaskField?>.Binding?) -> Rhythm? {
        guard let day = composerDay else { return nil }
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let guesser = SizeGuesser.shared, often = once ? nil : Rhythm.read(title)
        if !title.isEmpty {
            let notes = newNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            let size = guesser.taken
            store.repeats = often
            defer { store.repeats = nil }
            let added = animated(TaskActions.motion(Motion.out(Tokens.Motion.base))) {
                store.createAtTop(title: (often?.title ?? title).cut(to: TaskItem.titleMax), notes: notes.cut(to: TaskItem.notesMax),
                                  date: day, after: lastAdded, size: size?.size, sizeBy: size?.by ?? .me, split: guesser.takenSplit)
            }
            store.rememberAdded([added.id])
            lastAdded = added.id
        }
        guesser.clear()
        newTitle = ""
        newNotes = ""
        once = false
        if keepOpen, !title.isEmpty, let focus {
            composerRun += 1
            Task {
                await NextFrame.drawn()
                focus.wrappedValue = .newTitle
            }
        } else {
            // (Return on an empty line: the keyboard leaves the field before the field goes.)
            if keepOpen { focus?.wrappedValue = nil }
            composerDay = nil
            lastAdded = nil
        }
        return often
    }

    func closeComposer(store: TaskStore) {
        if composerDay != nil { submitComposer(store: store, keepOpen: false, focus: nil) }
    }

    /// Esc in the new-task row: what was typed is let go.
    func cancelComposer(focus: FocusState<TaskField?>.Binding) {
        pendingClose?.cancel()
        SizeGuesser.shared.clear()
        newTitle = ""
        newNotes = ""
        once = false
        composerDay = nil
        lastAdded = nil
        focus.wrappedValue = nil
    }

    /// Leaving a field ends its edit (or closes the new-task row, adding what was typed).
    func focusChanged(from old: TaskField?, to new: TaskField?, store: TaskStore, focus: FocusState<TaskField?>.Binding) {
        pendingClose?.cancel()
        switch old {
        case .title(let id), .notes(let id):
            if new == .title(id) || new == .notes(id) { return }
            if editing == id { finishEditing(store: store) }
        case .newTitle, .newNotes:
            if new == .newTitle || new == .newNotes { return }
            if new == nil {
                pendingClose = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled, focus.wrappedValue == nil else { return }
                    closeComposer(store: store)
                }
                return
            }
            closeComposer(store: store)
        case nil:
            break
        }
    }

    /// Another day, or another page: whatever was being written in the list is kept, and its field gives up the keyboard.
    /// (The bar's field stays as it is: it writes to the day on screen.)
    func reset(store: TaskStore, focus: FocusState<TaskField?>.Binding) {
        if let editing, focus.wrappedValue == .title(editing) || focus.wrappedValue == .notes(editing) { focus.wrappedValue = nil }
        finishEditing(store: store)
        closeComposer(store: store)
        ticked.clear()
        leaving = [:]
    }
}

/// Hardware keyboard for a task list: publishes the ids on screen for ↑ ↓, keeps the selection visible, and carries
/// out Space (complete), Return (edit) and ⌥↑ / ⌥↓ (one place up or down its day) on the selected task.
struct ListKeyboard: ViewModifier {
    let tab: Router.Tab
    let ids: [String]
    let editor: ListEditor
    var focus: FocusState<TaskField?>.Binding
    let actions: TaskActions
    let proxy: ScrollViewProxy

    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    /// The list itself takes keyboard focus whenever no text field has it, so arrows reach us before the
    /// system's focus navigation.
    @FocusState private var listFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($listFocused)
            .onKeyPress(keys: [.upArrow, .downArrow, .space, .return, .delete, .escape]) { press in
                // A key typed into any field (a part's words too) is the field's own.
                guard focus.wrappedValue == nil, !TypingWatch.shared.active, router.tab == tab else { return .ignored }
                if press.modifiers.contains(.option) {
                    guard press.key == .upArrow || press.key == .downArrow, let id = router.selectedTask else { return .ignored }
                    nudge(id, press.key == .upArrow ? -1 : 1)
                    return .handled
                }
                if press.modifiers.contains(.command) || press.modifiers.contains(.control) { return .ignored }
                let keys = model.keyboard
                switch press.key {
                case .upArrow: keys.select(-1)
                case .downArrow: keys.select(1)
                case .space: keys.complete()
                case .return: keys.edit()
                case .delete: keys.delete()
                case .escape: keys.escape()
                default: return .ignored
                }
                return .handled
            }
            .task {
                // The page is drawn first: finding the keyboards for the first focus holds the launch up.
                await NextFrame.drawn()
                if focus.wrappedValue == nil, !TypingWatch.shared.active { listFocused = true }
                // A page opened with one of its tasks picked (from a day's window over Month) shows it, and edits it if that
                // was asked for.
                guard router.tab == tab, let picked = router.selectedTask else { return }
                proxy.scrollTo(picked, anchor: .center)
                edit()
            }
            // (Straight from one field to another, a part's words say, the keyboard stays with the field.)
            .onChange(of: focus.wrappedValue) { _, field in if field == nil, !TypingWatch.shared.active { listFocused = true } }
            .onChange(of: router.typingPart) { _, typing in if typing == nil, !TypingWatch.shared.active { listFocused = true } }
            .onChange(of: router.tab) { _, t in if t == tab { listFocused = true } }
            .onChange(of: ids, initial: true) { _, ids in publish(ids) }
            .onChange(of: router.tab) { _, _ in publish(ids) }
            .onChange(of: router.toggleRequest) { _, request in
                guard router.tab == tab, let request, let task = actions.store.task(request.id) else { return }
                editor.toggle(task, actions: actions, router: router, focus: focus)
            }
            .onChange(of: router.editRequest) { _, _ in edit() }
            .onChange(of: router.nudgeRequest) { _, request in
                guard router.tab == tab, let request else { return }
                nudge(request.id, request.direction)
            }
            .onChange(of: router.selectedTask) { _, id in
                guard router.tab == tab, let id else { return }
                withAnimation(TaskActions.motion(Motion.settle)) { proxy.scrollTo(id) }
            }
    }

    private func edit() {
        guard let id = router.takesEditRequest(tab), let task = actions.store.task(id) else { return }
        editor.startEditing(task, field: .title(id), store: actions.store, focus: focus)
    }

    /// ⌥↑ / ⌥↓: the picked task one place up or down its day. (One from an earlier day, on today's page, stands by its date.)
    private func nudge(_ id: String, _ direction: Int) {
        guard let task = actions.store.task(id), !task.done, task.date == router.selected else { return }
        actions.nudge(task, by: direction)
    }

    private func publish(_ ids: [String]) {
        guard router.tab == tab else { return }
        router.visibleTaskIDs = ids
        // A selection that left the list (collapsed into Done, another day) is dropped, so keys never act unseen; an edit
        // whose task did (deleted on another device, say) is over.
        if let selected = router.selectedTask, !ids.contains(selected) { router.selectedTask = nil }
        if let id = editor.editing, !ids.contains(id) {
            focus.wrappedValue = nil
            editor.finishEditing(store: actions.store)
        }
    }
}
