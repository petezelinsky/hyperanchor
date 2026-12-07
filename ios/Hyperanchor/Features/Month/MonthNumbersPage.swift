import SwiftUI

/// iPhone: the month as numbers (dark where something is still to do), and under it the chosen day — the way into it,
/// how much is done and its tasks to tick off. New tasks are written in the bar at the bottom, as in Day, and go to the
/// chosen day; picking another day while writing keeps the keyboard. A sideways swipe on the numbers turns the month.
/// (A list, as Day and Week are: it brings a task just written into view above the keyboard however short the day; a
/// plain scroll view doesn't move while the page fits the screen without the keyboard.)
struct MonthNumbersPage: View {
    let month: DayKey

    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The page's width (what the bar's field has room to say depends on it).
    @State private var width: CGFloat = 390
    @FocusState private var focus: TaskField?
    /// When a day was last picked: that tap keeps the keyboard.
    @State private var picked = PickedDay()
    /// The task the bar added a moment ago (shown again once the keyboard is back).
    @State private var justWritten = JustWritten()

    var body: some View {
        let grid = Dates.monthGrid(year: month.year, month: month.month)
        let selected = router.selected
        let tasks = TaskSorting.sorted(store.tasks(on: selected), by: .manual)
        ScrollViewReader { proxy in
            List {
                MonthNumbers(month: month) { picked.at = .now }
                    .padding(8)
                    .monthRow()
                MonthDayHead(day: selected, done: tasks.count { $0.done }, total: tasks.count, writing: focus == .newTitle)
                    .monthRow(.surface2)
                if tasks.isEmpty {
                    Text("Nothing planned.")
                        .font(.token(Tokens.Typography.body))
                        .foregroundStyle(.ink3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 46)
                        .padding(.trailing, 16)
                        .padding(.top, 12)
                        .monthRow()
                } else {
                    ForEach(tasks) { task in
                        MonthTaskRow(task: task, large: true)
                            .cardRow(wide: false, top: task.id == tasks.first?.id ? 10 : TaskCard.gap / 2,
                                     bottom: task.id == tasks.last?.id ? 10 : TaskCard.gap / 2)
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 24, for: .scrollContent)
            .pageTopMargin()
            .scrollDismissesKeyboard(.interactively)
            // A tap anywhere outside what's being written puts the keyboard away (what's written stays) — except a tap
            // on a day, which only changes where the task will go. (The two can arrive in either order.)
            .simultaneousGesture(TapGesture().onEnded {
                guard focus == .newTitle else { return }
                Task {
                    if Date.now.timeIntervalSince(picked.at) > 0.3, focus == .newTitle { focus = nil }
                }
            })
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                guard let id = justWritten.task else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(80))
                    withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo(id) }
                }
            }
            .bottomBar {
                ComposerBar(focus: $focus,
                            placeholder: ComposerPlace.placeholder(for: selected, today: clock.today, room: .init(width: width, typeSize: typeSize)),
                            spoken: ComposerPlace.spoken(for: selected, today: clock.today),
                            speaks: AIOffer.shared.offered) { add($0, size: $1, proxy) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // "New task" asked for while the month is on screen (the router sends it to Day for now): the bar takes it.
        .onChange(of: router.composeRequest) { _, _ in
            if router.tab == .month { focus = .newTitle }
        }
        // The chosen day may be in another month than the one on screen.
        .task(id: selected) {
            if selected < grid.start || selected > grid.end { await store.load(selected...selected) }
        }
    }

    /// Return or the arrow in the bar: the task joins the end of the chosen day's open tasks (a run keeps the order it
    /// was written in) and comes into view just above the bar; the field stays for the next one.
    private func add(_ title: String, size: TaskSize?, _ proxy: ScrollViewProxy) -> TaskItem? {
        let motion = { (animation: Animation) in Motion.choose(animation, reduceMotion: reduceMotion) }
        let actions = PlannerActions(store: store, toaster: toaster, today: clock.today)
        guard let added = withAnimation(motion(Motion.out()), { actions.createAtEnd(title, on: router.selected, size: size) }) else { return nil }
        justWritten.note(added.id)
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            // The field stays with the keyboard for the next one.
            if focus != .newTitle { focus = .newTitle }
            // The list moves just enough to show the task above the bar (and again once the keyboard is back, where
            // Return took it away for a moment: see `JustWritten`).
            withAnimation(motion(Motion.settle)) { proxy.scrollTo(added.id) }
        }
        return added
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

/// The month's days as numbers under the weekdays' letters: today on a filled tile, the chosen day outlined, days with
/// something left to do dark, the rest gray, the months around quieter still (`MiniMonth` on the web, large).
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
        let letters = Dates.weekdayNames(.letter)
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
                    withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
                        router.month = router.month.addingMonths(dx < 0 ? 1 : -1)
                    }
                }
        )
        .sensoryFeedback(.selection, trigger: router.selected)
    }

    private func number(_ day: DayKey) -> some View {
        let isToday = day == clock.today
        let chosen = day == router.selected
        let out = day.month != month.month
        let tasks = store.tasks(on: day)
        let open = tasks.count { !$0.done }
        let weight: Font.Weight = isToday || chosen ? .semibold : open > 0 && !out ? .medium : .regular
        let color: Color = isToday ? .onPrimary : chosen ? .ink : out ? .ink4 : open > 0 ? .ink : .ink3
        return Button {
            picked()
            router.selected = day
            router.selectedTask = nil
        } label: {
            Text(verbatim: "\(day.day)")
                .font(.token(Tokens.Typography.callout, weight: weight))
                .monospacedDigit()
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background {
                    let tile = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
                    if isToday {
                        tile.fill(.primaryFill)
                    } else if chosen {
                        tile.fill(.surface).overlay(tile.strokeBorder(.ink, lineWidth: 1.5))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Dates.long(day))
        .accessibilityValue(tasks.isEmpty ? "" : open > 0 ? "\(open) to do" : "All done")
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
                    Text(Dates.long(day))
                        .font(.token(Tokens.Typography.footnote, weight: .semibold))
                        .foregroundStyle(.ink)
                        // Large text: the date takes a second line rather than being cut.
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.ink3)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Opens the day")
            .accessibilityIdentifier("month.openDay")
            Spacer(minLength: 8)
            if total > 0 {
                Text(verbatim: "\(done) of \(total)")
                    .font(.token(Tokens.Typography.caption))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .contentTransition(.numericText())
                    .fixedSize()
                    .accessibilityLabel("\(done) of \(total) done")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 40)
        .hairline(.top)
        .hairline(.bottom)
    }
}
