import SwiftUI

/// One row of the day's list.
struct DayEntry: Identifiable {
    enum Kind {
        /// A past day: "2 left open on this day", with the way to bring them along.
        case leftOpen([TaskItem])
        /// What is on the person's calendar that day.
        case events([DayEvent])
        /// "New task", or the new task being written.
        case newTask
        /// A task, and whether it can go up or down among the open ones (nil: it stays where it is).
        case task(TaskItem, Order?)
        /// iPhone: where a task written in the bar at the bottom will land. With `groups` under it no place is made for it ahead of
        /// time: they stay where they are.
        case landing(open: Bool, groups: Bool = false)
        /// One quiet sentence where nothing is left.
        case cleared(String)
        case fold(Fold, count: Int, open: Bool)
        /// The groups side by side in one line under the tasks, and what can be done with all of the open one.
        case groups([Group])
        case whole(Fold)
        /// Something the day could also hold.
        case offer(DayOffer)
        /// "Show 40 more".
        case more(Int)
        /// The first visit: the agent, and what it asks.
        case hello
        /// And what it tells them after it, one thing at a time.
        case lesson(FirstSteps.Lesson)
    }

    enum Fold {
        /// "Suggested for today": its words name the day.
        case suggested(String)
        case earlier, done

        var isSuggested: Bool { if case .suggested = self { true } else { false } }

        var label: String {
            switch self {
            case .suggested(let words): words
            case .earlier: tr("From earlier days")
            case .done: tr("Done")
            }
        }

