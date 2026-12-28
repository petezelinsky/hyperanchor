import SwiftUI

/// The day: nothing but its tasks, as cards in a column in the middle (16 points from the edges on iPhone). A new task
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
    @Environment(SpeakModel.self) private var speak
    @Environment(\.scenePhase) private var phase
    @Environment(\.narrowWindow) private var narrow

    @State private var editor = ListEditor()
    /// The week and the earlier days have been asked for (the welcome waits for both, so it never flashes).
    @State private var weekLoaded = false
    @State private var earlierLoaded = false
    /// Speak is offered only where the server can sort speech into tasks (the app's one figure for the AI).
    private var speaks: Bool { AIOffer.shared.offered }
    @State private var width: CGFloat = 0
    /// How high the list is, between the bars; and now, with the keyboard up or without it.
    @State private var height: CGFloat = 0
    @State private var room: CGFloat = 0
    @State private var greeting = Greeting()
    @Environment(\.launched) private var launched
    @State private var drag = DayDrag()
    @FocusState private var focus: TaskField?

    private var today: DayKey { clock.today }
    private var day: DayKey { router.selected }
    private var actions: TaskActions { TaskActions(store: store, toaster: toaster, today: today, page: day) }
    private var wide: Bool { !narrow }

    /// First visit: the agent and something to begin with instead of an empty list (no tasks anywhere yet).
    private var showsWelcome: Bool {
        !prefs.welcomed && weekLoaded && earlierLoaded && store.knows(day...day) && store.tasks.isEmpty && spoken == nil
    }

    /// A done task opened from somewhere else (a day's window over Month) is in sight: the group it lies in is open.
    private var pickedDone: String? {
        guard let id = router.selectedTask, let task = store.task(id), task.done, task.date == day, !editor.settling.contains(id) else { return nil }
        return DayEntry.Fold.done.identifier
    }

    /// What was just said into this day (Speak).
    private var spoken: Spoken? { speak.spoken?.day == day ? speak.spoken : nil }

    var body: some View {
        list
        .background(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { old, new in editor.focusChanged(from: old, to: new, store: store, focus: $focus) }
        .onChange(of: editor.editing) { _, id in speak.editing = id }
        .onChange(of: day) { _, _ in
            editor.reset(store: store, focus: $focus)
            router.stopTypingPart()
            router.places.group = pickedDone
        }
        .onChange(of: router.selectedTask, initial: true) { _, _ in if let group = pickedDone { router.places.group = group } }
        .onDisappear { editor.reset(store: store, focus: $focus) }
        // Tasks written some other way (Speak) end the welcome too.
        .onChange(of: showsWelcome, initial: true) { was, now in
            if now {
                FirstSteps.shared.begin()
                greeting.begin()
            } else if was {
                prefs.welcomed = true
                greeting.leave(seen: !speak.covers && (focus == nil || !wide))
            }
        }
        .task(id: launched && greeting.there) { if launched, greeting.there { await greeting.call() } }
        .onChange(of: router.selectedTask) { _, open in if open != nil { FirstSteps.shared.did(.open) } }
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
        // What the person's calendars have in the week on screen; read again when one changes, and on coming back.
        .task(id: CalendarAsk(week: day.startOfWeek, on: prefs.calendar && model.calendar.permission == .allowed, changes: model.calendar.changes,
                              hidden: prefs.calendarsHidden, active: phase == .active)) {
            guard prefs.calendar, phase == .active else { return }
            model.calendar.look()
            await model.calendar.read(day.startOfWeek...day.startOfWeek.adding(days: 6), without: Set(prefs.calendarsHidden))
        }
        .task { await askSpeak() }
    }

    private struct CalendarAsk: Equatable {
        let week: DayKey
        let on: Bool
        let changes: Int
        let hidden: [String]
        let active: Bool
    }

    private struct HabitAsk: Equatable {
        let day: DayKey
        let today: DayKey
        let active: Bool
    }

    // MARK: The list

    private var list: some View {
        let entries = drag.shown(entries())
        let visible = entries.compactMap(\.visibleTaskID)
        let quiet = writing ? DayEntry.underTasks(entries) : []
        return ScrollViewReader { proxy in
            List {
                // An open task held and dragged takes another place among them; the rows make room as it goes. The rest
                // can't be picked up, but a task may be let go over them.
                ForEach(entries) { entry in
                    row(entry, proxy: proxy)
                        .modifier(StandsAside(on: quiet.contains(entry.id)))
                        .itemProvider { entry.moves ? NSItemProvider() : nil }
                }
                    .onMove { from, to in if let row = from.first { place(row, before: to, in: entries) } }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .background { ListStart(list: .page(.day), page: day) }
            .background { FaceInFlight(greeting: greeting) }
            // The task that was opened closes at a tap beside the tasks.
            .background {
                TapBeside {
                    if focus != nil { focus = nil }
                    router.stopTypingPart()
                    router.selectedTask = nil
                }
            }
            // iPad: a column in the middle, as wide as the web's (744 points of rows, 24 at least on each side).
            .contentMargins(.horizontal, wide ? max(24, (width - Self.column) / 2) : 0, for: .scrollContent)
            .pageTopMargin(wide ? 12 : 8)
            .onRoom { size, moves in
                height = max(height, size.height)
                withAnimation(moves && greeting.there ? TaskActions.motion(Motion.settle) : nil) { room = size.height }
            }
            .contentMargins(.bottom, wide ? 64 : 24, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            // A tap anywhere outside what's being written puts the keyboard away (what's written stays).
            .simultaneousGesture(TapGesture().onEnded { if focus == .newTitle { focus = nil } }, including: wide ? .subviews : .all)
            .modifier(ListKeyboard(tab: .day, ids: visible, editor: editor, focus: $focus, actions: actions, proxy: proxy))
            .onChange(of: router.composeRequest, initial: true) { _, _ in
                if router.takesComposeRequest(.day) { openComposer(proxy) }
            }
            // Each day is a list of its own (it starts at the top, and rows never shuffle over from the day before).
            .id(day)
            .keepsLandingInView(writing: writing, day: day, open: store.tasks(on: day).count { !$0.done }, proxy)
            // What was just said leads the list: behind Speak's screen it goes to its top, where they come into sight.
            .onChange(of: speak.covers ? spoken?.ids.first : nil) { _, first in
                if let first { proxy.scrollTo(first, anchor: .center) }
            }
            // iPhone: new tasks are written at the bottom, where the thumb is; the list scrolls under the bar.
            // While a task in the list is being edited the bar steps aside, so the keyboard sits right under the list.
            .bottomBar(away: wide || editingInList) {
                ComposerBar(focus: $focus, speaks: speaks, calls: greeting.calls) { addAtEnd($0, size: $1) }
            }
        }
    }

    /// A task's words are being edited in place, or a part's written. Read from what keeps the edit, never from the
    /// keyboard's focus: a field that goes with the focus still on it would leave the bar away for good.
    private var editingInList: Bool { editor.editing != nil || router.writingPart != nil || router.typingPart != nil }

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
                    day: day,
                    once: Binding(get: { editor.once }, set: { editor.once = $0 }),
                    focus: $focus,
                    run: editor.composerRun,
                    cancel: { editor.cancelComposer(focus: $focus) }
                ) {
                    if let often = editor.submitComposer(store: store, keepOpen: true, focus: $focus) { toaster.show(often.said(from: day, today: today)) }
                }
            } else {
                DayNewTaskRow(speaks: speaks) { openComposer(proxy) }
            }
        case .events(let events):
            DayEvents(events: events, isToday: day == today)
        case .hello:
            Group {
                AgentHead(words: .init(lead: firstName.map { tr("Hi, {name}.", ["name": $0]) } ?? tr("Hi."), says: tr("What’s on your mind today?"),
                                       note: tight || offersNothing ? tr("Write it below, or say it.") : tr("Write it, say it, or start with one of these.")),
                          look: writing ? .field : .down, size: AgentHead.greets(writing ? room : height), page: .tasks, leaves: greeting.leaves) { if !greeting.leaves { greeting.from = $0 } }
            }
            // (Its words go where they stand, whatever room is made under them.)
            .growsInList(least: helloHeight(leaves: greeting.leaves), middle: helloHeight(leaves: false))
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        case .lesson(let lesson):
            LessonRow(lesson: lesson, today: today, waits: greeting.flight != nil) { greeting.to = $0 } act: { act(on: lesson) }
                .onDisappear { greeting.to = nil }
        case .task(let task, let order):
            EditableTaskRow(task: task, editor: editor, focus: $focus, actions: actions,
                            order: order.map { (up: $0.up, down: $0.down) },
                            elsewhere: task.date == day || entry.from != nil ? nil
                                : (DayEntry.words(for: task.date, today: today), { stay(task) }),
                            sizeComes: prefs.sizeGuesses && spoken?.ids.contains(task.id) == true,
                            from: entry.from, foot: entry.foot, shelf: entry.shelf)
                .modifier(LessonShown(lesson: shown(on: task)))
        case .landing(let open, let groups):
            LandingRoom(open: open, least: groups ? DayGroups.over : 0)
        case .cleared(let words):
            DayClearedLine(words: words)
        case .fold:
            // (In one line with the others: `DayEntry.gathered`.)
            EmptyView()
        case .groups(let groups):
            DayGroups(groups: groups) { toggle($0) }
        case .whole(let fold):
            if let whole = whole(of: fold) { DayWhole(whole: whole) }
        case .offer(let offer):
            DayOfferRow(offer: offer, goal: goals.goal(offer.goalId)) {
                if case .start = offer { actions.add([offer], to: day, goals: goals, habits: habits) } else { add([offer]) }
            } pass: {
                actions.pass(offer, on: day, goals: goals, habits: habits)
            }
            .modifier(Comes(offer: offer))
        case .more(let count):
            DayShowMore(count: count) {
                withAnimation(TaskActions.motion(Motion.out())) { router.places.earlierShown += DayEntry.moreEarlier }
            }
        }
    }

    // MARK: What the list shows

    /// The day's rows, top to bottom (`DayView` and `TaskTable` on the web).
    private func entries() -> [DayEntry] {
        let stored = store.tasks(on: day)
        let group = router.places.group
        let rows = DayEntry.rows(DayEntry.Input(
            day: day,
            today: today,
            stored: stored,
            leaving: editor.leaving(day, besides: stored),
            settling: editor.settling,
            said: spoken?.ids ?? [],
            guests: guests,
            talking: spoken != nil && speak.busy,
            newTaskRow: wide,
            landing: wide ? nil : writing,
            composing: editor.composerDay == day,
            events: prefs.calendar ? model.calendar.days[day] ?? [] : [],
            offers: offers,
            offersOpen: group == DayEntry.Fold.suggested("").identifier,
            carried: carried,
            earlierOpen: group == DayEntry.Fold.earlier.identifier,
            earlierShown: router.places.earlierShown,
            doneOpen: group == DayEntry.Fold.done.identifier,
            read: store.knows(day...day) && (day != today || store.knowsEarlier || earlierLoaded),
            offline: store.trouble == .offline
        ))
        return led(DayEntry.gathered(rows))
    }

    // MARK: The first visit

    /// The agent's hello with something to begin with; later, under the tasks, what is left of that, and what it tells.
    private func led(_ rows: [DayEntry]) -> [DayEntry] {
        let first = FirstSteps.shared
        guard showsWelcome || greeting.there || (first.on && day == today && spoken == nil) else { return rows }
        // (Where nothing is planned the greeting says so in its own way, and what is written takes its place.)
        var out = rows.filter {
            switch $0.kind {
            // (And with something still on offer the day isn't done.)
            case .cleared: !showsWelcome && !greeting.there && first.starts.isEmpty
            case .landing: !showsWelcome && !greeting.there
            default: true
            }
        }
        for start in tight ? [] : first.starts {
            let row = DayEntry(id: start.id, kind: .offer(.start(start)))
            let open = out.indices.filter { if case .task(let task, _) = out[$0].kind { (!task.done || editor.settling.contains(task.id)) && out[$0].from == nil } else { false } }
            let under = open.last ?? out.firstIndex { if case .newTask = $0.kind { true } else { false } }
            let over = open.first { if case .task(let task, _) = out[$0].kind { TaskSorting.place(of: task) > start.place } else { false } }
            // (Those still on offer stand among those taken, in the order they came in.)
            let last = out.lastIndex { if case .offer(.start(let other)) = $0.kind { other.place < start.place } else { false } }
            out.insert(row, at: over ?? max(under.map { $0 + 1 } ?? 0, last.map { $0 + 1 } ?? 0))
        }
        if showsWelcome || greeting.there {
            let at = out.firstIndex { if case .newTask = $0.kind { true } else { false } }.map { $0 + 1 } ?? 0
            out.insert(DayEntry(id: "hello", kind: .hello), at: at)
        }
        guard !showsWelcome else { return out }
        if !writing, let lesson { out.append(DayEntry(id: "lesson", kind: .lesson(lesson))) }
        return out
    }

    private var lesson: FirstSteps.Lesson? {
        let toDo = store.tasks(on: today).contains { !$0.done }
        return FirstSteps.shared.lesson(on: today) { lesson in
            switch lesson {
            case .tick, .move, .open: toDo
            case .goal: goals.ready
            case .agent: AIOffer.shared.offered
            }
        }
    }

    /// What the agent has just spoken of is shown on the first task there is.
    private func shown(on task: TaskItem) -> FirstSteps.Lesson? {
        guard FirstSteps.shared.on, day == today, !greeting.there, !writing, !editingInList, router.selectedTask == nil, let lesson, lesson == .tick || lesson == .move,
              store.openInOrder(on: today).first?.id == task.id else { return nil }
        return lesson
    }

    private func act(on lesson: FirstSteps.Lesson) {
        switch lesson {
        case .goal: router.open(.goals)
        case .agent: router.open(.agent)
        case .tick, .move, .open: break
        }
    }

    /// The agent has the room over what it offers, which stands within the thumb's reach.
    private func helloHeight(leaves: Bool) -> CGFloat {
        // (What was written in the field comes up right over it, and then goes to its place.)
        let under: CGFloat = writing && leaves ? 1 : tight || offersNothing ? 0 : 3
        return max(Self.hello, (writing ? room : wide ? min(height, 700) : height) - 8 - under * (TaskCard.line + TaskCard.gap) - (wide ? 160 : 22))
    }

    /// All of it was swept aside. (With the first task it goes too, and the greeting right after it.)
    private var offersNothing: Bool { showsWelcome && FirstSteps.shared.starts.isEmpty }

    /// The least the agent takes with its words.
    private static let hello: CGFloat = 205

    /// On a small phone the keyboard leaves no room for the agent and for what it offers: the cards are back once it is gone.
    private var tight: Bool {
        greeting.there && writing && room < Self.hello + 16 + 3 * (TaskCard.line + TaskCard.gap)
    }

    /// What someone new can begin with comes a card after the other, as it is named.
    private struct Comes: ViewModifier {
        let offer: DayOffer

        func body(content: Content) -> some View {
            if case .start(let start) = offer {
                content.modifier(AgentHead.ComesIn(page: .tasks, after: 1.06 + start.place.truncatingRemainder(dividingBy: 1) + Double(at(start)) * 0.09))
            } else {
                content
            }
        }

        private func at(_ start: FirstSteps.Start) -> Int { FirstSteps.shared.starts.firstIndex(of: start) ?? 0 }
    }

    /// Today: every task left open on an earlier day, with those on their way out from there.
    private var carried: [TaskItem] {
        guard day == today else { return [] }
        let going = editor.settling.compactMap { store.task($0) } + editor.leaving.values.map(\.task)
        return DayEntry.earlier(open: store.openBefore(today), going: going.filter { $0.date < today })
    }

    /// Tasks just said here that are for other days: they are there the next time the list comes on. (One the person sends to
    /// another day themselves leaves at once.)
    private var guests: [TaskItem] {
        (spoken?.ids ?? []).compactMap { id in
            guard let task = editor.leaving[id]?.task ?? store.task(id), task.date != day else { return nil }
            return editor.leaving[id] != nil || speak.put(task) ? task : nil
        }
    }

    /// What the day could also hold: a step for each goal, then what the person usually does on a day like it.
    private var offers: [DayOffer] {
        let steps = DayEntry.steps(goals.steps, of: goals.goals, on: day, today: today, offered: AIOffer.shared.offered,
                                   rested: habits.resting(today))
        let kept = habits.offers(on: day, today: today, stored: store.tasks(on: day), steps: steps, open: Set(goals.active.map(\.id)))
        return steps.map(DayOffer.step) + kept.map(DayOffer.habit)
    }

    // MARK: Doing

    /// What can be done with all of a group at once.
    private func whole(of fold: DayEntry.Fold) -> DayWhole.Whole? {
        switch fold {
        case .suggested: .add { add(offers) }
        case .earlier: .move { actions.moveToToday(DayEntry.earlier(open: store.openBefore(today))) }
        case .done: nil
        }
    }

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
        FirstSteps.shared.ownWords()
        let last = store.openInOrder(on: day).last
        let task = store.create(title: title, date: day, position: TaskSorting.placeBetween(last, nil), size: size?.size,
                                sizeBy: size?.by ?? .me, split: SizeGuesser.shared.takenSplit)
        store.rememberAdded([task.id])
    }

    /// The groups open and close by height, as the web's lists do (240 ms; easing out to open, in to close), one at a time.
    private func toggle(_ fold: DayEntry.Fold) {
        router.selectedTask = nil
        let opening = router.places.group != fold.identifier
        withAnimation(TaskActions.motion(opening ? Motion.out() : Motion.in(Tokens.Motion.base))) {
            router.places.group = opening ? fold.identifier : nil
            router.places.earlierShown = DayEntry.firstEarlier
        }
    }

    /// A drag within the day (`DayDrag`). Among what was just said, the task stands where it was put.
    private func place(_ row: Int, before index: Int, in entries: [DayEntry]) {
        guard case .task(let moved, _) = entries[row].kind, store.task(moved.id)?.done == false else { return }
        speak.moved(moved.id, before: entries.dropFirst(index).lazy.filter { $0.from == nil }.compactMap(\.visibleTaskID).first { $0 != moved.id })
        drag.place(row, before: index, in: entries, on: day, actions) { self.entries() }
    }

    /// What was just said for another day is for this one after all: it stays where it stands.
    private func stay(_ task: TaskItem) {
        let entries = entries()
        guard let at = entries.firstIndex(where: { $0.id == task.id }) else { return }
        animated(TaskActions.motion(Motion.settle)) { place(at, before: at, in: entries) }
    }

    /// Someone with tasks has nothing to be welcomed to.
    private func noteWelcomed() {
        if !prefs.welcomed, weekLoaded, earlierLoaded, !store.tasks.isEmpty { prefs.welcomed = true }
    }

    /// What to call the person, if a name is known (an address in its place isn't one).
    private var firstName: String? {
        user.name.contains("@") ? nil : user.name.split(separator: " ").first.map(String.init)
    }

    /// Asks the server what it offers, unless it said so a moment ago.
    private func askSpeak() async {
        await AIOffer.shared.refreshIfStale(model.session.backend)
    }
}
