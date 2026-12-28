import Foundation

extension Rhythm {
    /// What is said once it is written down: "Repeats: every day", "On 30 days, until January 24".
    @MainActor
    func said(from day: DayKey, today: DayKey) -> String {
        guard let count else { return TaskStore.spreadWords(on(day)) }
        return TaskStore.spreadWords(count, Run.dates(from: day, count: count, on: on(day)).last ?? day, today: today)
    }
}

/// One thing on many days (`Run`): begun, changed, given up, and kept in step with the days that really came.
extension TaskStore {
    func run(ofGoal goalId: String) -> Run? { Run.current(of: tasks(ofGoal: goalId)) }

    /// The run a task belongs to.
    func run(of task: TaskItem) -> Run? {
        guard let mark = Run.Mark(task.id) else { return nil }
        return Run.all(in: tasks.values.filter { Run.Mark($0.id)?.run == mark.run }).first
    }

    /// A task, and the rest of its days where it is for many.
    func besides(_ id: String) -> [String] {
        guard let run = Run.Mark(id)?.run else { return [id] }
        return [id] + tasks.keys.filter { $0 != id && Run.Mark($0)?.run == run }.sorted()
    }

    /// What one of many days is given, its words or its size, is for the days after it too.
    func passOn(_ id: String, _ patch: TaskPatch) {
        guard let task = tasks[id], let run = Run.Mark(id)?.run else { return }
        for other in tasks.values where other.date > task.date && !other.done && Run.Mark(other.id)?.run == run { edit(other.id, patch) }
    }

    /// One of many days takes the size its thing had on another of them. Whether there was one.
    func sizedAsBefore(_ task: TaskItem) -> Bool {
        guard let run = run(of: task), let like = (run.done.reversed() + run.open).first(where: { $0.size != nil }), let size = like.size else { return false }
        edit(task.id, TaskPatch(size: .to(size, by: like.sizeBy ?? .ai)))
        return true
    }

    /// A tick a day, `count` of them from `day` on. `like`: a task that is there already and becomes the first of them.
    @discardableResult
    func begin(_ title: String, notes: String = "", size: TaskSize? = nil, sizeBy: SizeBy = .me, goalId: String? = nil, from day: DayKey, count: Int,
               on days: Weekdays, endless: Bool = false, position: Double? = nil, run: String = Run.Mark.newRun(), index: Int = 0,
               without: Set<DayKey> = []) -> [TaskItem] {
        // (Its numbers have an end though it has none: it goes on as another one.)
        let (run, index) = index + count > Run.Mark.last ? (Run.Mark.newRun(), 0) : (run, index)
        return Run.dates(from: day, count: min(count, Run.most(on: days)), on: days, without: without).enumerated().map { i, date in
            create(id: Run.Mark.id(run: run, index: index + i, days: days, endless: endless), title: title, notes: notes, date: date,
                   position: i == 0 ? position : nil, goalId: goalId, size: size, sizeBy: sizeBy)
        }
    }

    /// What was written says how often (`Rhythm`): so many times, or, where it doesn't say, with no end.
    func begin(_ rhythm: Rhythm, _ title: String, notes: String, size: TaskSize?, sizeBy: SizeBy, goalId: String?, from day: DayKey, position: Double?) -> [TaskItem] {
        let days = rhythm.on(day)
        return begin(title, notes: notes, size: size, sizeBy: sizeBy, goalId: goalId, from: day, count: rhythm.count ?? Run.ahead(on: days), on: days,
                     endless: rhythm.count == nil, position: position)
    }

