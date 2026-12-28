import SwiftUI

// MARK: - What was done

/// What was done for a goal (`HistoryPage` on the web): the count and the pace, a column a week (a block a step), and the
/// steps themselves, newest first, a week at a time; then one line for the rest.
struct GoalDonePage: View {
    let progress: GoalMath.Progress
    let today: DayKey

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let n = progress.weeks.count
            GoalPageHead(left: tr("Done"), right: progress.total == 0 ? "" : n > 1 ? tr("since {date}", ["date": Dates.short(progress.weeks[0].start)]) : tr("this week"))
            if progress.total == 0 {
                Text(tr("Nothing done yet."))
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink)
                    .padding(.top, 18)
                Text(tr("Steps you tick off for this goal gather here, week by week."))
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .padding(.top, 4)
            } else {
                count
                    .padding(.top, 8)
                columns
                    .padding(.top, 16)
                list
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var count: some View {
        HStack(spacing: 12) {
            Text(GoalWords.number(progress.inWeeks))
                .font(.system(size: 30, weight: .light))
                .tracking(-0.04 * 30)
                .monospacedDigit()
                .foregroundStyle(.ink2)
            VStack(alignment: .leading, spacing: 0) {
                let n = progress.weeks.count
                Text(trn(n, "in {n} week", "in {n} weeks"))
                if progress.inWeeks > 0 {
                    Text(GoalDoneList.pace(progress))
                }
            }
            .type(Tokens.Typography.caption2)
            .foregroundStyle(.ink3)
        }
        .accessibilityElement(children: .combine)
    }

    /// Twelve columns, the weeks before the goal began left empty; the last column is this week.
    private var columns: some View {
        let weeks = progress.weeks
        let n = weeks.count
        let best = weeks.map(\.done).max() ?? 0
        let height = CGFloat(max(3, min(GoalDoneList.blocks, best)) * 12 - 3)
        let months = GoalDoneList.months(weeks)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<GoalMath.weeks, id: \.self) { c in
                    let k = c - (GoalMath.weeks - n)
                    if k < 0 {
                        Color.clear.frame(width: 16, height: height)
                    } else {
                        column(weeks[k], now: k == n - 1, height: height)
                    }
                }
            }
            // As wide as the page: "now" runs past the last column.
            GoalMonthLabels(labels: Array(repeating: "", count: GoalMath.weeks - n) + months)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }

    private func column(_ week: GoalMath.Week, now: Bool, height: CGFloat) -> some View {
        VStack(spacing: 3) {
            ForEach(0..<min(week.done, GoalDoneList.blocks), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(now ? .ink : .ink3)
                    .frame(width: 16, height: 9)
            }
        }
        .frame(width: 16, height: height, alignment: .bottom)
        .overlay(alignment: .bottom) {
            if week.done == 0 {
                RoundedRectangle(cornerRadius: 1)
                    .fill(.line2)
                    .frame(width: 10, height: 2)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(GoalWords.weekName(week.start, today: today)), \(week.done > 0 ? trn(week.done, "{n} done", "{n} done") : tr("nothing done"))")
    }

    private var list: some View {
        let (rows, more) = GoalDoneList.rows(progress, today: today)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                switch rows[i] {
                case .head(let name):
                    Text(name)
                        .type(Tokens.Typography.caption2, weight: .medium)
                        .foregroundStyle(.ink3)
                        .frame(minHeight: i == 0 ? 20 : 26, alignment: .bottom)
                        .accessibilityAddTraits(.isHeader)
                case .step(let task):
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.icon(10))
                            .foregroundStyle(.ink3)
                            .frame(width: 14, height: 16)
                        Text(task.title)
                            .type(Tokens.Typography.footnote)
                            .foregroundStyle(.ink2)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(GoalWords.doneDay(task.date))
                            .type(Tokens.Typography.caption)
                            .foregroundStyle(.ink3)
                    }
                    .frame(minHeight: 24)
                    .accessibilityElement(children: .combine)
                }
            }
            if more > 0 {
                Text(trn(more, "{n} more before that", "{n} more before that"))
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .frame(minHeight: 30, alignment: .bottom)
            }
        }
    }
}

/// What the page of what was done counts and lists (`HistoryPage` on the web).
enum GoalDoneList {
    /// The most blocks a column draws.
    static let blocks = 6

