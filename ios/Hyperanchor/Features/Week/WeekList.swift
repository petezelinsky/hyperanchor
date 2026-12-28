import SwiftUI

/// The week as a list of days, where seven lanes don't fit (iPhone, a narrow iPad window): a head per day with its name
/// and date (today's name in the accent; a tap opens the day), how much is done and + on today and the days ahead, then
/// the day's tasks — what's left, then what's done, each a card as in Day. A day without tasks is just its head. Swipe
/// right: done (or open again); swipe left: tomorrow; hold a task for its menu (a narrow iPad window also shows its ⋯);
/// its tag changes its size. Days gone by step back a little (`dayGone`).
///
/// This week's list opens at today, the days before it a flick up; any other week opens at its top (`ListStart`).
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
        let chosen = phone ? work.router.selected : nil
        let writing = work.writing
        let rows = WeekListRow.rows(days, composerDay: phone ? nil : work.state.composerDay, landing: chosen)
        let gone = Set(days.filter(work.stepsBack).map(\.day))
        // While a task is edited in place, or a part written, the bar steps aside, so the keyboard sits right under the
        // list.
        let editing = work.state.editing != nil || work.router.writingPart != nil || work.router.typingPart != nil
        ScrollViewReader { proxy in
            List {
                ForEach(rows) { row in
                    switch row.kind {
                    case .header(let day):
                        BandHeader(day: day, chosen: day.day == chosen, gone: gone.contains(day.day), work: work)
                    case .composer(let day):
                        BandComposer(day: day, work: work)
                    case .landing:
                        LandingRoom(open: writing)
                    case .task(let task, let first, let last):
                        BandRow(task: task, first: first, last: last, gone: gone.contains(task.date), shelf: row.shelf, work: work)
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .background {
                ListStart(list: .page(.week), page: work.week.lowerBound, row: rows.firstIndex { $0.id == WeekListRow.bandID(work.today) } ?? 0,
                          read: work.store.knows(work.week), busy: writing || editing || work.state.composerDay != nil)
            }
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
            // The keyboard takes half the screen: where the next task will land comes into view above the bar.
            .keepsLandingInView(writing: writing, day: work.router.selected, open: days.first { $0.day == chosen }?.open.count ?? 0, proxy)
            .bottomBar(away: !phone || editing) {
                ComposerBar(focus: work.bar,
                            placeholder: ComposerPlace.placeholder(for: work.router.selected, today: work.today, week: work.week,
                                                                   room: .init(width: width, typeSize: typeSize)),
                            spoken: ComposerPlace.spoken(for: work.router.selected, today: work.today, week: work.week),
                            speaks: AIOffer.shared.offered) { work.addFromBar($0, size: $1) }
            }
        }
    }
}

/// A line of the list: a day's head, the composer under it, or a task.
struct WeekListRow: Identifiable {
    enum Kind {
        case header(WeekDay)
        case composer(DayKey)
        /// iPhone: where a task written in the bar at the bottom will land.
        case landing
        /// `first` / `last`: the day's first task right under its head (not under the field) and its last.
        case task(TaskItem, first: Bool, last: Bool)
    }

    let id: String
    let kind: Kind
    /// A done task's place on the gray shelf its day's lie on.
    var shelf: ShelfPlace?

    static func composerID(_ day: DayKey) -> String { "composer-\(day.ordinal)" }
    static func bandID(_ day: DayKey) -> String { "day-\(day.ordinal)" }

    /// `landing`: the day a task written in the bar at the bottom goes to; it lands after the last of that day's open
    /// tasks (under its head when nothing is left open there).
    static func rows(_ days: [WeekDay], composerDay: DayKey?, landing: DayKey? = nil) -> [WeekListRow] {
        var rows: [WeekListRow] = []
        for day in days {
            rows.append(WeekListRow(id: bandID(day.day), kind: .header(day)))
            if composerDay == day.day { rows.append(WeekListRow(id: composerID(day.day), kind: .composer(day.day))) }
            let tasks = day.open + day.done
            for (j, task) in tasks.enumerated() {
                if j == day.open.count, landing == day.day { rows.append(WeekListRow(id: LandingRoom.id, kind: .landing)) }
                let first = j == 0 && composerDay != day.day
                let shelf = j >= day.open.count ? ShelfPlace(first: j == day.open.count, last: j == tasks.count - 1) : nil
                rows.append(WeekListRow(id: task.id, kind: .task(task, first: first, last: j == tasks.count - 1), shelf: shelf))
            }
            if day.done.isEmpty, landing == day.day { rows.append(WeekListRow(id: LandingRoom.id, kind: .landing)) }
        }
        return rows
    }
}

/// A day's head over its cards (the web's, for Week as a list): its name and date — today's name is "Today", in the
/// accent, nothing heavier; a tap on them opens the day — how much is done, and + on today and the days ahead. On iPhone
/// the + of the day the bar at the bottom writes to is filled (it shows on a day gone by too, while that day is picked).
private struct BandHeader: View {
    let day: WeekDay
    /// iPhone: new tasks go to this day.
    let chosen: Bool
    /// A day gone by, stepping back.
    let gone: Bool
    let work: WeekWork

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isToday = day.day == work.today
        let past = day.day < work.today
        let name = Text(isToday ? tr("Today") : Dates.dayName(day.day))
            .font(.token(Tokens.Typography.footnote, weight: .semibold))
            .foregroundStyle(isToday ? DayInk(palette.accentInk) : past ? .quiet : DayInk(.ink))
        let date = Text(isToday ? Dates.midSentence("\(Dates.dayName(day.day)), \(Dates.short(day.day))") : Dates.short(day.day))
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(DayInk.quiet)
        // One line of words: the name, the date and the count stand on it, and the + is centred on them.
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { work.open(day.day) } label: {
                Group {
                    if typeSize.isAccessibilitySize {
                        // Large text: the name and the date break between words only.
                        (name + Text(verbatim: "  ") + date)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            name.layoutPriority(1)
                            date
                        }
                        .lineLimit(1)
                    }
                }
                // A finger's room around the words, which stand at the foot of the head.
                .padding(.trailing, 16)
                .frame(minHeight: 38, alignment: .bottomLeading)
                .contentShape(Rectangle())
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 8, style: .continuous))
                .hoverEffect(.highlight)
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(BandHeader.summary(day, today: work.today))
            .accessibilityHint(tr("Opens the day"))
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityAction { work.open(day.day) }
            .accessibilityIdentifier("week.openDay")
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if day.total > 0 {
                    Text(tr("{done} of {total}", ["done": num(day.finished), "total": num(day.total)]))
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(DayInk.quiet)
                        .contentTransition(.numericText())
                        .accessibilityHidden(true)
                }
                if !past || chosen {
                    DayPlusButton(label: tr("New task on {day}", ["day": Dates.dayName(day.day)]), chosen: chosen) { work.openComposer(on: day.day) }
                        // (As tall as the words beside it, so every day's head stands the same way over its cards.)
                        .frame(height: 14)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
                }
            }
        }
        .padding(.leading, TaskCard.mark)
        .padding(.trailing, TaskCard.margin)
        .padding(.top, typeSize.isAccessibilitySize ? 12 : 0)
        .padding(.bottom, 6)
        .frame(minHeight: 44, alignment: .bottom)
        .dayGone(gone)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    static func summary(_ day: WeekDay, today: DayKey) -> String {
        let name = day.day == today ? "\(tr("Today")), \(Dates.midSentence(Dates.long(day.day)))" : Dates.long(day.day)
        return "\(name): \(day.total > 0 ? tr("{done} of {total} done", ["done": num(day.finished), "total": num(day.total)]) : tr("no tasks"))"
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
            CheckCircle(checked: false, size: 18)
                .frame(width: 30, height: 22, alignment: .leading)
                .accessibilityHidden(true)
            TitleField(tr("New task"), text: $state.composerText.sized()) { work.submitComposer() }
                .font(.token(Tokens.Typography.callout))
                .lineLimit(1...4)
                .focused(work.focus, equals: .composer(day))
                .submitLabel(.return)
                .onKeyPress(.escape) {
                    work.cancelComposer()
                    return .handled
                }
                .accessibilityLabel(tr("New task title"))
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
        // The web's 8 above the field and 4 between it and the first card (whose own 3 come on top of this 1).
        .cardRow(wide: false, top: 8, bottom: 1)
    }
}