    /// A task that is there already, on many days: it is the first of them. (One that is done stays, and the rest begin the day
    /// after.) `count`: so many times, or `Run.always`.
    func spread(_ id: String, count: Int, on days: Weekdays, today: DayKey) -> Notice? {
        let endless = count == Run.always, count = endless ? Run.ahead(on: days) : count
        guard let task = task(id), count > 1 else { return nil }
        let first = max(task.date, today), made: [TaskItem]
        if task.done {
            made = begin(task.title, notes: task.notes, size: task.size, sizeBy: task.sizeBy ?? .me, goalId: task.goalId, from: max(task.date.adding(days: 1), today),
                         count: endless ? count : count - 1, on: days, endless: endless)
        } else {
            remove(task.id)
            made = begin(task.title, notes: task.notes, size: task.size, sizeBy: task.sizeBy ?? .me, goalId: task.goalId, from: first, count: count, on: days,
                         endless: endless, position: TaskSorting.place(of: task))
        }
        let undo = remember(tr("Not repeated any more")) { [weak self] in
            guard let self else { return false }
            for one in made where self.tasks[one.id] != nil { remove(one.id) }
            if self.tasks[task.id] == nil { restore(task) }
            return true
        }
        return Notice(message: endless ? Self.spreadWords(days) : Self.spreadWords(count, made.last?.date ?? today, today: today), undo: undo, added: made.first?.id)
    }

    /// "Repeats: every day"
    static func spreadWords(_ days: Weekdays) -> String {
        let words = RunWords.days(days)
        return tr("Repeats: {days}", ["days": days == .every || days == .working || days.monthDay != nil ? words.prefix(1).lowercased() + words.dropFirst() : words])
    }

    /// "On 30 days, until January 24"
    static func spreadWords(_ count: Int, _ last: DayKey, today: DayKey) -> String {
        trn(count, "On {n} day, until {date}", "On {n} days, until {date}", ["date": Dates.dayMonth(last)])
    }

    /// Another number of days, or other days of the week. What is done stays; the rest is laid out anew from today on.
    func change(_ run: Run, count: Int, on days: Weekdays, today: DayKey) {
        guard let like = run.open.first ?? run.done.last else { return }
        guard count != Run.always, !run.endless else {
            // (With no end, or with one from now on: what is ahead is laid out anew.)
            let endless = count == Run.always
            for task in run.open { remove(task.id) }
            begin(like.title, notes: like.notes, size: like.size, sizeBy: like.sizeBy ?? .me, goalId: like.goalId, from: today,
                  count: endless ? Run.ahead(on: days) : max(1, count - (run.endless ? 0 : run.done.count)), on: days, endless: endless,
                  run: run.id, index: highest(run) + 1, without: Set(run.done.map(\.date)))
            return
        }
        let left = max(0, min(count, max(run.done.count, Run.most(on: days))) - run.done.count), free = Set(run.done.map(\.date))
        if days == run.days {
            // The days it has stand; at the end some come or go.
            for task in run.open.dropFirst(left) { remove(task.id) }
            guard left > run.open.count else { return }
            let next = (run.ends ?? today).adding(days: 1)
            begin(like.title, notes: like.notes, size: like.size, sizeBy: like.sizeBy ?? .me, goalId: like.goalId, from: max(next, today), count: left - run.open.count,
                  on: days, run: run.id, index: highest(run) + 1)
        } else {
            for task in run.open { remove(task.id) }
            begin(like.title, notes: like.notes, size: like.size, sizeBy: like.sizeBy ?? .me, goalId: like.goalId, from: today, count: left, on: days,
                  run: run.id, index: highest(run) + 1, without: free)
        }
    }

    private func highest(_ run: Run) -> Int { (run.done + run.open).compactMap { Run.Mark($0.id)?.index }.max() ?? 0 }

    /// Its days ahead go; the days done stay. `leaving`: what is on that day, or was missed before it, stays too, as a task like
    /// any other. Undo puts them back.
    @discardableResult
    func giveUp(_ run: Run, leaving day: DayKey? = nil) -> Notice {
        let left = day.flatMap { day in run.open.first { $0.date <= day } }
        for task in run.open { remove(task.id) }
        var plain = left
        plain?.id = TaskItem.newID()
        if let plain { restore(plain) }
        onRunGiven?(run, true)
        let gone = run.open.count - (left == nil ? 0 : 1)
        let undo = remember(run.endless ? tr("It repeats again") : trn(run.open.count, "{n} day is back", "{n} days are back")) { [weak self] in
            guard let self else { return false }
            let now = plain.flatMap { self.tasks[$0.id] }
            if let now { remove(now.id) }
            for var task in run.open where self.tasks[task.id] == nil {
                if task.id == left?.id, let now { task.done = now.done }
                restore(task)
            }
            onRunGiven?(run, false)
            return !run.open.isEmpty
        }
        return Notice(message: gone == 0 || run.endless ? tr("Not repeated any more") : trn(gone, "Took {n} day off the list", "Took {n} days off the list"), undo: undo)
    }