    enum Row: Hashable {
        case head(String)
        case step(TaskItem)
    }

    /// The steps that fit (twelve rows' room), whole weeks first, each week under its name; and how many are left for
    /// the last line ("12 more before that", the ones done before these weeks included).
    static func rows(_ progress: GoalMath.Progress, today: DayKey) -> (rows: [Row], more: Int) {
        let room = 12 * 24, row = 24, head = 26, moreLine = 30
        let now = today.startOfWeek
        var groups: [(week: DayKey, steps: [TaskItem])] = []
        for t in progress.done {
            let week = min(t.date.startOfWeek, now)
            if groups.last?.week == week { groups[groups.count - 1].steps.append(t) } else { groups.append((week, [t])) }
        }
        var rows: [Row] = []
        var used = 0
        var listed = 0
        fill: for g in groups {
            let h = rows.isEmpty ? head - 6 : head
            if used + h + row + moreLine > room { break }
            rows.append(.head(GoalWords.weekName(g.week, today: today)))
            used += h
            for t in g.steps {
                if used + row + moreLine > room { break fill }
                rows.append(.step(t))
                used += row
                listed += 1
            }
        }
        return (rows, progress.total - listed)
    }

    /// "about 2 a week, best 3" (a pace under one a week keeps a decimal: "about 0.5 a week").
    static func pace(_ progress: GoalMath.Progress) -> String {
        let avg = Double(progress.inWeeks) / Double(max(1, progress.weeks.count))
        let about = avg >= 1 ? GoalWords.number(jsRound(avg)) : GoalWords.number(Double(jsRound(avg * 10)) / 10)
        return "\(tr("about {n} a week", ["n": about])), \(tr("best {n}", ["n": GoalWords.number(progress.weeks.map(\.done).max() ?? 0)]))"
    }

    /// Under each week's column: the month where one begins (and at the first column); "now" under this week when it
    /// names no month.
    static func months(_ weeks: [GoalMath.Week]) -> [String] {
        weeks.indices.map { k in
            let a = weeks[k].start
            let b = a.adding(days: 6)
            var text = ""
            if k == 0 { text = Dates.monthsShort[a.month - 1] } else if a.month != b.month || a.day == 1 { text = Dates.monthsShort[b.month - 1] }
            if k == weeks.count - 1 && text.isEmpty { text = mark("now") }
            return text
        }
    }

    private static func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }
}

/// The month names under the Done columns, each at the column where its month begins. Columns stand 21 pt apart, so two
/// names side by side (the first column's month and the next one's, a month and "now") would run together, the more so
/// with larger text: the later name wins over the first column's, which only says where the chart begins, and "now"
/// over the month before it; any other name that would touch the one before it is left out.
private struct GoalMonthLabels: View {
    /// One per column, "" where none.
    let labels: [String]
    @ScaledMetric(relativeTo: .caption2) private var line: CGFloat = 14

    var body: some View {
        Canvas { context, size in
            var shown: [(x: CGFloat, end: CGFloat, text: GraphicsContext.ResolvedText, first: Bool)] = []
            let step = Tokens.Typography.caption2
            let start = labels.firstIndex { !$0.isEmpty }
            for (c, label) in labels.enumerated() where !label.isEmpty {
                let now = c == labels.count - 1 && label == "now"
                let text = context.resolve(
                    Text(now ? tr(label) : label)
                        .font(.token(step, weight: now ? .medium : .regular))
                        .tracking(step.tracking * step.size)
                        .foregroundStyle(now ? Color.ink : Color.ink3)
                )
                let x = CGFloat(c) * 21
                if let last = shown.last, x < last.end + 4 {
                    guard now || last.first else { continue }
                    shown.removeLast()
                }
                shown.append((x, x + text.measure(in: CGSize(width: .infinity, height: size.height)).width, text, c == start))
            }
            for label in shown {
                context.draw(label.text, at: CGPoint(x: label.x, y: 0), anchor: .topLeading)
            }
        }
        .frame(height: line)
    }
}

// MARK: - What is next

