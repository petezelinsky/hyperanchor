import SwiftUI

/// The day: nothing but its tasks, as cards in a column in the middle (12 points from the edges on iPhone). A new task
/// (or speaking them) starts at the top; what's left follows; what is suggested for the day, earlier days and what's done
/// fold away under it. The day's name, date, count and Focus live in the bar above (the web's `DayView`).
struct DayScreen: View {
    let user: AppUser

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(Toaster.self) private var toaster
    @Environment(AppModel.self) private var model
    @Environment(GoalStore.self) private var goals
    @Environment(HabitStore.self) private var habits
    @Environment(\.scenePhase) private var phase
    @Environment(\.narrowWindow) private var narrow

    @State private var editor = ListEditor()
    /// "From earlier days" is open, and how many of them show.
    @State private var earlierOpen = false
    @State private var earlierShown = DayEntry.firstEarlier
    /// "Suggested" folded (open unless the person folded it; remembered, as on the web).
    @State private var suggestedFolded: Bool?
    /// The week and the earlier days have been asked for (the welcome waits for both, so it never flashes).
    @State private var weekLoaded = false
    @State private var earlierLoaded = false
    /// Speak is offered only where the server can sort speech into tasks (the app's one figure for the AI).
    private var speaks: Bool { AIOffer.shared.offered }
    @State private var width: CGFloat = 0
    /// A task let go outside the open ones, in the row it landed in.
    @State private var landed: (row: DayEntry.ID, index: Int)?
    @FocusState private var focus: TaskField?

    private var today: DayKey { clock.today }
    private var day: DayKey { router.selected }
    private var actions: TaskActions { TaskActions(store: store, toaster: toaster, today: today) }
    private var wide: Bool { !narrow }

    /// First visit: a short welcome instead of an empty list (no tasks anywhere yet).
    private var showsWelcome: Bool {
        !prefs.welcomed && weekLoaded && earlierLoaded && store.tasks.isEmpty
    }

