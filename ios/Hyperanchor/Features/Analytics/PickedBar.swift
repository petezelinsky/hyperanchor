import SwiftUI

/// What stands behind the bar that is picked: its name, what it comes to, and its tasks, those that got done first. It takes the same
/// room however many there are: nothing moves while a finger runs along the bars. What doesn't fit is a tap away
/// (`PickedSheet`), and so are the days of a month of the year, on this same page (`onOpen`).
struct PickedBar: View {
    let unit: Stats.Unit
    let today: DayKey
    /// It is a month of the year.
    let month: Bool
    /// The height there is for it (beside the chart, on iPad); nil: it has its own.
    var room: CGFloat?
    var onOpen: (() -> Void)?
    let onAll: () -> Void
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @TextScale(relativeTo: .body) private var scale: CGFloat

    /// The line with its name, a task's, and how many of these it has when the height is its own.
    private static let head: CGFloat = 44, line: CGFloat = 34, lines = 4
    static let height = head + line * CGFloat(lines)

    var body: some View {
        // (As many as there is room for, in the text's own size.)
        let lines = room.map { max(2, Int(($0 / scale - Self.head) / Self.line)) } ?? Self.lines
        let told = AnalyticsWords.told(unit, today: today, month: month), tasks = PickedTasks.of(unit, month: month, in: store)
        // (Exactly as many done as there are lines: they are what is shown, and the name's line counts the open ones.)
        let whole = tasks.count <= lines || tasks.done == lines, shown = tasks.first.prefix(whole ? lines : lines - 1)
        VStack(alignment: .leading, spacing: 0) {
            head(told, empty: tasks.count == 0)
            if tasks.count == 0 {
                Text(told.lines.first ?? "")
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink3)
                    .frame(height: Self.line * scale)
            }
            ForEach(shown) { task in
                PickedLine(task: task, goal: goals.goal(task.goalId)?.title)
                    .frame(height: Self.line * scale)
            }
            if !whole { more(tasks.count - shown.count) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: (Self.head + Self.line * CGFloat(lines)) * scale, alignment: .topLeading)
        .contentTransition(.identity)
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics.picked")
    }

    /// "Wednesday, Dec 23", and what that day came to. A month of the year is opened by it.
    @ViewBuilder
    private func head(_ told: AnalyticsWords.Told, empty: Bool) -> some View {
        let words = HStack(spacing: 8) {
            PartName(name: told.name).layoutPriority(1)
            Spacer(minLength: 0)
            ToldLines(lines: empty ? [] : told.lines, short: empty ? "" : num(unit.tally.done)).foregroundStyle(.ink3)
            if onOpen != nil { Image(systemName: Icon.next).font(.icon(11)).foregroundStyle(.ink3) }
        }
        .frame(height: Self.head * scale)
        .contentShape(Rectangle())
        if let onOpen {
            Button(action: onOpen) { words }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("analytics.open")
        } else {
            words
        }
    }

    private func more(_ n: Int) -> some View {
        Button(action: onAll) {
            HStack(spacing: 5) {
                Text(tr("{n} more|tasks", ["n": num(n)]))
                Image(systemName: Icon.next).font(.icon(10)).foregroundStyle(.ink3)
            }
            .type(Tokens.Typography.body, weight: .medium)
            .foregroundStyle(.ink2)
            .monospacedDigit()
            .padding(.leading, PickedLine.words)
            .frame(maxWidth: .infinity, minHeight: Self.line * scale, alignment: .leading)
            .contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("analytics.more")
    }
}

/// What a bar came to, in one line: all of it, or as much as there is room for ("95 tasks done", and not "95 tasks done,
/// 16 le…"; `short`, where even that is too long).
struct ToldLines: View {
    let lines: [String]
    var short = ""

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(lines.joined(separator: ", "))
            Text(lines.first ?? "")
            Text(short)
        }
        .type(Tokens.Typography.footnote)
        .monospacedDigit()
        .lineLimit(1)
        .contentTransition(.identity)
    }
}

/// A task as one quiet line: its tick, its words, and in gray the goal it was a step to. `whole`: as many lines as its
/// words take.
private struct PickedLine: View {
    let task: TaskItem
    let goal: String?
    var whole = false
    /// Where the words begin.
    static let box: CGFloat = 16, words: CGFloat = 26