/// What is next for a goal (`NextPage` on the web): this week day by day, the goal's steps already in Tasks and the ones
/// the AI suggests (+ puts one in Tasks), a field for a step of one's own today, and the way to Tasks.
struct GoalNextPage: View {
    let goal: Goal
    /// "Plan with AI", as the open goal has it now.
    let ai: Bool
    let aiOffered: Bool
    let progress: GoalMath.Progress
    let today: DayKey
    let focus: FocusState<GoalSheetField?>.Binding
    let onTurnOn: () -> Void
    let onOpenTasks: () -> Void

    @Environment(GoalStore.self) private var goals
    @Environment(TaskStore.self) private var tasks
    @Environment(Toaster.self) private var toaster
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var title = ""
    /// Steps just added: their + turns into a tick for a moment before they become tasks of the list.
    @State private var adding: Set<String> = []
    /// Tasks just ticked, for as long as the tick is drawn.
    @State private var ticked: Set<String> = []

    /// The steps the AI suggests for this goal this week, still on offer.
    private var offered: [GoalStep] {
        guard ai, aiOffered, goal.ai, !goal.reached else { return [] }
        return goals.steps(for: goal.id)
    }

    var body: some View {
        let offered = self.offered
        let marks = GoalMath.weekMarks(progress.done + progress.open, suggested: offered, today: today)
        let end = marks[marks.count - 1].day
        let doneNow = progress.weeks.last?.done ?? 0
        let planned = progress.open.filter { $0.date <= end }.count
        let items = GoalNextList.items(open: progress.open, offered: offered)
        let shown = items.count > 8 ? Array(items.prefix(7)) : items
        let hidden = items.count - shown.count
        let note = GoalNextList.note(ai: ai, aiOffered: aiOffered, offered: offered.count, planning: goals.planning, rows: shown.count)
        let count = doneNow >= GoalMath.weekSteps ? GoalWords.number(doneNow) : tr("{done} of {total}", ["done": GoalWords.number(doneNow), "total": GoalWords.number(GoalMath.weekSteps)])
        VStack(alignment: .leading, spacing: 0) {
            GoalPageHead(left: tr("Next"), right: tr("this week"))
            days(marks)
                .padding(.top, 14)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(count) \(tr("done"))")
            Text("\(Text(count).fontWeight(.semibold).foregroundStyle(.ink2)) \(tr("done"))\(planned > 0 ? ", \(trn(planned, "{n} more planned", "{n} more planned"))" : "")\(doneNow >= GoalMath.weekSteps ? ", \(tr("a full week"))" : "")")
                .type(Tokens.Typography.caption)
                .foregroundStyle(.ink3)
                .padding(.top, 16)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { item in
                    switch item {
                    case .task(let task): taskRow(task)
                    case .step(let step): stepRow(step)
                    }
                }
                if hidden > 0 {
                    Text(trn(hidden, "{n} more in Tasks", "{n} more in Tasks"))
                        .type(Tokens.Typography.caption)
                        .foregroundStyle(.ink3)
                        .padding(.leading, 28)
                        .frame(minHeight: 32)
                }
                if let note { self.note(note, full: doneNow >= GoalMath.weekSteps) }
            }
            .padding(.top, 10)
            foot
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Parts

    private func days(_ marks: [GoalMath.MarkedDay]) -> some View {
        let letters = Dates.weekdayNames(.least)
        return HStack(spacing: 0) {
            ForEach(marks.indices, id: \.self) { i in
                if i > 0 { Spacer(minLength: 0) }
                let m = marks[i]
                VStack(spacing: 7) {
                    Text(letters[i])
                        .type(Tokens.Typography.caption2, weight: m.today ? .semibold : .medium)
                        .foregroundStyle(m.today ? .ink : .ink3)
                    mark(m.mark)
                        .frame(width: 22, height: 22)
                }
                .frame(width: 24)
            }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func mark(_ mark: GoalMath.DayMark) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        switch mark {
        case .done: shape.fill(.ink)
        case .plan: shape.strokeBorder(.ink2, lineWidth: 1.5)
        case .suggested: shape.strokeBorder(.ink3, style: StrokeStyle(lineWidth: 1.25, dash: [3, 2.2]))
        case .none: shape.fill(.line2)
        }
    }

    private func stepRow(_ step: GoalStep) -> some View {
        let added = adding.contains(step.id)
        return HStack(spacing: 10) {
            Spark(size: 12)
                .foregroundStyle(.ink3)
                .frame(width: 18, height: 18)
            rowWords(step.title, "\(GoalWords.stepDay(max(step.day, today), today: today)), \(GoalWords.minutes(step.minutes))")
            Button {
                take(step)
            } label: {
                ZStack {
                    Image(systemName: Icon.plus)
                        .font(.icon(12))
                        .opacity(added ? 0 : 1)
                        .rotationEffect(.degrees(added ? 90 : 0))
                        .scaleEffect(added ? 0.6 : 1)
                    Image(systemName: "checkmark")
                        .font(.icon(11))
                        .opacity(added ? 1 : 0)
                        .scaleEffect(added ? 1 : 0.6)
                }
                .foregroundStyle(added ? .ink3 : .ink2)
                .frame(width: 26, height: 26)
                .background {
                    Circle().fill(.elevated).overlay(Circle().strokeBorder(.line2, lineWidth: 1)).opacity(added ? 0 : 1)
                }
                .animation(Motion.choose(Motion.out(0.3), reduceMotion: reduceMotion), value: added)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(added)
            .padding(.trailing, -9)
            .accessibilityLabel(tr("Add “{title}” to Tasks", ["title": step.title]))
        }
        .frame(minHeight: 46)
    }

    private func taskRow(_ task: TaskItem) -> some View {
        HStack(spacing: 10) {
            Button { tick(task) } label: {
                CheckCircle(checked: ticked.contains(task.id), size: 18)
                    .contentShape(Rectangle().inset(by: -13))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Mark “{title}” as done", ["title": task.title]))
            rowWords(task.title, "\(tr("in Tasks")), \(Phrase.day(GoalWords.stepDay(task.date, today: today)))")
        }
        .frame(minHeight: 46)
    }

    /// Done, right here: once its tick has been seen it goes over to what was done.
    private func tick(_ task: TaskItem) {
        guard !ticked.contains(task.id) else { return }
        Haptics.ticked(true)
        ticked.insert(task.id)
        let tasks = tasks, toaster = toaster
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 520))
            let undo = tasks.toggle(task.id)
            ticked.remove(task.id)
            let said = tr("“{title}” is done", ["title": TaskStore.quoted(task.title)])
            if let undo { toaster.show(said, action: tr("Undo")) { _ = tasks.undo(undo) } } else { toaster.show(said) }
        }
    }

    private func rowWords(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink)
                .lineLimit(2)
            Text(detail)
                .type(Tokens.Typography.caption2)
                .foregroundStyle(.ink3)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func note(_ note: GoalNextList.Note, full: Bool) -> some View {
        switch note {
        case .off:
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("AI planning is off. Turn it on, and small steps for this goal show up here and in Tasks."))
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink2)
                Button(action: onTurnOn) {
                    HStack(spacing: 4) {
                        Spark(size: 11)
                        Text(tr("Turn it on")).underline(color: .ink4)
                    }
                    .type(Tokens.Typography.caption, weight: .medium)
                    .foregroundStyle(.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goal.turnOn")
            }
            .padding(.top, 8)
        case .busy:
            HStack(spacing: 6) {
                Spark(size: 11)
                    .modifier(Breathing(active: !reduceMotion))
                Text(tr("Planning this week’s steps…"))
            }
            .type(Tokens.Typography.caption)
            .foregroundStyle(.ink2)
            .padding(.top, 8)
        case .limit:
            Text(tr("Today’s AI tokens are used up. This week’s steps will come tomorrow."))
                .type(Tokens.Typography.caption)
                .foregroundStyle(.ink2)
                .padding(.top, 8)
        case .empty:
            Text(full ? tr("A full week. Nothing more is needed.") : tr("Nothing planned yet. Add a step below, or from Tasks."))
                .type(Tokens.Typography.caption)
                .foregroundStyle(.ink2)
                .padding(.top, 8)
        }
    }

