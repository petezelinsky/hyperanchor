import Foundation

/// What the agent can do by itself when Claude doesn't answer: the things that stand ready over its field, and the same asked for in
/// simple words, worked out right here from the person's own days. A day is planned from what they keep coming back to, the steps their
/// goals have on offer and what was left open, or, with none of these, an hour for a goal; a day is made lighter by moving what is
/// largest to the quietest days near it. nil: there is nothing to go by, and that needs Claude after all. It answers as the server
/// does, so everything after that is the same.
struct OwnPlan {
    enum Ask: Hashable, Sendable {
        case plan([DayKey]), lighter(DayKey), back
        /// The next step of a goal, by its id.
        case step(String)
        /// One thing more on each of these days, whatever is there.
        case more([DayKey])

        /// What simple words ask for, in the app's languages: "Plan tomorrow", «разгрузи сегодня», "One more". nil: that is for Claude.
        static func read(_ words: String, _ now: AgentReading.Now, goals: [Goal]) -> Ask? {
            let said = words.lowercased(), read = AgentReading.read(words, now)
            func has(_ parts: String...) -> Bool { parts.contains(where: said.contains) }
            // (A week at a time.)
            let days = Array(read.days.filter { $0 >= now.today }.prefix(7)), named = AgentReading.names(words, now)
            if has("lighter", "lighten", "easier", "разгруз", "полегче", "легче", "lżej", "odciąż", "лягч", "разгруж") { return .lighter(named ? days.first ?? now.today : now.today) }
            if has("bring back", "overdue", "what’s left", "what's left", "что осталось", "просроч", "zaległ", "co zostało", "што засталося") { return .back }
            if has("step", "шаг", "krok", "крок"), let goal = goals.first(where: { said.contains($0.title.lowercased()) }) { return .step(goal.id) }
            guard !days.isEmpty, let ask = read.ask else { return nil }
            if has("one more", "another", "ещё од", "еще од", "ещё за", "еще за", "jeszcze jed", "яшчэ ад") { return .more(days) }
            return named && ask == .plan ? .plan(days) : nil
        }
    }

    let today: DayKey
    /// Today is nearly over: what names no day begins with tomorrow.
    var evening = false
    /// The tasks from today on, and those left open before it.
    var ahead: [TaskItem]
    var left: [TaskItem]
    /// The goals' steps on offer.
    var steps: [GoalStep] = []
    /// The goals still ahead that aren't ticked every day, for when nothing else is there: an hour for one of them is always a step.
    var goals: [Goal] = []
    /// What their own history has for a day.
    var habits: [DayKey: DayHabits] = [:]
    /// What they said no to today (`Suggest.habitKey`): it isn't put before them again.
    var refused: Set<String> = []

    /// From here on.
    private var first: DayKey { evening ? today.adding(days: 1) : today }

    func events(for ask: Ask, says: String) -> [AgentEvent]? {
        let events: [AgentEvent] = switch ask {
        case .plan(let days): plan(days.filter { $0 >= today })
        case .lighter(let day): lighter(day)
        case .back: back()
        case .step(let goal): step(goal)
        case .more(let days): plan(Array(days.filter { $0 >= today }.prefix(3)), more: true)
        }
        return events.isEmpty ? nil : events + [.say(says)]
    }