    /// The goal is reached before its last day, or gone: the days ahead go with it. They are at hand while the app runs, for when it
    /// is opened again.
    func restDays(ofGoal goalId: String) {
        guard let run = run(ofGoal: goalId) else { return }
        resting[goalId] = run.open
        for task in run.open { remove(task.id) }
    }

    func wakeDays(ofGoal goalId: String) {
        for task in resting.removeValue(forKey: goalId) ?? [] where tasks[task.id] == nil { restore(task) }
    }

    /// Its next day is ticked: today's, or, with that done, one that was done and not ticked in time. Or the one ticked last is
    /// opened again. Whether that was the last of them all.
    @discardableResult
    func tick(_ run: Run, _ on: Bool, today: DayKey) -> Bool {
        guard on else {
            guard let task = run.done.last else { return false }
            setDone(task.id, false)
            // (A day gone by isn't left open: it goes to the end like one that was missed.)
            if task.date < today { settleRuns(today: today) }
            return false
        }
        guard let task = run.open.first else { return false }
        var day = today
        if run.doneOn(today) != nil, let first = run.done.first?.date {
            let taken = Set(run.done.map(\.date))
            var before = today.adding(days: -1)
            while before >= first, taken.contains(before) { before = before.adding(days: -1) }
            if before >= first { day = before }
        }
        edit(task.id, TaskPatch(date: day == task.date ? nil : day, done: true))
        // (One done ahead of its day leaves that day free: the last one takes it, and the run ends sooner.)
        if task.date > today, let last = run.open.last, last.id != task.id { move(last.id, to: task.date) }
        remember(tr("“{title}” is open again", ["title": Self.quoted(task.title)])) { [weak self] in
            guard let self, self.tasks[task.id]?.done == true else { return false }
            edit(task.id, TaskPatch(date: task.date, done: false))
            return true
        }
        return run.open.count == 1
    }

    /// What was missed goes to the end: a run is so many times, and a day that didn't happen is no debt. (Asked for once the days ahead
    /// are known.)
    func settleRuns(today: DayKey) {
        let runs = Run.all(in: tasks.values.filter { $0.id.utf8.count == 36 && $0.id.dropFirst(14).first == "8" })
        for run in runs {
            let missed = run.open.filter { $0.date < today && !waits($0, before: today) }
            if !missed.isEmpty {
                let taken = Set((run.done + run.open).map(\.date).filter { $0 >= today })
                for (task, day) in zip(missed, Run.dates(from: today, count: missed.count, on: run.days, without: taken)) { move(task.id, to: day) }
            }
            if run.endless { goOn(run, today: today) }
        }
    }

    /// The rent of the 1st, still to be paid on the 3rd: of something with no end the one that was missed waits as any task does, until the
    /// next one is there.
    func waits(_ task: TaskItem, before day: DayKey) -> Bool {
        guard !task.done, task.date < day, let mark = Run.Mark(task.id), mark.endless else { return false }
        return !tasks.values.contains { $0.date > task.date && $0.date <= day && $0.id != task.id && Run.Mark($0.id)?.run == mark.run }
    }

    /// Its days go by, and more of them follow. (Only with all of them at hand: their numbers go on from the last. One that was given
    /// up has nothing ahead any more.)
    private func goOn(_ run: Run, today: DayKey) {
        guard knows(today...today.adding(days: 365)), let run = Run.all(in: tasks.values.filter { Run.Mark($0.id)?.run == run.id }).first else { return }
        let ahead = run.open.filter { $0.date >= today }
        guard Run.runsShort(ahead.count, on: run.days), let last = ahead.last else { return }
        begin(last.title, notes: last.notes, size: last.size, sizeBy: last.sizeBy ?? .me, goalId: last.goalId, from: last.date.adding(days: 1),
              count: Run.ahead(on: run.days) - ahead.count, on: run.days, endless: true, run: run.id, index: highest(run) + 1)
    }
}