    /// A step of one's own for today, and the way to Tasks (under it, at the largest text: side by side the field would
    /// be a few letters wide).
    private var foot: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
        return row {
            HStack(spacing: 8) {
                Image(systemName: Icon.plus)
                    .font(.icon(11))
                    .foregroundStyle(.ink2)
                    .frame(width: 18, height: 18)
                    .background(.elevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                    .accessibilityHidden(true)
                // Return adds the step and the keyboard stays for the next one, as in Tasks.
                TitleField(tr("Add a step for today"), text: $title, prompt: Text(tr("Add a step for today")).foregroundStyle(.ink3), onReturn: addOwn)
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink)
                    .lineLimit(1...4)
                    .submitLabel(.return)
                    .focused(focus, equals: .step)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("goal.step")
            }
            .id(GoalSheetField.step)
            Button(action: onOpenTasks) {
                HStack(spacing: 4) {
                    Text(tr("Open Tasks"))
                    Image(systemName: "arrow.right").font(.icon(10))
                }
                .type(Tokens.Typography.caption, weight: .medium)
                .foregroundStyle(.ink2)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityIdentifier("goal.openTasks")
        }
    }

    // MARK: Doing

    /// A suggested step: its + turns into a tick, and a moment later it is a task at the top of its day (today, for a
    /// day gone by), tied to the goal, with Undo; Tasks then offers no other step of this goal today. Closing the sheet
    /// meanwhile doesn't lose it.
    private func take(_ step: GoalStep) {
        guard !adding.contains(step.id) else { return }
        adding.insert(step.id)
        Haptics.add()
        let tasks = tasks, goals = goals, toaster = toaster, today = today, habits = model.habits
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(480))
            let notice = tasks.takeStep(step, today: today) {
                goals.giveBack(step)
                habits?.rest(step.goalId, today: today, false)
            }
            goals.take(step)
            habits?.rest(step.goalId, today: today, true)
            if let undo = notice.undo {
                toaster.show(notice.message, action: tr("Undo")) { _ = tasks.undo(undo) }
            } else {
                toaster.show(notice.message)
            }
            adding.remove(step.id)
        }
    }

    /// A step of one's own: a task at the top of today, tied to the goal (⌘Z / shake takes it back).
    private func addOwn() {
        let words = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return }
        Haptics.add()
        tasks.rememberAdded([tasks.createAtTop(title: words, date: today, goalId: goal.id).id])
        title = ""
    }
}

