import SwiftUI
import UniformTypeIdentifiers

/// The week as seven lanes that run the height of the screen, split by hairlines; today's lane is shaded (`WeekBoard` on
/// the web). Each day's head stays in view over its tasks: its name over its date, in the middle (today's in the accent and
/// semibold, nothing heavier; a tap opens the day), how much is done on the left and + on the right (not on days gone by),
/// and a thin line under it that fills as tasks get done. Then what's left as small cards, and what's finished below as
/// quiet ones. Days gone by step back a little (`dayGone`) and come forward under the pointer. A new task starts at the top
/// of its day. A task can be dragged to another day, or to another place in its own.
struct WeekBoard: View {
    /// Narrower than this the lanes get too tight for titles, and the week becomes a list of days (the web's `BOARD_MIN`:
    /// a thousand points beside the sidebar, about 143 a lane).
    static let minimumWidth: CGFloat = 1000

    let days: [WeekDay]
    let work: WeekWork
    let size: CGSize

    @Namespace private var travel

    var body: some View {
        let laneWidth = size.width / 7
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(days) { day in
                        WeekLane(day: day, first: day.id == days.first?.id, tight: laneWidth < 140, laneWidth: laneWidth,
                                 work: work, travel: travel)
                            .frame(maxWidth: .infinity, minHeight: size.height, maxHeight: .infinity, alignment: .top)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: work.router.selectedTask) { _, id in
                guard let id else { return }
                withAnimation(Motion.choose(Motion.settle, reduceMotion: work.reduceMotion)) { proxy.scrollTo(id) }
            }
        }
    }
}

/// One day of the board: its header, then its tasks; it takes a dropped task anywhere.
private struct WeekLane: View {
    let day: WeekDay
    let first: Bool
    /// Narrow lanes give their padding to the titles.
    let tight: Bool
    let laneWidth: CGFloat
    let work: WeekWork
    let travel: Namespace.ID

    @Environment(\.palette) private var palette
    @State private var hovering = false

    var body: some View {
        let state = work.state
        let isToday = day.day == work.today
        let composing = state.composerDay == day.day
        let hot = state.dropSpot?.day == day.day
        let gone = !hovering && work.stepsBack(day)
        let side: CGFloat = tight ? 4 : 8
        VStack(alignment: .leading, spacing: 0) {
            LaneHeader(day: day, today: work.today, open: { work.open(day.day) }, add: { work.openComposer(on: day.day) })
                .dayGone(gone)
                // As the lane scrolls its head stays at the top, on the lane's own ground, with the cards going under it.
                .padding(.horizontal, side)
                .background { ground(isToday: isToday, hot: hot) }
                .padding(.horizontal, -side)
                .visualEffect { head, geo in head.offset(y: max(0, -geo.frame(in: .scrollView(axis: .vertical)).minY)) }
                .zIndex(1)
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .frame(height: 0)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(day.id)).minY } action: { state.listTops[day.day] = $0 }
                VStack(spacing: TaskCard.gap) {
                    if composing {
                        LaneComposer(day: day.day, work: work)
                            .transition(.opacity)
                    }
                    ForEach(day.open) { task in
                        card(task)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(day.id)) } action: { frame in
                                state.rowFrames[day.day, default: [:]][task.id] = frame
                            }
                    }
                }
                if !day.done.isEmpty {
                    VStack(spacing: TaskCard.gap) {
                        ForEach(day.done) { card($0) }
                    }
                    .padding(.top, day.open.isEmpty && !composing ? 0 : 12)
                }
            }
            // The lane's hairline and its head's ground keep their weight; what's in the lane steps back.
            .dayGone(gone)
        }
        .padding(.horizontal, side)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { ground(isToday: isToday, hot: hot) }
        .overlay(alignment: .topLeading) {
            if hot, let y = state.dropSpot?.lineY {
                DropLine()
                    .padding(.horizontal, 8)
                    .offset(y: y - 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .leading) {
            if !first { Rectangle().fill(.line).frame(width: 1) }
        }
        .contentShape(Rectangle())
        // A double tap on a lane's free space starts a task there; a single tap lets go of the picked one.
        .onTapGesture(count: 2) { work.openComposer(on: day.day) }
        .onTapGesture { work.clearSelection() }
        .onHover { hovering = $0 }
        .coordinateSpace(.named(day.id))
        .onDrop(of: [.plainText], delegate: LaneDrop(day: day, work: work))
        .accessibilityElement(children: .contain)
    }

    private func ground(isToday: Bool, hot: Bool) -> some View {
        Rectangle()
            .fill(hot ? palette.accentSoft : isToday ? Color.surface2 : Color.surface)
            .animation(Motion.out(Tokens.Motion.fast), value: hot)
    }

    private func card(_ task: TaskItem) -> some View {
        LaneCard(task: task, laneWidth: laneWidth, namesGoal: laneWidth - (tight ? 8 : 16) >= 180, work: work)
            .id(task.id)
            .matchedGeometryEffect(id: task.id, in: travel)
            .transition(.asymmetric(
                insertion: .opacity,
                removal: .modifier(active: Leaving(dx: CGFloat(work.state.exits[task.id] ?? 0) * 24), identity: Leaving(dx: 0, opacity: 1))
            ))
    }
}