    /// `more`: one thing more on each, however many it has.
    private func plan(_ days: [DayKey], more: Bool = false) -> [AgentEvent] {
        var events: [AgentEvent] = [], steps = steps, left = Self.once(left).filter { !refused.contains(Suggest.habitKey($0.title)) }, turn = 0
        for day in days {
            let here = ahead.filter { $0.date == day }, known = habits[day] ?? DayHabits()
            var there = Set(here.map { Suggest.habitKey($0.title) }).union(refused), goals = Set(here.compactMap(\.goalId))
            var room = more ? 1 : max(1, min(5, max(3, known.usual)) - here.count), put: [AgentEvent] = []
            for habit in known.habits where room > 0 && !there.contains(habit.key) {
                put.append(.add(.init(title: habit.title, date: day, size: size(habit.key), goalId: habit.goalId), stepId: nil))
                there.insert(habit.key)
                habit.goalId.map { _ = goals.insert($0) }
                room -= 1
            }
            // (One step a goal on a day.)
            for step in steps where room > 0 && !goals.contains(step.goalId) && !there.contains(Suggest.habitKey(step.title)) {
                put.append(.add(.init(title: step.title, date: day, size: nil, goalId: step.goalId), stepId: step.id))
                goals.insert(step.goalId)
                steps.removeAll { $0.id == step.id }
                room -= 1
            }
            for task in left where room > 0 && !there.contains(Suggest.habitKey(task.title)) {
                put.append(.move(task, to: day))
                left.removeAll { $0.id == task.id }
                room -= 1
            }
            // (A day that would stay empty has an hour for a goal, each in its turn.)
            let free = self.goals.filter { !goals.contains($0.id) && !refused.contains(Suggest.habitKey(Self.hour(for: $0).title)) }
            if put.isEmpty, more || here.isEmpty, !free.isEmpty {
                for _ in 0..<min(free.count, days.count == 1 && !more ? 2 : 1) {
                    put.append(hour(for: free[turn % free.count], on: day))
                    turn += 1
                }
            }
            if !put.isEmpty { events += [.day(day, count: put.count)] + put }
        }
        return events
    }

    /// Half of what is open there, the largest first; what is under way already stays the longest.
    private func lighter(_ day: DayKey) -> [AgentEvent] {
        // (The days of a run belong where they are.)
        let open = ahead.filter { $0.date == day && !$0.done && Run.Mark($0.id) == nil }.sorted { weight($0) > weight($1) }
        let going = open.prefix(open.count / 2)
        return zip(going, quiet(going.count, from: max(day, today).adding(days: 1))).map { .move($0, to: $1) }
    }

    /// What was left open, a little on each of the nearest days.
    private func back() -> [AgentEvent] {
        let going = Self.once(left).prefix(5)
        return zip(going, quiet(going.count, from: first, among: 3)).map { .move($0, to: $1) }
    }

    private func step(_ goal: String) -> [AgentEvent] {
        guard let step = steps.filter({ $0.goalId == goal && !refused.contains(Suggest.habitKey($0.title)) }).min(by: { $0.day < $1.day }) else {
            guard let goal = goals.first(where: { $0.id == goal }), let day = quiet(1, from: first, among: 3).first else { return [] }
            return [.day(day, count: 1), hour(for: goal, on: day)]
        }
        let day = max(step.day, first)
        return [.day(day, count: 1), .add(.init(title: step.title, date: day, size: nil, goalId: goal), stepId: step.id)]
    }

    private func hour(for goal: Goal, on day: DayKey) -> AgentEvent {
        let topic = Self.hour(for: goal)
        return .add(.init(title: topic.title, date: day, size: topic.size, goalId: goal.id), stepId: nil)
    }

    private static func hour(for goal: Goal) -> AgentTopic { AgentTopic.step(towards: TaskStore.quoted(goal.title)) }

    private func weight(_ task: TaskItem) -> Int { (task.parts == nil ? 10 : 0) + (task.size?.rawValue ?? 1) }

    /// The size a thing had the last time.
    private func size(_ key: String) -> TaskSize? {
        (ahead + left).filter { $0.size != nil && Suggest.habitKey($0.title) == key }.max { $0.date < $1.date }?.size
    }

    /// The days with the least on them, the nearest first, and one task more on each that is taken.
    private func quiet(_ count: Int, from day: DayKey, among: Int = 6) -> [DayKey] {
        let days = (0..<among).map { day.adding(days: $0) }
        var load = Dictionary(uniqueKeysWithValues: days.map { day in (day, ahead.count { $0.date == day && !$0.done }) })
        return (0..<count).compactMap { _ in
            guard let next = days.min(by: { (load[$0]!, $0) < (load[$1]!, $1) }) else { return nil }
            load[next]! += 1
            return next
        }
    }

    /// Never the same thing twice; the latest of them.
    private static func once(_ tasks: [TaskItem]) -> [TaskItem] {
        var seen: Set<String> = []
        return tasks.sorted { $0.date > $1.date }.filter { seen.insert(Suggest.habitKey($0.title)).inserted }
    }
}