/// What the page of what is next lists and says (`NextPage` on the web).
enum GoalNextList {
    enum Item: Identifiable, Hashable {
        case task(TaskItem)
        case step(GoalStep)

        var id: String {
            switch self {
            case .task(let t): t.id
            case .step(let s): s.id
            }
        }

        var day: DayKey {
            switch self {
            case .task(let t): t.date
            case .step(let s): s.day
            }
        }

        var isTask: Bool { if case .task = self { true } else { false } }
    }

    /// The note under the list: AI planning is off; the AI is planning; today's tokens are used up; nothing to list.
    enum Note: Equatable {
        case off, busy, limit, empty
    }

    /// The goal's open tasks and the steps on offer, soonest first; on one day, what is already in Tasks first.
    static func items(open: [TaskItem], offered: [GoalStep]) -> [Item] {
        let all = open.map(Item.task) + offered.map(Item.step)
        return all.enumerated().sorted { a, b in
            if a.element.day != b.element.day { return a.element.day < b.element.day }
            if a.element.isTask != b.element.isTask { return a.element.isTask }
            return a.offset < b.offset
        }.map(\.element)
    }

    static func note(ai: Bool, aiOffered: Bool, offered: Int, planning: GoalStore.Planning, rows: Int) -> Note? {
        if !ai && aiOffered && rows <= 2 { return .off }
        if ai && offered == 0 && planning == .busy { return .busy }
        if ai && offered == 0 && planning == .limit { return .limit }
        return rows == 0 ? .empty : nil
    }
}

/// The small head of a page of the open goal: "Done … since Sep 21", "Next … this week".
struct GoalPageHead: View {
    let left: String
    let right: String

    var body: some View {
        HStack {
            Text(left)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Text(right)
        }
        .type(Tokens.Typography.caption, weight: .medium)
        .tracking(0.2)
        .foregroundStyle(.ink3)
        .frame(minHeight: 22)
    }
}

/// The spark while the AI plans: it breathes.
private struct Breathing: ViewModifier {
    let active: Bool
    @State private var low = false

    func body(content: Content) -> some View {
        content
            .opacity(low ? 0.35 : 1)
            .onAppear {
                guard active else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { low = true }
            }
    }
}