        /// In one line with the others.
        var word: String {
            switch self {
            case .suggested: tr("Suggested")
            case .earlier: tr("Earlier")
            case .done: tr("Done")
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

    struct Group: Identifiable {
        let fold: Fold
        let count: Int
        let open: Bool
        var id: String { fold.identifier }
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
    /// A task from an earlier day, among today's: the day it was planned for ("Wed, Nov 11").
    var from: String?
    /// The last of those: the fold's space under it.
    var foot = false
    /// Said just now for another day (Speak): put among this day's own tasks, it becomes one of them.
    var guest = false
    /// A done task's place on the shelf they lie on.
    var shelf: ShelfPlace?

    /// A task the keyboard's ↑ ↓ go through.
    var visibleTaskID: String? {
        if case .task(let task, _) = kind { task.id } else { nil }
    }

    /// An open task with others to trade places with: it can be held and dragged.
    var moves: Bool {
        if case .task(_, let order?) = kind { order.up || order.down } else { guest }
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
        /// What was just said into this list (Speak), in that order, and the tasks of it that are for other days.
        var said: [String] = []
        var guests: [TaskItem] = []
        /// More of it may still be coming.
        var talking = false
        /// "New task" at the top (iPad, as the web); iPhone writes new tasks in the bar at the bottom.
        var newTaskRow = true
        /// The place a new task lands in, after what's left (iPhone), and whether it's open (one is being written).
        var landing: Bool?
        var composing = false
        /// What is on the person's calendar that day (`CalendarDesk`).
        var events: [DayEvent] = []
        /// What the day could also hold, and whether it shows.
        var offers: [DayOffer] = []
        var offersOpen = true
        /// Today: every task still open from an earlier day, in the order shown (`earlier(open:going:)`).
        var carried: [TaskItem] = []
        var earlierOpen = false
        var earlierShown = DayEntry.firstEarlier
        var doneOpen = true
        /// Under Month's numbers: only the day's own tasks.
        var inMonth = false
        /// The day has come from the server, now or at another time: only then is it called empty, or done. And why it
        /// hasn't: there is no connection.
        var read = true
        var offline = false
    }

    /// The day's rows, top to bottom: what's left open on a past day; "New task"; what's left (or one sentence when
    /// nothing is); what is suggested for the day; today's tasks from earlier days, folded; what's done, folded.
    static func rows(_ input: Input) -> [DayEntry] {
        let day = input.day, today = input.today
        let past = day < today
        let isToday = day == today
        let isOpen = { (task: TaskItem) in !task.done || input.settling.contains(task.id) }
        let sorted = TaskSorting.inOrder(input.stored + input.leaving)
        let own = sorted.filter(isOpen)
        let said = Self.said(input.said, own: own, guests: input.guests.filter(isOpen))
        let leading = Set(said.map(\.id))
        let open = said + own.filter { !leading.contains($0.id) }
        // (one for another day that is ticked meanwhile is in sight here, too)
        let done = (sorted + input.guests).filter { !isOpen($0) }
        let leavingIDs = Set(input.leaving.map(\.id))

        var out: [DayEntry] = []
        let leftOpen = sorted.filter { !$0.done && !leavingIDs.contains($0.id) }
        if past, !leftOpen.isEmpty, !input.inMonth { out.append(DayEntry(id: "left-open", kind: .leftOpen(leftOpen))) }

        if input.newTaskRow { out.append(DayEntry(id: "new", kind: .newTask)) }
        if !input.events.isEmpty { out.append(DayEntry(id: "events", kind: .events(input.events))) }

        // A task can go one place up or down among the open ones (not while its tick plays).
        let reorderable = own.filter { !$0.done && !leavingIDs.contains($0.id) }
        out += open.map { task in
            let at = reorderable.firstIndex { $0.id == task.id }
            return DayEntry(id: task.id, kind: .task(task, at.map { Order(up: $0 > 0, down: $0 < reorderable.count - 1) }),
                            guest: task.date != day && !task.done)
        }

        if open.isEmpty, !input.composing, !input.talking, let words = cleared(input) {
            out.append(DayEntry(id: "cleared", kind: .cleared(words)))
        }
        if let writing = input.landing { out.append(DayEntry(id: LandingRoom.id, kind: .landing(open: writing))) }

        if !input.offers.isEmpty {
            let words = isToday ? tr("Suggested for today") : day == today.adding(days: 1) ? tr("Suggested for tomorrow") : tr("Suggested for this day")
            out.append(DayEntry(id: "fold.suggested", kind: .fold(.suggested(words), count: input.offers.count, open: input.offersOpen)))
            if input.offersOpen {
                out += input.offers.map { DayEntry(id: "offer.\($0.id)", kind: .offer($0)) }
            }
        }

        let carried = isToday ? input.carried : []
        if !carried.isEmpty {
            out.append(DayEntry(id: "fold.earlier", kind: .fold(.earlier, count: carried.count, open: input.earlierOpen)))
            if input.earlierOpen {
                let shown = Array(carried.prefix(input.earlierShown))
                let more = carried.count - shown.count
                for (i, task) in shown.enumerated() {
                    out.append(DayEntry(id: task.id, kind: .task(task, nil), from: planned(task.date, today: today),
                                        foot: i == shown.count - 1 && more == 0))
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

    /// The groups' heads gather in one line where the first of them stood, with the rows of the open one after it.
    static func gathered(_ rows: [DayEntry]) -> [DayEntry] {
        var groups: [Group] = []
        var first: Int?
        var out: [DayEntry] = []
        var done: [Int] = []
        for row in rows {
            guard case .fold(let fold, let count, let open) = row.kind else {
                if groups.last?.id == Fold.done.identifier { done.append(out.count) }
                out.append(row)
                continue
            }
            if first == nil { first = out.count }
            groups.append(Group(fold: fold, count: count, open: open))
        }
        for i in done { out[i].shelf = ShelfPlace(first: i == done.first, last: i == done.last) }
        guard let first else { return rows }
        out.insert(DayEntry(id: "groups", kind: .groups(groups)), at: first)
        if let i = out.firstIndex(where: { $0.id == LandingRoom.id }) { out[i] = DayEntry(id: LandingRoom.id, kind: .landing(open: false, groups: true)) }
        if let open = groups.first(where: \.open), open.count > 1, open.id != Fold.done.identifier {
            out.insert(DayEntry(id: "whole", kind: .whole(open.fold)), at: first + 1)
        }
        return out
    }

    /// What stands under the day's tasks: the line of groups, and the rows of the open one.
    static func underTasks(_ rows: [DayEntry]) -> Set<String> {
        guard let first = rows.firstIndex(where: { if case .groups = $0.kind { true } else { false } }) else { return [] }
        return Set(rows[first...].map(\.id))
    }

    /// Said for days that haven't been read, without a connection (`NotLoaded` on the web). (`tr` where it is shown.)
    static let offline = mark("You’re offline. Your tasks will show up when you’re back.")

    /// The one quiet sentence where nothing is left: what the day held, or that nothing is planned yet. Nil: the day is
    /// still on its way.
    private static func cleared(_ input: Input) -> String? {
        let day = input.day, today = input.today
        guard input.read else { return input.offline ? tr(offline) : nil }
        guard input.stored.isEmpty else { return day == today ? tr("All done for today.") : tr("Everything on this day is done.") }
        if input.inMonth { return tr("Nothing planned.") }
        if day < today { return tr("Nothing was planned on this day.") }
        // (with tasks from earlier days under it, today isn't empty: only its own list is)
        if day == today { return input.carried.isEmpty ? tr("Nothing planned for today.") : tr("Nothing planned yet.") }
        return day == today.adding(days: 1) ? tr("Nothing planned for tomorrow yet.") : tr("Nothing planned for {day} yet.", ["day": Dates.dayTo(day)])
    }

    /// What was just said leads the list in the order it was said, whatever day it is for: a task for another day keeps its
    /// place in that order, and the day's own stand among themselves as they stand in their day, where they can be moved
    /// by hand meanwhile. One put under tasks that weren't said stays there.
    static func said(_ ids: [String], own: [TaskItem], guests: [TaskItem]) -> [TaskItem] {
        let all = Set(ids)
        var leading = own.prefix { all.contains($0.id) }
        let places = Set(leading.map(\.id))
        return ids.compactMap { id in
            places.contains(id) ? leading.popFirst() : guests.first { $0.id == id }
        }
    }

    /// The day of a task shown in another day's list, as short as it can be said: "Tomorrow", "Friday", "Jan 4".
    static func words(for date: DayKey, today: DayKey) -> String {
        if let near = Dates.relative(date, today: today) { return near }
        return (1..<7).contains(date.days(since: today)) ? Dates.dayName(date) : Dates.short(date)
    }

    /// The day a task left open was planned for, as it stands under its title among today's: "Yesterday", "Wed, Nov 11", or
    /// "Mon, Oct 20, 2025" from another year.
    static func planned(_ date: DayKey, today: DayKey) -> String {
        Dates.relative(date, today: today) ?? Dates.medium(date) + Dates.otherYear(date, today: today)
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

    /// Every task left open on an earlier day: the most recent day first, and within a day in the order they were added
    /// (`carried` on the web). `going`: those just ticked there, or sent to another day, which show until they have gone.
    static func earlier(open: [TaskItem], going: [TaskItem] = []) -> [TaskItem] {
        var listed = Set<String>()
        return (open + going).filter { listed.insert($0.id).inserted }
            .sorted { $0.date != $1.date ? $0.date > $1.date : TaskSorting.addedBefore($0, $1) }
    }
}

/// A task held and dragged to another place among its day's open ones, as the List hands it over.
@MainActor
@Observable
final class DayDrag {
    /// A task let go outside the open ones, in the row it landed in.
    private var landed: (row: DayEntry.ID, index: Int)?

    /// How long the system takes to set a dragged row down.
    private static let settingDown: TimeInterval = 1

    /// The day's rows as the list shows them.
    func shown(_ entries: [DayEntry]) -> [DayEntry] {
        guard let landed, let at = entries.firstIndex(where: { $0.id == landed.row }) else { return entries }
        var rows = entries
        let row = rows.remove(at: at)
        rows.insert(row, at: min(landed.index, rows.count))
        return rows
    }

    /// The task in the row at `row` was let go before the row at `index`: it takes that place among the day's open tasks (the
    /// last one, let go anywhere below them). Back where it was, nothing happened. `now` are the rows as they stand after it.
    func place(_ row: Int, before index: Int, in entries: [DayEntry], on day: DayKey, _ actions: TaskActions, now: () -> [DayEntry]) {
        guard case .task(let moved, _) = entries[row].kind, let task = actions.store.task(moved.id), !task.done else { return }
        func open(before end: Int) -> Int {
            entries.prefix(end).count { entry in
                guard case .task(let other, _) = entry.kind else { return false }
                return !other.done && other.id != task.id && other.date == day
            }
        }
        let at = open(before: index)
        if at != open(before: row) || task.date != day { actions.place(task, on: day, at: at) }
        // The list sets the row down where it made room. Outside the open tasks (under a head, say) it lies there until
        // that is over, and then goes to its own place.
        let down = index > row ? index - 1 : index
        guard now().firstIndex(where: { $0.id == entries[row].id }) != down else { return }
        landed = (entries[row].id, down)
        Task {
            try? await Task.sleep(for: .seconds(Self.settingDown))
            animated(TaskActions.motion(Motion.settle)) { landed = nil }
        }
    }
}
