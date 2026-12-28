import SwiftUI

/// iPhone: the month as numbers (dark where something is still to do), and under it the chosen day as its own page has it:
/// the way into it, how much is done, and its tasks with everything that can be done to them there. New tasks are written
/// in the bar at the bottom, as in Day, and go to the chosen day; picking another day while writing keeps the keyboard. A
/// sideways swipe on the numbers turns the month.
struct MonthNumbersPage: View {
    let month: DayKey

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(Preferences.self) private var prefs
    @Environment(SpeakModel.self) private var speak
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var editor = ListEditor()
    @State private var drag = DayDrag()
    /// The page's width (what the bar's field has room to say depends on it).
    @State private var width: CGFloat = 390
    @FocusState private var focus: TaskField?
    /// When a day was last picked: that tap keeps the keyboard.
    @State private var picked = PickedDay()

    private var today: DayKey { clock.today }
    private var day: DayKey { router.selected }
    private var actions: TaskActions { TaskActions(store: store, toaster: toaster, today: today) }
    private var writing: Bool { focus == .newTitle }
    /// Words of the list are being written: the bar steps aside, as in Day.
    private var editingInList: Bool { editor.editing != nil || router.writingPart != nil || router.typingPart != nil }

    var body: some View {
        let grid = Dates.monthGrid(year: month.year, month: month.month)
        let tasks = store.tasks(on: day)
        let entries = drag.shown(entries())
        let quiet = writing ? DayEntry.underTasks(entries) : []
        ScrollViewReader { proxy in
            List {
                MonthNumbers(month: month) { picked.at = .now }
                    .padding(8)
                    .monthRow()
                MonthDayHead(day: day, done: tasks.count { $0.done }, total: tasks.count, writing: writing)
                    .monthRow(.surface)
                Color.clear.frame(height: 1)
                    .monthRow()
                ForEach(entries) { entry in
                    row(entry)
                        .modifier(StandsAside(on: quiet.contains(entry.id)))
                        .itemProvider { entry.moves ? NSItemProvider() : nil }
                }
                    .onMove { from, to in
                        guard let row = from.first else { return }
                        drag.place(row, before: to, in: entries, on: day, actions) { self.entries() }
                    }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .background { ListStart(list: .page(.month), page: [month, day]) }
            .contentMargins(.bottom, 24, for: .scrollContent)
            .pageTopMargin()
            .scrollDismissesKeyboard(.interactively)
            // A tap anywhere outside what's being written puts the keyboard away (what's written stays) — except a tap
            // on a day, which only changes where the task will go. (The two can arrive in either order.)
            .simultaneousGesture(TapGesture().onEnded {
                guard writing else { return }
                Task {
                    if Date.now.timeIntervalSince(picked.at) > 0.3, writing { focus = nil }
                }
            })
            .modifier(ListKeyboard(tab: .month, ids: entries.compactMap(\.visibleTaskID), editor: editor, focus: $focus, actions: actions, proxy: proxy))
            .keepsLandingInView(writing: writing, day: day, open: tasks.count { !$0.done }, proxy)
            .bottomBar(away: editingInList) {
                ComposerBar(focus: $focus,
                            placeholder: ComposerPlace.placeholder(for: day, today: today, room: .init(width: width, typeSize: typeSize)),
                            spoken: ComposerPlace.spoken(for: day, today: today),
                            speaks: AIOffer.shared.offered) { add($0, size: $1) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { old, new in editor.focusChanged(from: old, to: new, store: store, focus: $focus) }
        .onChange(of: editor.editing) { _, id in speak.editing = id }
        .onChange(of: day) { _, _ in
            editor.reset(store: store, focus: $focus)
            router.stopTypingPart()
            router.places.group = nil
        }
        .onDisappear { editor.reset(store: store, focus: $focus) }
        // A new task asked for while the month is on screen is written in its bar, for the day picked.
        .onChange(of: router.composeRequest, initial: true) { _, _ in
            guard router.takesComposeRequest(.month) else { return }
            Task { focus = .newTitle }
        }
        // The chosen day may be in another month than the one on screen.
        .task(id: day) {
            if day < grid.start || day > grid.end { await store.load(day...day) }
        }
    }

    /// The chosen day's rows.
    private func entries() -> [DayEntry] {
        let stored = store.tasks(on: day)
        let rows = DayEntry.rows(DayEntry.Input(
            day: day,
            today: today,
            stored: stored,
            leaving: editor.leaving(day, besides: stored),
            settling: editor.settling,
            newTaskRow: false,
            landing: writing,
            doneOpen: router.places.group != nil,
            inMonth: true,
            read: store.knows(day...day),
            offline: store.trouble == .offline
        ))
        return DayEntry.gathered(rows)
    }

    @ViewBuilder
    private func row(_ entry: DayEntry) -> some View {
        switch entry.kind {
        case .task(let task, let order):
            EditableTaskRow(task: task, editor: editor, focus: $focus, actions: actions, order: order.map { (up: $0.up, down: $0.down) },
                            shelf: entry.shelf)
        case .landing(let open, let groups):
            LandingRoom(open: open, least: groups ? DayGroups.over : 0)
        case .cleared(let words):
            DayClearedLine(words: words)
        case .groups(let groups):
            DayGroups(groups: groups) { fold in
                router.selectedTask = nil
                let opening = router.places.group == nil
                withAnimation(TaskActions.motion(opening ? Motion.out() : Motion.in(Tokens.Motion.base))) {
                    router.places.group = opening ? fold.identifier : nil
                }
            }
        case .leftOpen, .newTask, .events, .offer, .more, .whole, .fold, .hello, .lesson:
            // (a day's own page has these)
            EmptyView()
        }
    }

    /// Return or the arrow in the bar: the task joins the end of the chosen day's open tasks (a run keeps the order it
    /// was written in), in the place kept for it just above the bar; the place moves on for the next one.
    private func add(_ title: String, size: SizeChange?) {
        PlannerActions(store: store, toaster: toaster, today: today).createAtEnd(title, on: day, size: size)
    }
}

extension View {
    /// A line of the month's page: edge to edge, no separator of the list's own.
    fileprivate func monthRow(_ background: Color = .surface) -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(background)
    }
}

/// When a day was last picked in the numbers (kept out of what the page is drawn from).
@MainActor
private final class PickedDay {
    var at = Date.distantPast
}

/// The month's days as numbers under the weekdays' letters: today in a filled circle, another day chosen in an outlined
/// one, days with something left to do dark, the rest gray, the months around quieter still (`MiniMonth` on the web, large).
private struct MonthNumbers: View {
    let month: DayKey
    /// A day was tapped.
    let picked: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let grid = Dates.monthGrid(year: month.year, month: month.month)
        let letters = Dates.weekdayNames(.least)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(letters.indices, id: \.self) { i in
                    Text(letters[i])
                        .font(.token(Tokens.Typography.caption2, weight: .medium))
                        .tracking(0.22)
                        .foregroundStyle(.ink3)
                        .frame(maxWidth: .infinity, minHeight: 24)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(0..<grid.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            number(grid.start.adding(days: row * 7 + column))
                        }
                    }
                }
            }
            .id(month)
            .transition(.opacity.animation(Motion.out(Tokens.Motion.fast)))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { g in
                    let dx = g.translation.width
                    guard abs(dx) > 60, abs(dx) > abs(g.translation.height) * 1.5 else { return }
                    Haptics.select()
                    animated(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
                        router.month = router.month.addingMonths(dx < 0 ? 1 : -1)
                    }
                }
        )
    }

    private func number(_ day: DayKey) -> some View {
        let isToday = day == clock.today
        let chosen = day == router.selected
        let out = day.month != month.month
        let tasks = store.tasks(on: day)
        let done = tasks.count { $0.done }
        let busy = done < tasks.count
        let weight: Font.Weight = isToday || chosen ? .semibold : busy && !out ? .medium : .regular
        let color: Color = isToday ? .onPrimary : chosen ? .ink : out ? .ink3 : busy ? .ink : .ink2
        return Button {
            picked()
            if router.selected != day { Haptics.select() }
            router.selected = day
            router.selectedTask = nil
        } label: {
            Text(verbatim: "\(day.day)")
                .font(.token(Tokens.Typography.callout, weight: weight))
                .monospacedDigit()
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background {
                    // Round days, as every calendar of the app (`CalendarMonth`).
                    if isToday {
                        Circle().fill(.primaryFill)
                    } else if chosen {
                        Circle().strokeBorder(.ink, lineWidth: 1.5)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(isToday ? "\(tr("Today")), \(Dates.midSentence(Dates.long(day)))" : Dates.long(day))
        .accessibilityValue(tasks.isEmpty ? "" : tr("{done} of {total} done", ["done": num(done), "total": num(tasks.count)]))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The chosen day's band under the month: its name (the way into the day) and how much of it is done.
private struct MonthDayHead: View {
    let day: DayKey
    let done: Int
    let total: Int
    /// A new task is being written in the bar at the bottom.
    let writing: Bool

    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            Button {
                // While a new task is being written a tap here only puts the keyboard away, as a tap on a task does in
                // Day and Week.
                guard !writing else { return }
                router.open(day)
            } label: {
                HStack(spacing: 6) {
                    // (Named as in Week; what opens has the sign everything that opens has.)
                    let name = Dates.dayName(day), date = Dates.short(day)
                    PartName(name: day == clock.today ? tr("Today") : name, note: day == clock.today ? Dates.midSentence("\(name), \(date)") : date)
                    Image(systemName: Icon.next)
                        .font(.icon(11))
                        .foregroundStyle(.ink3)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint(tr("Opens the day"))
            .accessibilityIdentifier("month.openDay")
            Spacer(minLength: 8)
            if total > 0 {
                Text(tr("{done} of {total}", ["done": num(done), "total": num(total)]))
                    .font(.token(Tokens.Typography.caption))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .contentTransition(.numericText())
                    .fixedSize()
                    .accessibilityLabel(tr("{done} of {total} done", ["done": num(done), "total": num(total)]))
            }
        }
        .padding(.horizontal, TaskCard.mark)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 40)
    }
}