    var body: some View {
        Group {
            if showsWelcome {
                WelcomeNote(name: firstName, examples: addExamples) {
                    prefs.welcomed = true
                    openComposer(nil)
                }
            } else {
                list
            }
        }
        .background(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { old, new in editor.focusChanged(from: old, to: new, store: store, focus: $focus) }
        .onChange(of: day) { _, _ in
            editor.reset(store: store, focus: $focus)
            router.typingPart = false
            earlierOpen = false
            earlierShown = DayEntry.firstEarlier
        }
        // Tasks written some other way (Speak) end the welcome too.
        .onChange(of: showsWelcome) { was, now in if was, !now { prefs.welcomed = true } }
        .task(id: day.startOfWeek) {
            await store.load(day.startOfWeek...day.startOfWeek.adding(days: 6))
            weekLoaded = true
            noteWelcomed()
        }
        .task(id: today) {
            // Today gathers every task left open on an earlier day, however long ago.
            await store.loadEarlier(before: today)
            earlierLoaded = true
            noteWelcomed()
        }
        // What the person's history offers for the day; asked again on coming back, once what was read is no longer fresh.
        .task(id: HabitAsk(day: day, today: today, active: phase == .active)) {
            if phase == .active { await habits.read(day, today: today) }
        }
        .task { await askSpeak() }
    }

    private struct HabitAsk: Equatable {
        let day: DayKey
        let today: DayKey
        let active: Bool
    }

    // MARK: The list

    private var list: some View {
        let entries = shown(entries())
        let visible = entries.compactMap(\.visibleTaskID)
        return ScrollViewReader { proxy in
            List {
                // An open task held and dragged takes another place among them; the rows make room as it goes. The rest
                // can't be picked up, but a task may be let go over them.
                ForEach(entries) { entry in row(entry, proxy: proxy).itemProvider { entry.moves ? NSItemProvider() : nil } }
                    .onMove { from, to in place(from, before: to, in: entries) }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            // iPad: a column in the middle, as wide as the web's (744 points of rows, 24 at least on each side).
            .contentMargins(.horizontal, wide ? max(24, (width - Self.column) / 2) : 0, for: .scrollContent)
            .pageTopMargin(wide ? 12 : 4)
            .contentMargins(.bottom, wide ? 64 : 24, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            // A tap anywhere outside what's being written puts the keyboard away (what's written stays).
            .simultaneousGesture(TapGesture().onEnded { if focus == .newTitle { focus = nil } }, including: wide ? .subviews : .all)
            .modifier(ListKeyboard(tab: .day, ids: visible, editor: editor, focus: $focus, actions: actions, proxy: proxy))
            .onChange(of: router.composeRequest, initial: true) { _, _ in
                if router.takesComposeRequest(.day) { openComposer(proxy) }
            }
            // Tasks just spoken are coming in: the last of this day's is brought into view.
            .onChange(of: store.landing) { _, landing in
                guard landing, let last = visible.last(where: { store.arriving[$0] != nil }) else { return }
                withAnimation(TaskActions.motion(Motion.settle)) { proxy.scrollTo(last, anchor: .bottom) }
            }
            .showsOpenedCards(proxy)
            // Each day is a list of its own (it starts at the top, and rows never shuffle over from the day before).
            .id(day)
            .keepsLandingInView(writing: writing, day: day, open: store.tasks(on: day).count { !$0.done }, proxy)
            // iPhone: new tasks are written at the bottom, where the thumb is; the list scrolls under the bar.
            // While a task in the list is being edited the bar steps aside, so the keyboard sits right under the list.
            .bottomBar {
                if !wide && !editingInList {
                    ComposerBar(focus: $focus, speaks: speaks) { addAtEnd($0, size: $1) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(TaskActions.motion(Motion.out(Tokens.Motion.fast)), value: editingInList)
        }
    }

    /// A task's words are being edited in place, or a part's written. Read from what keeps the edit, never from the
    /// keyboard's focus: a field that goes with the focus still on it would leave the bar away for good.
    private var editingInList: Bool { editor.editing != nil || router.writingPart != nil || router.typingPart }

    /// iPhone: a new task is being written in the bar.
    private var writing: Bool { !wide && focus == .newTitle }

    /// The column's width on iPad (the web's 792 less its padding).
    static let column: CGFloat = 744

    private var column: CGFloat { wide ? Self.column : .infinity }

    @ViewBuilder
    private func row(_ entry: DayEntry, proxy: ScrollViewProxy) -> some View {
        switch entry.kind {
        case .leftOpen(let open):
            DayLeftOpenNotice(count: open.count) { actions.moveToToday(open) }
        case .newTask:
            if editor.composerDay == day {
                ComposerRow(
                    title: Binding(get: { editor.newTitle }, set: { editor.newTitle = $0 }),
                    notes: Binding(get: { editor.newNotes }, set: { editor.newNotes = $0 }),
                    focus: $focus,
                    run: editor.composerRun,
                    cancel: { editor.cancelComposer(focus: $focus) }
                ) {
                    editor.submitComposer(store: store, keepOpen: true, focus: $focus)
                }
            } else {
                DayNewTaskRow(speaks: speaks) { openComposer(proxy) }
            }
        case .task(let task, let order):
            EditableTaskRow(task: task, editor: editor, focus: $focus, actions: actions,
                            order: order.map { (up: $0.up, down: $0.down) })
        case .landing(let open):
            LandingRoom(open: open)
        case .cleared(let words):
            DayClearedLine(words: words)
        case .fold(let fold, let count, let open):
            DayFoldRow(label: fold.label, count: count, open: open, identifier: fold.identifier, toggle: { toggle(fold) },
                       addAll: fold.isSuggested && open && count > 1 ? { add(offers) } : nil)
        case .offer(let offer, let place):
            DayOfferRow(offer: offer, goal: goals.goal(offer.goalId), place: place) {
                add([offer])
            } pass: {
                actions.pass(offer, on: day, goals: goals, habits: habits)
            }
        case .earlierHead(let carried):
            DayEarlierHead(count: carried.count) { actions.moveToToday(carried) }
        case .earlier(let task):
            DayEarlierRow(task: task, today: today, foot: entry.foot) {
                editor.toggle(task, actions: actions, focus: $focus)
            } bring: {
                actions.move(task, to: today)
            } delete: {
                actions.delete(task)
            }
        case .more(let count):
            DayShowMore(count: count) {
                withAnimation(TaskActions.motion(Motion.out())) { earlierShown += DayEntry.moreEarlier }
            }
        }
    }

    // MARK: What the list shows

    /// The day's rows, top to bottom (`DayView` and `TaskTable` on the web).
    private func entries() -> [DayEntry] {
        let stored = store.tasks(on: day)
        // Tasks on their way to another day stay a moment longer, where they were.
        let here = Set(stored.map(\.id))
        let settling = editor.settling
        return DayEntry.rows(DayEntry.Input(
            day: day,
            today: today,
            stored: stored,
            leaving: editor.leaving.values.map(\.task).filter { $0.date == day && !here.contains($0.id) },
            settling: settling,
            newTaskRow: wide,
            landing: wide ? nil : writing,
            composing: editor.composerDay == day,
            offers: offers,
            offersOpen: !isSuggestedFolded,
            carried: day == today
                ? DayEntry.earlier(open: store.openBefore(today),
                                   ticked: settling.compactMap { store.task($0) }.filter { $0.date < today })
                : [],
            earlierOpen: earlierOpen,
            earlierShown: earlierShown,
            doneOpen: prefs.completedExpanded
        ))
    }

    /// What the day could also hold: a step for each goal, then what the person usually does on a day like it.
    private var offers: [DayOffer] {
        let steps = DayEntry.steps(goals.steps, of: goals.goals, on: day, today: today, offered: AIOffer.shared.offered,
                                   rested: habits.resting(today))
        let kept = habits.offers(on: day, today: today, stored: store.tasks(on: day), steps: steps, open: Set(goals.active.map(\.id)))
        return steps.map(DayOffer.step) + kept.map(DayOffer.habit)
    }

    // MARK: Doing

    /// Only what is still on offer: a second tap on a line that is on its way out adds nothing.
    private func add(_ list: [DayOffer]) {
        let now = Set(offers.map(\.id))
        actions.add(list.filter { now.contains($0.id) }, to: day, goals: goals, habits: habits)
    }

    private func openComposer(_ proxy: ScrollViewProxy?) {
        router.selectedTask = nil
        guard wide else {
            // iPhone: the bar at the bottom takes the keyboard.
            editor.finishEditing(store: store)
            Task { focus = .newTitle }
            return
        }
        editor.openComposer(on: day, store: store, focus: $focus)
        withAnimation(TaskActions.motion(Motion.settle)) { proxy?.scrollTo("new", anchor: .top) }
    }

    /// iPhone: Return in the bar adds the task at the end of the day's open tasks (a run keeps the order it was written
    /// in), with its size, in the place kept for it just above the bar; the place moves on for the next one.
    private func addAtEnd(_ title: String, size: SizeChange?) {
        let last = store.openInOrder(on: day).last
        store.create(title: title, date: day, position: TaskSorting.placeBetween(last, nil), size: size?.size, sizeBy: size?.by ?? .me,
                     split: SizeGuesser.shared.takenSplit)
    }

    /// Folds open and close by height, as the web's lists do (240 ms; easing out to open, in to close).
    private func toggle(_ fold: DayEntry.Fold) {
        router.selectedTask = nil
        switch fold {
        case .earlier:
            let opening = !earlierOpen
            withAnimation(TaskActions.motion(opening ? Motion.out() : Motion.in(Tokens.Motion.base))) {
                earlierOpen = opening
                if !opening { earlierShown = DayEntry.firstEarlier }
            }
        case .done:
            let opening = !prefs.completedExpanded
            withAnimation(TaskActions.motion(opening ? Motion.out() : Motion.in(Tokens.Motion.base))) {
                prefs.completedExpanded = opening
            }
        case .suggested:
            let folding = !isSuggestedFolded
            withAnimation(TaskActions.motion(folding ? Motion.in(Tokens.Motion.base) : Motion.out())) {
                suggestedFolded = folding
            }
            foldsDefaults.set(folding, forKey: Self.suggestedFoldedKey)
        }
    }

    private var isSuggestedFolded: Bool { suggestedFolded ?? foldsDefaults.bool(forKey: Self.suggestedFoldedKey) }

    /// Where the folds' state is kept: the app's settings (the UI tests' own, wiped at each launch).
    private var foldsDefaults: UserDefaults {
        model.launch.uiTest ? UserDefaults(suiteName: "app.hyperanchor.uitest") ?? .standard : .standard
    }

    private static let suggestedFoldedKey = "suggestedFolded"

    /// A drag within the day: the task takes the place it was let go in among the day's open tasks (the last one, let go
    /// anywhere below them). Back where it was, nothing happened.
    private func place(_ from: IndexSet, before index: Int, in entries: [DayEntry]) {
        guard let row = from.first, case .task(let moved, _) = entries[row].kind,
              let task = store.task(moved.id), !task.done, task.date == day else { return }
        func open(before end: Int) -> Int {
            entries.prefix(end).count { entry in
                guard case .task(let other, _) = entry.kind else { return false }
                return !other.done && other.id != task.id
            }
        }
        let at = open(before: index)
        if at != open(before: row) { actions.place(task, on: day, at: at) }
        // The list sets the row down where it made room. Outside the open tasks (under a head, say) it lies there until
        // that is over, and then goes to its own place.
        let down = index > row ? index - 1 : index
        guard self.entries().firstIndex(where: { $0.id == entries[row].id }) != down else { return }
        landed = (entries[row].id, down)
        Task {
            try? await Task.sleep(for: .seconds(Self.settingDown))
            withAnimation(TaskActions.motion(Motion.settle)) { landed = nil }
        }
    }

    /// How long the system takes to set a dragged row down.
    private static let settingDown: TimeInterval = 1

    private func shown(_ entries: [DayEntry]) -> [DayEntry] {
        guard let landed, let at = entries.firstIndex(where: { $0.id == landed.row }) else { return entries }
        var rows = entries
        let row = rows.remove(at: at)
        rows.insert(row, at: min(landed.index, rows.count))
        return rows
    }

    /// The welcome's examples, on today (for a touch screen: tap, swipe, focus).
    private func addExamples() {
        let titles = [
            "Tick this off: tap the circle, or swipe right",
            "Swipe me left to move me to tomorrow",
            "Tap the focus button to do one thing at a time",
        ]
        let now = (Date.now.timeIntervalSince1970 * 1000).rounded()
        withAnimation(TaskActions.motion(Motion.out())) {
            for (i, title) in titles.enumerated() { store.create(title: title, date: today, position: now + Double(i)) }
            prefs.welcomed = true
        }
        Haptics.add()
    }

    /// Someone with tasks has nothing to be welcomed to.
    private func noteWelcomed() {
        if !prefs.welcomed, weekLoaded, earlierLoaded, !store.tasks.isEmpty { prefs.welcomed = true }
    }

    private var firstName: String {
        user.name.split(separator: " ").first.map(String.init) ?? "there"
    }

    /// Asks the server what it offers, unless it said so a moment ago.
    private func askSpeak() async {
        await AIOffer.shared.refreshIfStale(model.session.backend)
    }
}


/// One row of the day's list.
struct DayEntry: Identifiable {
    enum Kind {
        /// A past day: "2 left open on this day", with the way to bring them along.
        case leftOpen([TaskItem])
        /// "New task", or the new task being written.
        case newTask
        /// A task; its place in My order when it can move up or down.
        case task(TaskItem, Order?)
        /// iPhone: where a task written in the bar at the bottom will land.
        case landing(open: Bool)
        /// One quiet sentence where nothing is left.
        case cleared(String)
        case fold(Fold, count: Int, open: Bool)
        /// Something the day could also hold, and its place in the group.
        case offer(DayOffer, GroupOutline.Place)
        /// The earlier days' first line, with "Move all to today".
        case earlierHead([TaskItem])
        case earlier(TaskItem)
        /// "Show 40 more".
        case more(Int)
    }

    enum Fold {
        /// "Suggested for today": its words name the day.
        case suggested(String)
        case earlier, done

        var isSuggested: Bool { if case .suggested = self { true } else { false } }

        var label: String {
            switch self {
            case .suggested(let words): words
            case .earlier: "From earlier days"
            case .done: "Done"
            }
        }

        var identifier: String {
            switch self {
            case .suggested: "fold.suggested"
            case .earlier: "fold.earlier"
            case .done: "fold.done"
            }
        }
    }

    struct Order {
        let up: Bool
        let down: Bool
    }

    /// How many tasks from earlier days show at first, and how many more each "Show more" adds.
    static let firstEarlier = 12
    static let moreEarlier = 40

    let id: String
    let kind: Kind
    /// The last card of the earlier days' list: the fold's space under it.
    var foot = false

    /// A task the keyboard's ↑ ↓ go through (the list's own rows, not the earlier days').
    var visibleTaskID: String? {
        if case .task(let task, _) = kind { task.id } else { nil }
    }

    /// An open task with others to trade places with: it can be held and dragged.
    var moves: Bool {
        if case .task(_, let order?) = kind { order.up || order.down } else { false }
    }
}

extension DayEntry {
    /// What decides the day's rows.
    struct Input {
        var day: DayKey
        var today: DayKey
        /// The day's tasks, as the store has them.
        var stored: [TaskItem]
        /// Tasks on their way to another day, still shown where they were.
        var leaving: [TaskItem] = []
        /// Tasks just ticked: they stay with what's left while the tick plays.
        var settling: Set<String> = []
        /// "New task" at the top (iPad, as the web); iPhone writes new tasks in the bar at the bottom.
        var newTaskRow = true
        /// The place a new task lands in, after what's left (iPhone), and whether it's open (one is being written).
        var landing: Bool?
        var composing = false
        /// What the day could also hold, and whether it shows.
        var offers: [DayOffer] = []
        var offersOpen = true
        /// Today: every task still open from an earlier day, in the order shown (`earlier(open:ticked:)`).
        var carried: [TaskItem] = []
        var earlierOpen = false
        var earlierShown = DayEntry.firstEarlier
        var doneOpen = true
    }

    /// The day's rows, top to bottom: what's left open on a past day; "New task"; what's left (or one sentence when
    /// nothing is); what is suggested for the day; today's tasks from earlier days, folded; what's done, folded.
    static func rows(_ input: Input) -> [DayEntry] {
        let day = input.day, today = input.today
        let past = day < today
        let isToday = day == today
        let sorted = TaskSorting.inOrder(input.stored + input.leaving)
        let open = sorted.filter { !$0.done || input.settling.contains($0.id) }
        let done = sorted.filter { $0.done && !input.settling.contains($0.id) }
        let leavingIDs = Set(input.leaving.map(\.id))

        var out: [DayEntry] = []
        let leftOpen = input.stored.filter { !$0.done }
        if past, !leftOpen.isEmpty { out.append(DayEntry(id: "left-open", kind: .leftOpen(leftOpen))) }

        if input.newTaskRow { out.append(DayEntry(id: "new", kind: .newTask)) }

        // A task can go one place up or down among the open ones (not while its tick plays).
        let reorderable = open.filter { !$0.done && !leavingIDs.contains($0.id) }
        for task in open {
            var order: Order?
            if let at = reorderable.firstIndex(where: { $0.id == task.id }) {
                order = Order(up: at > 0, down: at < reorderable.count - 1)
            }
            out.append(DayEntry(id: task.id, kind: .task(task, order)))
        }

        if open.isEmpty, !input.composing {
            let words = input.stored.isEmpty
                ? past ? "Nothing was planned." : isToday ? "Nothing planned yet." : "Nothing planned for \(Dates.dayName(day)) yet."
                : isToday ? "All done for today." : "Everything on this day is done."
            out.append(DayEntry(id: "cleared", kind: .cleared(words)))
        }
        if let writing = input.landing { out.append(DayEntry(id: LandingRoom.id, kind: .landing(open: writing))) }

        if !input.offers.isEmpty {
            let words = isToday ? "Suggested for today" : day == today.adding(days: 1) ? "Suggested for tomorrow" : "Suggested for this day"
            out.append(DayEntry(id: "fold.suggested", kind: .fold(.suggested(words), count: input.offers.count, open: input.offersOpen)))
            if input.offersOpen {
                for (i, offer) in input.offers.enumerated() {
                    let place = GroupOutline.Place(first: i == 0, last: i == input.offers.count - 1)
                    out.append(DayEntry(id: "offer.\(offer.id)", kind: .offer(offer, place)))
                }
            }
        }

        let carried = isToday ? input.carried : []
        if !carried.isEmpty {
            out.append(DayEntry(id: "fold.earlier", kind: .fold(.earlier, count: carried.count, open: input.earlierOpen)))
            if input.earlierOpen {
                out.append(DayEntry(id: "earlier.head", kind: .earlierHead(carried)))
                let shown = Array(carried.prefix(input.earlierShown))
                let more = carried.count - shown.count
                for (i, task) in shown.enumerated() {
                    out.append(DayEntry(id: task.id, kind: .earlier(task), foot: i == shown.count - 1 && more == 0))
                }
                if more > 0 { out.append(DayEntry(id: "earlier.more", kind: .more(min(moreEarlier, more)))) }
            }
        }

        if !done.isEmpty {
            out.append(DayEntry(id: "fold.done", kind: .fold(.done, count: done.count, open: input.doneOpen)))
            if input.doneOpen {
                for task in done {
                    out.append(DayEntry(id: task.id, kind: .task(task, nil)))
                }
            }
        }
        return out
    }

    /// What the goals suggest for `day` (`suggested` and `offered` on the web): the steps of the open goals with "Plan
    /// with AI" on, where the server offers the AI — today all of this week's still on offer (those meant for days gone
    /// by too), another day its own.
    /// One step for a goal, never the whole week at once (`stepsToOffer` on the web): today the goal's step for today;
    /// with none, the latest from the days gone by that wasn't taken (it's today's now); with none of those either, the
    /// nearest one ahead. A goal whose step was added or waved away today rests until tomorrow (`rested`). A day ahead
    /// offers its own steps; a day gone by, none. Only the open goals with "Plan with AI" on.
    static func steps(_ steps: [GoalStep], of goals: [Goal], on day: DayKey, today: DayKey, offered: Bool,
                      rested: Set<String> = []) -> [GoalStep] {
        guard offered, day >= today else { return [] }
        let planned = Set(goals.filter { $0.ai && !$0.reached }.map(\.id))
        var pick: [String: GoalStep] = [:]
        // Stable by day, as the web's sort keeps the order it was given within a day.
        let byDay = steps.enumerated().sorted { $0.element.day != $1.element.day ? $0.element.day < $1.element.day : $0.offset < $1.offset }.map(\.element)
        for s in byDay where planned.contains(s.goalId) {
            let had = pick[s.goalId]
            if day > today {
                if s.day == day, had == nil { pick[s.goalId] = s }
            } else if rested.contains(s.goalId) {
                continue
            } else if s.day <= today {
                // The days go in order: each later step of the days gone by replaces the one before, and today's those.
                if had == nil || had!.day < today { pick[s.goalId] = s }
            } else if had == nil {
                pick[s.goalId] = s
            }
        }
        return byDay.filter { pick[$0.goalId]?.id == $0.id }
    }

    /// Every task left open on an earlier day (and one just ticked there, while its tick plays): the most recent day
    /// first, and within a day in the order they were added (`carried` on the web).
    static func earlier(open: [TaskItem], ticked: [TaskItem]) -> [TaskItem] {
        let listed = Set(open.map(\.id))
        let all = open + ticked.filter { !listed.contains($0.id) }
        return all.sorted { $0.date != $1.date ? $0.date > $1.date : TaskSorting.addedBefore($0, $1) }
    }
}