/// A row on its way out: to a day off screen it slides 24 points toward it as it fades; deleted, it just fades while
/// the rows below close up.
private struct Leaving: ViewModifier {
    var dx: CGFloat
    var opacity: Double = 0

    func body(content: Content) -> some View {
        content.offset(x: dx).opacity(opacity)
    }
}

/// A lane's head (the web's): how much is done on the left ("2/4"), the day's name over its date in the middle — today's
/// in the accent; a tap opens the day — and + on the right for today and the days ahead; under it a thin line that fills as
/// the day's tasks get done (today's in the accent).
private struct LaneHeader: View {
    let day: WeekDay
    let today: DayKey
    let open: () -> Void
    let add: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        let isToday = day.day == today
        let past = day.day < today
        VStack(spacing: 0) {
            // Three columns, as the web's grid: the sides share what the middle leaves, so the day stays centred and a
            // long count is cut short rather than running under the date.
            HStack(spacing: 4) {
                Text(verbatim: day.total > 0 ? "\(day.finished)/\(day.total)" : "")
                    .font(.token(Tokens.Typography.caption))
                    .monospacedDigit()
                    .foregroundStyle(DayInk.quiet)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                // VoiceOver reads the day as one line ("Monday, November 9: 2 of 4 done"); + stays a button of its own.
                Button(action: open) {
                    VStack(spacing: 2) {
                        Text(Dates.dayShort(day.day))
                            .font(.token(Tokens.Typography.caption, weight: .medium))
                            .foregroundStyle(isToday ? DayInk(palette.accentInk) : .quiet)
                        Text(verbatim: "\(day.day.day)")
                            .font(.system(size: 19, weight: isToday ? .semibold : .medium))
                            .tracking(-0.38)
                            .monospacedDigit()
                            .foregroundStyle(isToday ? DayInk(palette.accentInk) : past ? .quiet : DayInk(.ink))
                            .frame(minHeight: 32)
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 44)
                    .contentShape(TallerShape(by: 6))
                    .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .hoverEffect(.highlight)
                }
                .buttonStyle(PressableStyle())
                .help(tr("Open day"))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.summary(day))
                .accessibilityHint(tr("Opens the day"))
                .accessibilityAddTraits([.isHeader, .isButton])
                .accessibilityAction(.default, open)
                .accessibilityIdentifier("week.openDay")
                // A container even on a day gone by (no +), so the day stays in the middle.
                HStack(spacing: 0) {
                    if !past {
                        DayPlusButton(label: tr("New task on {day}", ["day": Dates.long(day.day)]), action: add)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            DayProgressLine(fraction: day.total > 0 ? Double(day.finished) / Double(day.total) : 0,
                            tint: isToday ? palette.accent : .ink3)
                .padding(.horizontal, 4)
                .padding(.top, 12)
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 2)
        .padding(.top, 14)
    }

    static func summary(_ day: WeekDay) -> String {
        let name = Dates.long(day.day)
        return "\(name): \(day.total > 0 ? tr("{done} of {total} done", ["done": num(day.finished), "total": num(day.total)]) : tr("no tasks"))"
    }
}

/// A day's progress: a thin line that fills as its tasks get done.
struct DayProgressLine: View {
    let fraction: Double
    /// The fill: the accent for today, a quiet gray for other days (the web's).
    var tint: Color = .ink3

    var body: some View {
        Capsule()
            .fill(.line)
            .frame(height: 2)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(tint)
                    .scaleEffect(x: max(0, min(1, fraction)), y: 1, anchor: .leading)
                    .animation(Motion.out(Tokens.Motion.data), value: fraction)
            }
            .accessibilityHidden(true)
    }
}

/// A task on the board: a small card of the day, as in Day (a 16-point box, the title in two lines at most, long words
/// hyphenated calmly), and under the title how many of its parts are done, or else the goal it leads to as a gray word (a
/// tap opens the goal), and its size as a tag at the right end (a tap changes it). Finished tasks step back to one quiet
/// line, sunk into the page; picked, a task shows its title whole, its foot and its ⋯.
private struct LaneCard: View {
    let task: TaskItem
    let laneWidth: CGFloat
    /// The lane has the width for a goal's name: cut to a few letters it says nothing.
    let namesGoal: Bool
    let work: WeekWork

    @Environment(GoalStore.self) private var goals
    @State private var hovering = false
    /// The parts are out under the card's words (on a card they wait to be unfolded).
    @State private var unfolded = false

