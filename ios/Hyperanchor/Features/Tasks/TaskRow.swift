import SwiftUI
import UIKit

/// The pointer's tile around a row's "…" (iPad): 28 points, centred on the dots, `trailing` points from the row's edge.
private struct MoreTile: Shape {
    var trailing: CGFloat
    func path(in rect: CGRect) -> Path {
        let side: CGFloat = 28
        let tile = CGRect(x: rect.maxX - trailing - side, y: rect.midY - side / 2, width: side, height: side)
        return Path(ellipseIn: tile)
    }
}

/// A task in a list, as the web's card: its box, its title with its notes quietly beside it, the goal it leads
/// to as a gray word (under the title on iPhone, at the end on iPad; it opens the goal) and its size as a small
/// tag at its right end (a tap on the tag changes it; a task nobody has sized shows its tag once picked). A tap picks it
/// and shows it whole (the title wraps, the notes show in full); a tap on the picked task edits it, the title in a field
/// that grows. Swipe right: done (or open again); swipe left: tomorrow. Long press: the menu — and, where the list
/// allows it, a drag to another place. iPad keeps "…" at the end for the pointer; on iPhone the long press, the tag and
/// the swipes do everything it did, and its room goes to the title.
///
/// A task left open on an earlier day, among today's (`from`), says under its title which day that was; bringing it to
/// today and letting it go stand where the others have their size and "…", and swiped left it comes to today.
struct EditableTaskRow: View {
    let task: TaskItem
    let editor: ListEditor
    var focus: FocusState<TaskField?>.Binding
    let actions: TaskActions
    /// VoiceOver's Move up / Move down: whether each way is open. Nil: not offered.
    var order: (up: Bool, down: Bool)?
    /// Its day, in another day's list, and what makes it that list's own, where it stands: what was just said for other days
    /// shows there for a moment (Speak).
    var elsewhere: (day: String, stay: () -> Void)?
    /// It was just said, and its size is being guessed: the tag has its room already, so nothing moves when it comes.
    var sizeComes = false
    /// The day it was planned for ("Wed, Nov 11"), where it stands among today's tasks from earlier days.
    var from: String?
    /// The last card of that group, which keeps some room under it.
    var foot = false

    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Grows the row's measures with the text (Dynamic Type), from the web's 50-point rows (48 on iPad).
    @TextScale(relativeTo: .callout) private var scale: CGFloat
    /// A big task's parts (or Claude's offer) are out under its words.
    @State private var unfolded: Bool

    init(task: TaskItem, editor: ListEditor, focus: FocusState<TaskField?>.Binding, actions: TaskActions,
         order: (up: Bool, down: Bool)? = nil, elsewhere: (day: String, stay: () -> Void)? = nil, sizeComes: Bool = false,
         from: String? = nil, foot: Bool = false) {
        self.task = task
        self.editor = editor
        self.focus = focus
        self.actions = actions
        self.order = order
        self.elsewhere = elsewhere
        self.sizeComes = sizeComes
        self.from = from
        self.foot = foot
        _unfolded = State(initialValue: PartsFold.starts(task, card: false))
    }

