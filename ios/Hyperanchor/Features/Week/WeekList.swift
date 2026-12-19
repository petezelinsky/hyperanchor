import SwiftUI

/// The week as a list of days, where seven lanes don't fit (iPhone, a narrow iPad window): a head per day with its name
/// and date (today's name in the accent), how much is done and + on today and the days ahead, then the day's tasks —
/// what's left, then what's done, each a card as in Day. A day without tasks is just its head. Swipe right: done (or
/// open again); swipe left: tomorrow; hold a task for its menu (a narrow iPad window also shows its ⋯); its tag changes
/// its size.
///
/// iPhone: new tasks are written in the bar at the bottom, where the thumb is, as in Day. They go to the day picked
/// (`router.selected`), whose + is filled; any other day's + picks that day and puts the keyboard in the bar. A narrow
/// iPad window keeps the web's field at the top of the day.
struct WeekList: View {
    let days: [WeekDay]
    let work: WeekWork
    /// The page's width (what the bar's field has room to say depends on it).
    let width: CGFloat

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let phone = work.phone
        let rows = WeekListRow.rows(days, composerDay: phone ? nil : work.state.composerDay)
        let chosen = phone ? work.router.selected : nil
        // While a task is edited in place the bar steps aside, so the keyboard sits right under the list.
        let editing = work.state.editing != nil
        ScrollViewReader { proxy in
            List {
                ForEach(rows) { row in
                    switch row.kind {
                    case .header(let day):
                        BandHeader(day: day, chosen: day.day == chosen, work: work)
                    case .composer(let day):
                        BandComposer(day: day, work: work)
                    case .task(let task, let first, let last):
                        BandRow(task: task, first: first, last: last, work: work)
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .background(.surface)
            .contentMargins(.bottom, 24, for: .scrollContent)
            .pageTopMargin()
            .scrollDismissesKeyboard(.interactively)
            // A tap anywhere outside what's being written puts the keyboard away (what's written stays).
            .simultaneousGesture(TapGesture().onEnded { work.tapOutside() }, including: phone ? .all : .subviews)
            .onChange(of: work.router.selectedTask) { _, id in
                guard let id else { return }
                withAnimation(Motion.choose(Motion.settle, reduceMotion: work.reduceMotion)) { proxy.scrollTo(id) }
            }
            .onChange(of: work.state.composerDay) { _, day in
                guard let day else { return }
                withAnimation(Motion.choose(Motion.settle, reduceMotion: work.reduceMotion)) { proxy.scrollTo(WeekListRow.composerID(day)) }
            }
            // The keyboard takes half the screen: where the next task will land comes into view above the bar — as the
            // keyboard comes up, and again when another day is picked while writing.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if phone { reveal(proxy, after: .milliseconds(80)) }
            }
            .onChange(of: chosen) { _, _ in
                if work.writing { reveal(proxy, after: .zero) }
            }
            .bottomBar {
                if phone, !editing {
                    ComposerBar(focus: work.bar,
                                placeholder: ComposerPlace.placeholder(for: work.router.selected, today: work.today, week: work.week,
                                                                       room: .init(width: width, typeSize: typeSize)),
                                spoken: ComposerPlace.spoken(for: work.router.selected, today: work.today, week: work.week),
                                speaks: AIOffer.shared.offered) { work.addFromBar($0, size: $1, proxy) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: work.reduceMotion), value: editing)
        }
    }

    /// Brings the task just written — or else the place the next one will land in: the end of the picked day's open
    /// tasks, or its head where it has none — into view, moving the list no more than it takes. `wait`: for the
    /// keyboard to have taken its room.
    private func reveal(_ proxy: ScrollViewProxy, after wait: Duration) {
        let work = work
        let days = days
        Task {
            if wait > .zero { try? await Task.sleep(for: wait) }
            guard work.writing else { return }
            let id = work.state.justWritten.task ?? WeekListRow.landingID(for: work.router.selected, in: days)
            withAnimation(Motion.choose(Motion.settle, reduceMotion: work.reduceMotion)) { proxy.scrollTo(id) }
        }
    }
}

/// A line of the list: a day's head, the composer under it, or a task.
struct WeekListRow: Identifiable {
    enum Kind {
        case header(WeekDay)
        case composer(DayKey)
        /// `first` / `last`: the day's first task right under its head (not under the field) and its last.
        case task(TaskItem, first: Bool, last: Bool)
    }

    let id: String
    let kind: Kind

    static func composerID(_ day: DayKey) -> String { "composer-\(day.ordinal)" }
    static func bandID(_ day: DayKey) -> String { "day-\(day.ordinal)" }

    /// iPhone: the row a task written in the bar at the bottom will land after — the last of the day's open tasks, or
    /// its head when nothing is left open there.
    static func landingID(for day: DayKey, in days: [WeekDay]) -> String {
        days.first { $0.day == day }?.open.last?.id ?? bandID(day)
    }

    static func rows(_ days: [WeekDay], composerDay: DayKey?) -> [WeekListRow] {
        var rows: [WeekListRow] = []
        for day in days {
            rows.append(WeekListRow(id: bandID(day.day), kind: .header(day)))
            if composerDay == day.day { rows.append(WeekListRow(id: composerID(day.day), kind: .composer(day.day))) }
            let tasks = day.open + day.done
            for (j, task) in tasks.enumerated() {
                let first = j == 0 && composerDay != day.day
                rows.append(WeekListRow(id: task.id, kind: .task(task, first: first, last: j == tasks.count - 1)))
            }
        }
        return rows
    }
}

/// A day's head over its cards (the web's, for Week as a list): its name and date — today's name is "Today", in the
/// accent, nothing heavier — how much is done, and + on today and the days ahead. On iPhone the + of the day the bar at
/// the bottom writes to is filled (it shows on a day gone by too, while that day is picked).
private struct BandHeader: View {
    let day: WeekDay
    /// iPhone: new tasks go to this day.
    let chosen: Bool
    let work: WeekWork

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isToday = day.day == work.today
        let past = day.day < work.today
        let name = Text(isToday ? "Today" : Dates.dayName(day.day))
            .font(.token(Tokens.Typography.footnote, weight: .semibold))
            .foregroundStyle(isToday ? palette.accentInk : past ? .ink3 : .ink)
        let date = Text(isToday ? "\(Dates.dayName(day.day)), \(Dates.short(day.day))" : Dates.short(day.day))
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
        HStack(alignment: .bottom, spacing: 12) {
            Group {
                if typeSize.isAccessibilitySize {
                    // Large text: the name and the date break between words only.
                    (name + Text(verbatim: "  ") + date).fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        name.layoutPriority(1)
                        date
                    }
                    .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(BandHeader.summary(day, today: work.today))
            .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                if day.total > 0 {
                    Text(verbatim: "\(day.finished) of \(day.total)")
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .contentTransition(.numericText())
                        .accessibilityHidden(true)
                }
                if !past || chosen {
                    DayPlusButton(label: "New task on \(Dates.dayName(day.day))", chosen: chosen) { work.openComposer(on: day.day) }
                }
            }
            .frame(minHeight: 24)
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .padding(.top, typeSize.isAccessibilitySize ? 12 : 0)
        .padding(.bottom, 6)
        .frame(minHeight: 44, alignment: .bottom)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    static func summary(_ day: WeekDay, today: DayKey) -> String {
        let name = (day.day == today ? "Today, " : "") + Dates.long(day.day)
        return day.total > 0 ? "\(name): \(day.finished) of \(day.total) done" : "\(name): no tasks"
    }
}

/// A narrow iPad window: the composer under a day's head, raised as a card — an empty box and the field, and Claude's
/// guess of the task's size at its end once the words rest (its tag and word; the tag alone where the window is very
/// narrow, as on the web under 380 points). Return adds the task at the top of the day and leaves a fresh field for the
/// next one. (iPhone writes new tasks in the bar at the bottom.)
private struct BandComposer: View {
    let day: DayKey
    let work: WeekWork

    /// Room for the size's word beside its tag.
    @State private var roomy = true

    var body: some View {
        @Bindable var state = work.state
        let card = RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
        HStack(alignment: .top, spacing: 0) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(.line2, lineWidth: 1.5)
                .frame(width: 18, height: 18)
                .frame(width: 30, height: 22, alignment: .leading)
                .accessibilityHidden(true)
            TitleField("New task", text: $state.composerText) { work.submitComposer() }
                .font(.token(Tokens.Typography.callout))
                .lineLimit(1...4)
                .focused(work.focus, equals: .composer(day))
                .submitLabel(.return)
                .onKeyPress(.escape) {
                    work.cancelComposer()
                    return .handled
                }
                .accessibilityLabel("New task title")
                .accessibilityIdentifier("composer.title")
                .padding(.trailing, 8)
            SizeGuessChip(guesser: .shared, look: roomy ? .word : .tag)
                .frame(height: 22)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 14)
        .frame(minHeight: 50)
        .background {
            card.fill(.surface)
                .overlay { card.strokeBorder(.ink4, lineWidth: 1) }
        }
        .contentShape(Rectangle())
        .onTapGesture { work.focus.wrappedValue = .composer(day) }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 356 } action: { roomy = $0 }
        .sizeGuesses()
        .onAppear { SizeGuesser.shared.write(state.composerText) }
        .onChange(of: state.composerText) { _, words in SizeGuesser.shared.write(words) }
        // The web's 8 above the field and 4 between it and the first card (whose own 3 come on top of this 1).
        .cardRow(wide: false, top: 8, bottom: 1)
    }
}

/// A task in the list, as a card as in Day: its box, its title on one line (whole once picked), the goal it leads to as a
/// gray word (under the title on iPhone; a tap on it opens the goal) and its size as a tag at the end (a tap on the tag
/// changes it; a task nobody has sized shows its tag once picked). The first tap picks it; a tap on the picked task
/// edits it — its title in a field, and a check in place of the tag that finishes the edit (Return does too). A narrow
/// iPad window keeps ⋯ for the pointer; on iPhone the long press, the tag and the swipes do what it did.
private struct BandRow: View {
    let task: TaskItem
    /// The day's first and last task: a little room toward the heads (the web's 4 above, 8 below).
    let first: Bool
    let last: Bool
    let work: WeekWork