    var body: some View {
        let selected = work.router.selectedTask == task.id
        let partsOut = PartsFold.shows(task, unfolded: unfolded, writing: work.router.writingPart == task.id, card: true)
        let editing = work.state.editing == task.id
        let compact = task.done && !selected && !editing
        let goal = namesGoal ? goals.goal(task.goalId) : nil
        let showsMenu = (selected || hovering) && !editing
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        HStack(alignment: .top, spacing: 8) {
            TaskCheckbox(task: task, size: 16) { work.toggle(task) }
                .padding(-14)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Group {
                    if editing {
                        TitleField(tr("Task title"), text: work.titleBinding(task.id)) { work.focus.wrappedValue = nil }
                            .font(.token(Tokens.Typography.footnote))
                            .foregroundStyle(.ink)
                            .lineLimit(1...8)
                            .focused(work.focus, equals: .title(task.id))
                            .submitLabel(.return)
                            .accessibilityIdentifier("task.title.field")
                    } else {
                        Text(CalmHyphens.apply(task.title))
                            .font(.token(Tokens.Typography.footnote))
                            .foregroundStyle(task.done ? DayInk.quiet : DayInk(.ink))
                            .lineLimit(selected ? nil : compact ? 1 : 2)
                            .truncationMode(.tail)
                            .modifier(OwnTap { work.tap(task) })
                            .animation(Motion.out(Tokens.Motion.base), value: task.done)
                            .accessibilityLabel(task.title)
                            .accessibilityValue(tr(task.done ? "Done" : "Open"))
                            .accessibilityHint(tr(selected ? "Edits the title" : "Picks the task"))
                            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                            .accessibilityActions { menu.spoken }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, selected && !editing ? 24 : 0)
                // Under the title, where there's something to say: the goal, the size (the web's card).
                if !compact && !editing && (SizeButton.shows(task, picked: selected) || goal != nil || task.parts != nil) {
                    foot(goal, selected: selected)
                }
                if partsOut, !compact {
                    PartsList(task: task, selected: selected, card: true, inset: 0, work: work.parts) { work.tap(task) }
                        .transition(.opacity)
                }
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: work.reduceMotion), value: partsOut)
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.top, compact ? 6 : 7)
        .padding(.bottom, compact ? 6 : 5)
        // A task to act on gets a full 44-point row; a finished one is a quiet line (its box still answers in 44).
        .frame(maxWidth: .infinity, minHeight: compact ? 32 : 44, alignment: .leading)
        .background { TaskCardFace(done: task.done, picked: selected || editing, radius: Tokens.Radius.sm) }
        .overlay {
            if hovering && !(selected || editing) { shape.strokeBorder(.line2, lineWidth: 1) }
        }
        .overlay(alignment: .topTrailing) {
            if showsMenu { moreButton(selected: selected) }
        }
        .contentShape(.interaction, Rectangle())
        .cardShape(radius: Tokens.Radius.sm)
        .onTapGesture { work.tap(task) }
        .onHover { hovering = $0 }
        .contextMenu { menu }
        .onDrag {
            work.state.dragging = task.id
            return TaskDrop.provider(for: task)
        } preview: {
            TaskDragPreview(task: task, width: min(max(laneWidth, 220), 320))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("task.\(task.title)")
    }