/// A task in the list, as a card as in Day: its box, its title on one line (whole once picked), the goal it leads to as a
/// gray word (under the title on iPhone; on a picked task it opens the goal) and its size as a tag at the end (a tap on
/// the tag changes it; a task nobody has sized shows its tag once picked). The first tap picks it; a tap on the picked
/// task edits it — its title in a field, and a check in place of the tag that finishes the edit (Return does too). A narrow
/// iPad window keeps ⋯ for the pointer; on iPhone the long press, the tag and the swipes do what it did.
private struct BandRow: View {
    let task: TaskItem
    /// The day's first and last task: a little room toward the heads (the web's 4 above, 8 below).
    let first: Bool
    let last: Bool
    /// Its day has gone by and steps back.
    let gone: Bool
    /// Done, on the gray shelf, where only its name shows until it is picked.
    let shelf: ShelfPlace?
    let work: WeekWork

    @Environment(GoalStore.self) private var goals
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The box, the tag and what else stands beside the title are centred on its first line, however large the text.
    @ScaledMetric(relativeTo: .callout) private var line: CGFloat = 22

    var body: some View {
        let selected = work.router.selectedTask == task.id
        let editing = work.state.editing == task.id
        let tomorrow = work.today.adding(days: 1)
        let goal = goals.goal(task.goalId)
        let away = shelf != nil && !selected && !editing
        let partsOut = PartsFold.shows(task, unfolded: selected, writing: work.router.writingPart == task.id, card: true)
        VStack(spacing: 0) {
        HStack(alignment: .top, spacing: 0) {
            TaskCheckbox(task: task, size: TaskCard.box, quiet: shelf != nil) { work.toggle(task) }
                .padding(-(44 - TaskCard.box) / 2)
                .frame(width: TaskCard.column, height: line, alignment: .leading)
            Group {
                if editing {
                    TitleField(tr("Task title"), text: work.titleBinding(task.id)) { work.endEditing() }
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink)
                        .lineLimit(1...8)
                        .focused(work.focus, equals: .title(task.id))
                        .submitLabel(.return)
                        .padding(.top, TaskCard.lead * line / 22)
                        .accessibilityLabel(tr("Task title"))
                        .accessibilityIdentifier("task.title.field")
                } else {
                    TaskLine(title: task.title, goal: away ? nil : goals.leadsTo(task), done: task.done, whole: selected, goalBelow: work.phone,
                             openGoal: !work.phone || selected ? goal.map { goal in { work.router.openGoal(goal.id) } } : nil,
                             tap: { work.tap(task) },
                             chip: task.parts == nil || away ? nil : PartsChip(task: task, open: selected, toggle: fold))
                        .animation(Motion.out(Tokens.Motion.base), value: task.done)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(tr(task.done ? "Done" : "Open"))
                        .accessibilityHint(tr(selected ? "Edits the title" : "Picks the task"))
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        .accessibilityActions {
                            if task.parts != nil { Button(tr(selected ? "Hide the parts" : "Show the parts"), action: fold) }
                            menu.spoken
                        }
                }
            }
            .frame(maxWidth: .infinity, minHeight: line, alignment: .topLeading)
            .padding(.trailing, 8)
            // The tag (the check while editing) answers in a 44-point column.
            Group {
                if editing {
                    EditDoneButton { work.endEditing() }
                        .frame(height: line)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    if !away, SizeButton.shows(task, picked: selected) {
                        SizeButton(task: task, height: 44) { work.setSize(task, $0) }
                            .frame(height: line)
                    }
                    if !work.phone {
                        Menu {
                            menu
                        } label: {
                            Image(systemName: Icon.more)
                                .font(.icon(14))
                                .foregroundStyle(.ink2)
                                // As in Day: 12 points from the card's edge, the parts' × under it.
                                .frame(width: 28, height: 44)
                                .padding(.trailing, 12)
                                .contentShape(Rectangle())
                        }
                        .menuOrder(.fixed)
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .frame(height: line)
                        .accessibilityLabel(tr("More actions"))
                        .accessibilityIdentifier("task.more")
                    }
                }
            }
            .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: editing)
        }
            if partsOut {
                // As in Day, a finger's height each and with their sizes.
                PartsList(task: task, selected: selected, offers: false, inset: 36, work: work.parts) { work.tap(task) }
                    .padding(.top, 8)
                    .padding(.bottom, -14)
                    .transition(.opacity)
            }
            if OpenedFoot.shows(task, picked: selected, editing: editing || !work.phone) {
                OpenedFoot(task: task)
                    .padding(.top, 14)
                    .padding(.bottom, -14)
                    .transition(.opacity)
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: partsOut)
        .padding(.leading, 12)
        .padding(.trailing, work.phone ? 6 : 0)
        .padding(.vertical, shelf == nil ? 14 : (TaskCard.doneLine - 22) / 2)
        .frame(minHeight: shelf == nil ? 50 : TaskCard.doneLine)
        .modifier(GrowingCard(task: task.id))
        .background { TaskCardFace(done: task.done, picked: selected || editing, shelf: shelf) }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: selected || editing)
        .contentShape(.interaction, Rectangle())
        .cardShape()
        .onTapGesture { work.tap(task) }
        .dayGone(gone)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { work.toggle(task) } label: {
                Label(tr(task.done ? "Open|action" : "Done"), systemImage: "checkmark")
            }
            .tint(doneTint)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !task.done, task.date != tomorrow {
                Button { work.move(task, to: tomorrow) } label: {
                    Label(tr("Tomorrow"), systemImage: "arrow.right")
                }
                .tint(tomorrowTint)
            }
        }
        .cardRow(wide: false, top: shelf.map { $0.first ? (first ? 4 : TaskCard.gap / 2) + TaskCard.shelf : 0 } ?? (first ? 4 : TaskCard.gap / 2),
                 bottom: shelf.map { $0.last ? 8 + TaskCard.shelf : 0 } ?? (last ? 8 : TaskCard.gap / 2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.\(task.title)")
        .contextMenu { menu }
    }

    private func fold() {
        if work.router.selectedTask == task.id { work.router.selectedTask = nil } else { work.tap(task) }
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

    private var menu: TaskMenuItems {
        TaskMenuItems(task: task, today: work.today, router: work.router, goals: goals,
                      toggle: { work.toggle(task) },
                      edit: { work.startEditing(task) },
                      writePart: { work.writePart(task) },
                      setSize: { work.setSize(task, $0) },
                      move: { work.move(task, to: $0) },
                      delete: { work.delete(task) })
    }
}