    var body: some View {
        let wide = !narrow
        let editing = editor.editing == task.id
        let picked = editing || router.selectedTask == task.id
        let leaving = editor.leaves(task, actions.store)
        let sized = SizeButton.shows(task, picked: picked)
        // The box, the tag and "…" center on the first line of the title (on both lines, the title's and its day's).
        let firstLine = (wide ? 48 : 50) * scale
        let large = typeSize.isAccessibilitySize
        let padding: CGFloat = from != nil && !large ? (wide ? 5 : 6) : wide ? 13 : 14
        let partsOut = PartsFold.shows(task, unfolded: unfolded, writing: router.writingPart == task.id, card: false)
        VStack(spacing: 0) {
        HStack(alignment: .top, spacing: 0) {
            TaskCheckbox(task: task, size: 18, toggle: toggle)
                // A 30-point column, the box at its start; the 44-point target reaches past it.
                .padding(.leading, -13)
                .padding(.trailing, -1)
                .frame(height: firstLine)
            words(picked: picked, editing: editing, padding: padding * scale, wide: wide)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let elsewhere, !editing, !large {
                day(elsewhere.day)
                    .fixedSize()
                    .padding(.leading, 8)
                    .padding(.trailing, sized || sizeComes ? 0 : 6)
                    .frame(height: firstLine)
            }
            Group {
                if editing {
                    finish
                } else if from != nil {
                    if !large { bringOrDrop(wide: wide) }
                } else if sized {
                    SizeButton(task: task, height: firstLine) { actions.setSize(task, $0) }
                } else if sizeComes {
                    Color.clear.frame(width: 44)
                }
            }
            .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: editing)
            .frame(height: firstLine)
            if wide, !editing, from == nil {
                more.frame(height: firstLine)
            }
        }
            if from != nil, large, !editing {
                // Large text: the title gets the width, the buttons a line under it.
                bringOrDrop(wide: wide)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, -8)
                    .padding(.bottom, 6)
            }
            if partsOut {
                PartsList(task: task, selected: picked, inset: 36, work: parts, pick: tap)
                    .padding(.top, -6)
                    .transition(.opacity)
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: partsOut)
        .padding(.leading, 12)
        .padding(.trailing, wide ? 0 : 6)
        .frame(minHeight: firstLine)
        .modifier(GrowingCard(task: task.id))
        .background { TaskCardFace(done: task.done, picked: picked) }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: picked)
        .cardShape()
        .offset(x: leaving.map { reduceMotion ? 0 : CGFloat($0.direction) * 24 } ?? 0)
        .opacity(leaving == nil ? 1 : 0)
        .cardRow(wide: wide, bottom: foot ? 12 : TaskCard.gap / 2)
        // Ticked, its parts fold away as it goes down to what's done; opened again, they are out.
        .onChange(of: task.done && !editor.settling.contains(task.id)) { _, _ in unfolded = PartsFold.starts(task, card: false) }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: toggle) {
                Label(task.done ? "Open" : "Done", systemImage: "checkmark")
            }
            .tint(SwipeTint.neutral)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if from != nil {
                // (it doesn't leave the list: it travels up to today's)
                Button { actions.move(task, to: actions.today) } label: {
                    Label("Today", systemImage: "arrow.right")
                }
                .tint(SwipeTint.neutral)
            } else if !task.done, task.date != actions.tomorrow {
                // The row leaves the list the way the finger sent it.
                Button(role: .destructive) { actions.move(task, to: actions.tomorrow) } label: {
                    Label("Tomorrow", systemImage: "arrow.right")
                }
                .tint(SwipeTint.neutral)
            }
        }
        .contextMenu { menuItems }
    }

    // MARK: Pieces

    /// The title, and the notes: beside it on one quiet line; in full under it once picked; fields while edited. The
    /// goal's name under the title on iPhone, at the end on iPad (it opens the goal: on iPhone once the task is picked).
    /// `padding` is the space above and below them (part of what answers a tap).
    @ViewBuilder
    private func words(picked: Bool, editing: Bool, padding: CGFloat, wide: Bool) -> some View {
        let title = Font.token(Tokens.Typography.callout)
        let notes = Font.token(Tokens.Typography.body)
        if editing {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Title", text: titleBinding, prompt: Text("Title").foregroundStyle(.ink3), axis: .vertical)
                    .font(title)
                    .foregroundStyle(.ink)
                    .focused(focus, equals: .title(task.id))
                    .submitLabel(.return)
                    .onKeyPress(.escape) { cancel() }
                    .onKeyPress(.tab) {
                        focus.wrappedValue = .notes(task.id)
                        return .handled
                    }
                    .padding(.top, TaskCard.lead * scale)
                    .accessibilityLabel("Task title")
                    .accessibilityIdentifier("task.title.field")
                TextField("Notes", text: notesBinding, prompt: Text("Notes").foregroundStyle(.ink3), axis: .vertical)
                    .font(notes)
                    .foregroundStyle(.ink2)
                    .lineLimit(1...8)
                    .focused(focus, equals: .notes(task.id))
                    .onKeyPress(.escape) { cancel() }
                    // A hardware keyboard's Return finishes, as on the web; Shift-Return starts a new line.
                    .onKeyPress(.return, phases: .down) { press in
                        guard !press.modifiers.contains(.shift) else { return .ignored }
                        focus.wrappedValue = nil
                        return .handled
                    }
                    .accessibilityLabel("Notes")
                    .accessibilityIdentifier("task.notes.field")
            }
            .padding(.vertical, padding)
            .padding(.trailing, 8)
        } else {
            // A button rather than a tap gesture: it answers at once in a row that can also be dragged.
            Button(action: tap) {
                VStack(alignment: .leading, spacing: 2) {
                    TaskLine(title: task.title, notes: task.notes, goal: goal?.title, done: task.done, whole: picked,
                             goalBelow: !wide, openGoal: wide || picked ? goal.map { goal in { router.openGoal(goal.id) } } : nil, tap: tap,
                             chip: PartsChip.shows(task, card: false) ? PartsChip(task: task, open: unfolded, toggle: fold) : nil,
                             said: task.id, planned: from)
                    if let elsewhere, typeSize.isAccessibilitySize { day(elsewhere.day) }
                }
                    .padding(.vertical, padding)
                    // The tag keeps 6 points of its own column before it.
                    .padding(.trailing, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowTapStyle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(([task.done ? "Done" : "Open"] + [elsewhere?.day, from].compactMap(\.self)).joined(separator: ", "))
            .accessibilityHint(picked ? "Edits the task" : "Shows the task whole")
            .accessibilityActions { voiceOverActions }
            .accessibilityIdentifier("task.\(task.title)")
        }
    }

    /// The other day the task is for, at the line's end; under the title where the largest text leaves no room beside it.
    private func day(_ words: String) -> some View {
        Text(words)
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .arrives(task.id, .day)
            // (said with the title)
            .accessibilityHidden(true)
    }

    /// What the task's parts can do here: a task its last part ticks stays a moment, as a ticked one does.
    private var parts: PartsWork {
        PartsWork(store: actions.store, toaster: actions.toaster) { [editor, actions, router] in editor.hold($0, in: actions.store, router) }
    }

    private func fold() {
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) { unfolded.toggle() }
        PartsFold.remember(task, open: unfolded)
        if unfolded { PartsFold.opened(task, router) }
    }

    /// The goal the task is a step towards, if the app knows it.
    private var goal: Goal? { goals.goal(task.goalId) }

    /// iPad's "…": the same menu as the long press, for the pointer. Its pointer disc (28 points) keeps the same 12
    /// points from the row's edge as the box keeps from the other edge, as on the web.
    private var more: some View {
        Menu {
            menuItems
        } label: {
            Image(systemName: Icon.more)
                .font(.icon(14))
                .foregroundStyle(.ink2)
                .frame(width: 28, height: 28)
                .padding(.trailing, 12)
                .frame(height: 44)
                .accessibilityHidden(true)
                .contentShape(.interaction, Rectangle().inset(by: -4))
        }
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .contentShape(.hoverEffect, MoreTile(trailing: 12))
        .hoverEffect(.highlight)
        .accessibilityLabel("More actions")
        .accessibilityIdentifier("task.more")
    }

    /// From an earlier day: "Today →" brings it along, the bin lets it go. The bin stands in the column of the other cards'
    /// tags on iPhone, and of their "…" on iPad.
    private func bringOrDrop(wide: Bool) -> some View {
        HStack(spacing: 0) {
            DayMoveButton(label: "Today") { move(to: actions.today) }
                .accessibilityLabel("Move “\(task.title)” to today")
                .accessibilityIdentifier("task.toToday")
            Button { actions.delete(task) } label: {
                Image(systemName: "trash")
                    .font(.icon(13))
                    .foregroundStyle(.ink2)
                    .frame(width: wide ? 28 : 44, height: 44)
                    .padding(.trailing, wide ? 12 : 0)
                    .contentShape(.interaction, Rectangle().inset(by: wide ? -4 : 0))
            }
            .buttonStyle(PressableStyle())
            .contentShape(.hoverEffect, MoreTile(trailing: wide ? 12 : 8))
            .hoverEffect(.highlight)
            .accessibilityLabel("Delete “\(task.title)”")
        }
    }

    /// While the task is being edited, a check takes the place of "…": it finishes the edit (Return in the title, a
    /// tap elsewhere and dragging the list do too).
    private var finish: some View {
        Button {
            editor.endEditing(store: actions.store, focus: focus)
        } label: {
            Image(systemName: "checkmark")
                .font(.icon(13))
                .foregroundStyle(.onPrimary)
                .frame(width: 28, height: 28)
                .background(.primaryFill, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("Done editing")
        .accessibilityIdentifier("task.editDone")
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    private var menuItems: some View {
        TaskMenuItems(task: task, today: actions.today, router: router, goals: goals, toggle: toggle, edit: edit, writePart: writePart,
                      setSize: { actions.setSize(task, $0) },
                      move: move(to:),
                      delete: { actions.delete(task) })
    }

    /// VoiceOver: the menu's actions, on the row itself (the swipes add Done or Open and Tomorrow on their own; the
    /// tag is a button of its own).
    @ViewBuilder
    private var voiceOverActions: some View {
        Button("Edit", action: edit)
        if PartsChip.shows(task, card: false) {
            if let offer = Parts.offer(task), task.parts == nil {
                Button(unfolded ? "Hide the parts" : "Split into \(offer.count)", action: fold)
            } else {
                Button(unfolded ? "Hide the parts" : "Show the parts", action: fold)
            }
        }
        if !task.done, (task.parts?.count ?? 0) < Parts.most {
            Button(task.parts == nil ? "Split into parts" : "Add a part", action: writePart)
        }
        if goal != nil || !goals.active.isEmpty {
            Button("Choose a goal") { router.goalPick = GoalPick(task: task.id) }
        }
        if let goal {
            Button("Open goal") { router.openGoal(goal.id) }
        }
        if task.date != actions.today {
            Button("Move to today") { move(to: actions.today) }
        }
        if task.date != actions.nextWeek {
            Button("Move to next week") { move(to: actions.nextWeek) }
        }
        if let order, !task.done {
            if order.up { Button("Move up") { actions.nudge(task, by: -1) } }
            if order.down { Button("Move down") { actions.nudge(task, by: 1) } }
        }
        Button("Delete") { actions.delete(task) }
    }

    // MARK: Doing

    private func toggle() { editor.toggle(task, actions: actions, router: router, focus: focus) }

    private func edit() { editor.startEditing(task, field: .title(task.id), store: actions.store, focus: focus) }

    /// The row slides toward its new day first. (One for another day, sent to the day it already stands in, stays there; one
    /// from an earlier day travels up to today's.)
    private func move(to date: DayKey) {
        if let elsewhere, date == router.selected {
            elsewhere.stay()
        } else if from != nil, date == actions.today {
            actions.move(task, to: date)
        } else {
            editor.leave(task, to: date, actions: actions)
        }
    }

    /// "Split into parts" / "Add a part": the task is picked and the line for its next part opens inside it.
    private func writePart() {
        if focus.wrappedValue != nil { focus.wrappedValue = nil }
        animated(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) {
            router.selectedTask = task.id
            unfolded = true
            router.writingPart = task.id
        }
    }

    /// The first tap picks the task (and shows it whole); a tap on the picked task edits it.
    private func tap() {
        // While a new task is being written, a tap on a task's words only puts the keyboard away (its box and its
        // "…" still do what they do).
        if focus.wrappedValue == .newTitle, narrow {
            focus.wrappedValue = nil
            return
        }
        if router.selectedTask == task.id {
            edit()
        } else {
            // Whatever was being written elsewhere is kept, as a tap elsewhere keeps it on the web.
            if focus.wrappedValue != nil { focus.wrappedValue = nil }
            router.selectedTask = task.id
        }
    }

    private func cancel() -> KeyPress.Result {
        editor.cancelEditing(store: actions.store, focus: focus)
        return .handled
    }

    /// The title as it's typed: Return finishes (a title is one line), pasted line breaks become spaces.
    private var titleBinding: Binding<String> {
        Binding(
            get: { task.title },
            set: { next in
                guard next.contains("\n") else { return save(title: next) }
                if next.replacingOccurrences(of: "\n", with: "") == task.title {
                    focus.wrappedValue = nil
                } else {
                    save(title: next.replacingOccurrences(of: "\n", with: " "))
                }
            }
        )
    }

    private var notesBinding: Binding<String> {
        Binding(
            get: { task.notes },
            set: { actions.store.edit(task.id, TaskPatch(notes: $0.cut(to: TaskItem.notesMax)), debounce: true) }
        )
    }

    private func save(title: String) {
        actions.store.edit(task.id, TaskPatch(title: title.cut(to: TaskItem.titleMax)), debounce: true)
    }
}

/// A tap on a row's words: nothing changes under the finger (the row answers by being picked).
private struct RowTapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// Behind a swiped row. The web's swipes are black and white (accent-solid, primary); a swipe button's label is always
/// white, so in dark mode the black-and-white tile is a gray it can be read on.
enum SwipeTint {
    static let neutral = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark ? Tokens.ink2.light.uiColor : Tokens.primary.light.uiColor
    })
}