    /// Under the title: the parts' count or the goal's name, and the size tag at the card's right end (a task nobody has
    /// sized shows its tag once picked).
    private func foot(_ goal: Goal?, selected: Bool) -> some View {
        HStack(spacing: 6) {
            if task.parts != nil {
                PartsChip(task: task, open: unfolded, card: true) {
                    withAnimation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: work.reduceMotion)) { unfolded.toggle() }
                }
                .padding(.leading, -4)
            } else if let goal {
                Text(goals.leadsTo(task) ?? goal.title)
                    .font(.token(Tokens.Typography.caption))
                    .foregroundStyle(DayInk.quiet)
                    .lineLimit(1)
                    .contentShape(GoalReach())
                    .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 5, style: .continuous).inset(by: -4))
                    .onTapGesture { work.router.openGoal(goal.id) }
                    .hoverEffect(.highlight)
                    .help(tr("Goal: {title}", ["title": goal.title]))
                    .accessibilityLabel(tr("Goal: {title}", ["title": goal.title]))
                    .accessibilityHint(tr("Opens the goal"))
                    .accessibilityAddTraits(.isButton)
            }
            Spacer(minLength: 0)
            if SizeButton.shows(task, picked: selected) {
                SizeButton(task: task, height: 30) { work.setSize(task, $0) }
                    .padding(.vertical, -6)
                    .padding(.trailing, -6)
            }
        }
        .frame(minHeight: 22)
    }

    /// ⋯ over the corner (on the picked task, and under the pointer); the title fades out before it rather than running
    /// under it. Its disc mirrors the box: the same inset from the other edge, as on the web.
    private func moreButton(selected: Bool) -> some View {
        let shade: Color = selected ? .surface3 : task.done ? .canvas : .surface
        return Menu {
            menu
        } label: {
            Image(systemName: Icon.more)
                .font(.icon(13))
                .foregroundStyle(.ink2)
                .frame(width: 24, height: 24)
                .background(shade, in: Circle())
                .padding(10)
                .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .padding(-10)
        .background(alignment: .leading) {
            LinearGradient(colors: [shade.opacity(0), shade], startPoint: .leading, endPoint: .trailing)
                .frame(width: 20)
                .offset(x: -20)
                .allowsHitTesting(false)
        }
        // As far from the card's right edge as the box is from its left (6 points), centred on the box.
        .padding(.top, 3)
        .padding(.trailing, 6)
        .accessibilityLabel(tr("More actions"))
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

/// The composer at the top of a lane, raised as a card laid out as the ones under it, its box still empty: Return adds the
/// task and leaves a fresh field for the next; Esc closes it. Where Claude may guess, its guess of the task's size shows at
/// the card's foot, a tap away from the sizes; a dash holds the place until it comes, so nothing moves.
private struct LaneComposer: View {
    let day: DayKey
    let work: WeekWork

    var body: some View {
        @Bindable var state = work.state
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        HStack(alignment: .top, spacing: 8) {
            CheckCircle(checked: false, size: 16)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .trailing, spacing: 4) {
                TitleField(tr("New task"), text: $state.composerText.sized()) { work.submitComposer() }
                    .font(.token(Tokens.Typography.footnote))
                    .lineLimit(1...6)
                    .focused(work.focus, equals: .composer(day))
                    .submitLabel(.return)
                    .onKeyPress(.escape) {
                        work.cancelComposer()
                        return .handled
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(tr("New task title"))
                    .accessibilityIdentifier("composer.title")
                if SizeGuesser.shared.sizing {
                    SizeGuessChip(guesser: .shared, look: .compact, placeholder: true)
                        .frame(height: 22)
                        .padding(.trailing, -12)
                }
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .padding(.top, 7)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .background(.surface, in: shape)
        .overlay(shape.strokeBorder(.ink4, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { work.focus.wrappedValue = .composer(day) }
        .sizeGuesses()
        .onAppear { SizeGuesser.shared.write(state.composerText) }
    }
}

/// Where a dragged task would go: a line in the gap, with a small ring at its start (the web's insertion line).
private struct DropLine: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Capsule()
            .fill(palette.accent)
            .frame(height: 2)
            .overlay(alignment: .leading) {
                Circle()
                    .fill(.surface)
                    .overlay(Circle().strokeBorder(palette.accent, lineWidth: 2))
                    .frame(width: 8, height: 8)
                    .offset(x: -4)
            }
            .transition(.opacity)
    }
}

/// A lane takes a dragged task anywhere in it. In the person's own order the open rows set where it lands, and a line
/// shows the gap; otherwise it goes to the end of the day.
private struct LaneDrop: DropDelegate {
    let day: WeekDay
    let work: WeekWork

    func validateDrop(info: DropInfo) -> Bool {
        work.state.dragging != nil
    }

    func dropEntered(info: DropInfo) {
        update(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if work.state.dropSpot?.day == day.day { work.state.dropSpot = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let id = work.state.dragging, let task = work.store.task(id) else { return false }
        let index = spot(at: info.location.y, dragging: id).index
        let work = work
        let day = day.day
        work.state.dropSpot = nil
        TaskDrop.confirm(info, title: task.title) { work.drop(id, on: day, at: index) }
        return true
    }

    private func update(_ info: DropInfo) {
        guard let id = work.state.dragging else { return }
        let next = spot(at: info.location.y, dragging: id)
        if work.state.dropSpot != next {
            animated(Motion.out(Tokens.Motion.fast)) { work.state.dropSpot = next }
        }
    }

    private func spot(at y: CGFloat, dragging id: String) -> LaneDropSpot {
        let frames = work.state.rowFrames[day.day] ?? [:]
        let rows = day.open.filter { $0.id != id && !$0.done }.compactMap { frames[$0.id] }
        let index = rows.firstIndex { y < $0.midY } ?? rows.count
        let above = index > 0 ? rows[index - 1] : nil
        let below = index < rows.count ? rows[index] : nil
        let lineY: CGFloat = switch (above, below) {
        case let (a?, b?): (a.maxY + b.minY) / 2
        case let (a?, nil): a.maxY + 2
        case let (nil, b?): b.minY - 2
        case (nil, nil): (work.state.listTops[day.day] ?? 0) + 8
        }
        return LaneDropSpot(day: day.day, index: index, lineY: lineY)
    }
}