    var body: some View {
        // (A day of a run has the goal's own name already.)
        let goal = goal == task.title ? nil : goal
        HStack(alignment: whole ? .firstTextBaseline : .center, spacing: 0) {
            CheckCircle(checked: task.done, size: Self.box, quiet: true)
                .frame(width: Self.words, alignment: .leading)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            if whole {
                VStack(alignment: .leading, spacing: 1) {
                    title
                    if let goal { said(goal) }
                }
            } else if let goal {
                // (The task comes first: of its goal there is as much as there is room for, or nothing.)
                ViewThatFits(in: .horizontal) {
                    both(goal, least: nil)
                    both(goal, least: 64)
                    title
                }
                .lineLimit(1)
            } else {
                title.lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(task.done ? tr("Done") : tr("Open"))
    }

    private func both(_ goal: String, least: CGFloat?) -> some View {
        HStack(spacing: 0) {
            title.fixedSize()
            Spacer(minLength: 12)
            if let least { said(goal).frame(minWidth: least, idealWidth: least, alignment: .trailing) } else { said(goal).fixedSize() }
        }
    }

    private var title: some View {
        Text(task.title)
            .type(Tokens.Typography.body)
            .foregroundStyle(task.done ? .ink : .ink2)
    }

    private func said(_ goal: String) -> some View {
        Text(goal)
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
    }
}

/// The tasks behind a bar.
enum PickedTasks {
    struct Found {
        /// The ones that stand under the chart, first of all.
        let first: [TaskItem]
        let count: Int
        /// How many of them got done.
        let done: Int
        /// All of them by their days, the latest first.
        let days: [(day: DayKey, tasks: [TaskItem])]
    }

    /// What got done. A day's in its own order, what is ticked off every day after all else, and then what is still open; of a month
    /// the largest things first, and none twice, or where nothing has got done yet, what there is to do.
    @MainActor
    static func of(_ unit: Stats.Unit, month: Bool, in store: TaskStore) -> Found {
        let days = (unit.start.ordinal...unit.end.ordinal).reversed().map { DayKey(ordinal: $0) }
        guard month else {
            let all = own(store.tasks(on: unit.start)), done = all.filter(\.done), these = done + all.filter { !$0.done }
            return Found(first: these, count: these.count, done: done.count, days: [(unit.start, these)])
        }
        let done = unit.tally.done > 0
        let by = days.map { day in (day: day, tasks: own(store.tasks(on: day).filter { $0.done == done })) }.filter { !$0.tasks.isEmpty }
        let all = by.flatMap(\.tasks)
        guard done else { return Found(first: Array(all.reversed()), count: all.count, done: 0, days: by.reversed()) }
        var titles: Set<String> = []
        let largest = all.enumerated().sorted { a, b in
            let (x, y) = (a.element.size?.rawValue ?? 0, b.element.size?.rawValue ?? 0)
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element).filter { titles.insert($0.title).inserted }
        return Found(first: largest, count: all.count, done: all.count, days: by)
    }

    private static func own(_ tasks: [TaskItem]) -> [TaskItem] {
        let all = TaskSorting.inOrder(tasks)
        return all.filter { Run.Mark($0.id) == nil } + all.filter { Run.Mark($0.id) != nil }
    }
}

/// All the tasks behind a bar, over the page: a day's, or a month's day by day.
struct PickedSheet: View {
    let unit: Stats.Unit
    let today: DayKey
    let month: Bool
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let told = AnalyticsWords.told(unit, today: today, month: month), tasks = PickedTasks.of(unit, month: month, in: store)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(told.lines.first ?? "")
                        .type(Tokens.Typography.callout)
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .padding(.bottom, month ? 6 : 10)
                    ForEach(tasks.days, id: \.day) { day, tasks in
                        if month {
                            PartName(name: Dates.relative(day, today: today) ?? Dates.dayName(day), note: Dates.short(day))
                                .padding(.top, 18)
                                .padding(.bottom, 4)
                        }
                        ForEach(tasks) { task in
                            PickedLine(task: task, goal: goals.goal(task.goalId)?.title, whole: true)
                                .padding(.vertical, 7)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(.elevated)
            .navigationTitle(told.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.elevated, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseToolbarButton { dismiss() } } }
        }
        .tint(.ink)
        .presentationDetents(month ? [.large] : [.medium, .large])
        .sheetSurface(.elevated)
        .accessibilityIdentifier("analytics.tasks")
    }
}