    @Environment(GoalStore.self) private var goals
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The parts are out under the task's words (in the week they wait to be unfolded).
    @State private var unfolded = false

    var body: some View {
        let selected = work.router.selectedTask == task.id
        let editing = work.state.editing == task.id
        let tomorrow = work.today.adding(days: 1)
        let goal = goals.goal(task.goalId)
        let partsOut = PartsFold.shows(task, unfolded: unfolded, writing: work.router.writingPart == task.id, card: true)
        VStack(spacing: 0) {
        HStack(alignment: .top, spacing: 0) {
            TaskCheckbox(task: task, size: 18) { work.toggle(task) }
                .padding(-13)
                .frame(width: 30, height: 22, alignment: .leading)
            Group {
                if editing {
                    TitleField("Task title", text: work.titleBinding(task.id)) { work.endEditing() }
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink)
                        .lineLimit(1...8)
                        .focused(work.focus, equals: .title(task.id))
                        .submitLabel(.return)
                        .accessibilityLabel("Task title")
                        .accessibilityIdentifier("task.title.field")
                } else {
                    TaskLine(title: task.title, goal: goal?.title, done: task.done, whole: selected, goalBelow: work.phone,
                             openGoal: goal.map { goal in { work.router.openGoal(goal.id) } },
                             chip: task.parts == nil ? nil : PartsChip(task: task, open: unfolded, card: true, toggle: fold))
                        .animation(Motion.out(Tokens.Motion.base), value: task.done)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(task.done ? "Done" : "Open")
                        .accessibilityHint(selected ? "Edits the title" : "Picks the task")
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        .accessibilityActions {
                            menu
                            if let goal { Button("Open goal") { work.router.openGoal(goal.id) } }
                        }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .padding(.trailing, 8)
            // The tag (the check while editing) answers in a 44-point column.
            if editing {
                EditDoneButton { work.endEditing() }
                    .padding(.vertical, -11)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                if SizeButton.shows(task, picked: selected) {
                    SizeButton(task: task, height: 44) { work.setSize(task, $0) }
                        .padding(.vertical, -11)
                }
                if !work.phone {
                    Menu {
                        menu
                    } label: {
                        Image(systemName: Icon.more)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.ink2)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .padding(.vertical, -11)
                    .accessibilityLabel("More actions")
                    .accessibilityIdentifier("task.more")
                }
            }
        }
            if partsOut {
                PartsList(task: task, selected: selected, card: true, inset: 30, work: work.parts)
                    .padding(.top, 8)
                    .padding(.bottom, -4)
                    .transition(.opacity)
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: partsOut)
        .padding(.leading, 12)
        .padding(.trailing, work.phone ? 6 : 2)
        .padding(.vertical, 14)
        .frame(minHeight: 50)
        .background { TaskCardFace(done: task.done, picked: selected || editing) }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: selected || editing)
        .contentShape(.interaction, Rectangle())
        .cardShape()
        .onTapGesture { work.tap(task) }
        .contextMenu { menu }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { work.toggle(task) } label: {
                Label(task.done ? "Open" : "Done", systemImage: "checkmark")
            }
            .tint(doneTint)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if task.date != tomorrow {
                Button { work.move(task, to: tomorrow) } label: {
                    Label("Tomorrow", systemImage: "arrow.right")
                }
                .tint(tomorrowTint)
            }
        }
        .cardRow(wide: false, top: first ? 4 : TaskCard.gap / 2, bottom: last ? 8 : TaskCard.gap / 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.\(task.title)")
    }

    private func fold() {
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) { unfolded.toggle() }
    }

    /// Swiping right finishes the task on the accent; it turns light in dark mode, where the white label would vanish,
    /// so the tile stays dark there.
    private var doneTint: Color {
        scheme == .dark ? Color(white: 0.3) : palette.accentSolid
    }

    /// Swiping left moves the task to tomorrow, on black (a dark gray in dark mode, under a white label).
    private var tomorrowTint: Color {
        scheme == .dark ? Color(white: 0.22) : .primaryFill
    }

    @ViewBuilder
    private var menu: some View {
        PlannerTaskMenu(task: task, today: work.today,
                        toggle: { work.toggle(task) },
                        edit: { work.startEditing(task) },
                        writePart: { work.writePart(task) },
                        setSize: { work.setSize(task, $0) },
                        move: { work.move(task, to: $0) },
                        goals: goals.goals,
                        link: { work.link(task, to: $0) },
                        openGoal: { work.router.openGoal($0) },
                        delete: { work.delete(task) })
    }
}
