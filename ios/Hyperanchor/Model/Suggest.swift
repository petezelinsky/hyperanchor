import Foundation

/// Something to offer for a day, from the person's own history. `key` tells it from the others, and from what is
/// already on the day (`Habit` in src/lib/suggest.ts).
struct Habit: Codable, Hashable, Sendable {
    let key: String
    let title: String
    var goalId: String?
}

/// What a day could hold, read from what the person has done before: a port of src/lib/suggest.ts (the parity tests run
/// both). There is no AI in it, and it would rather offer nothing than guess. The server finds the habits; the page
/// decides here which of them to offer, beside the goals' steps.
enum Suggest {
    /// A task as this reads it: what it says, its day, whether it got done, and its goal (if any).
    struct Past {
        let title: String
        let date: DayKey
        let done: Bool
        let goalId: String?
    }

    /// How far back it looks (days), how far ahead of the day (days), and how many it offers at most.
    static let habitDays = 70
    static let habitAhead = 3
    static let habitMost = 6
    /// How far ahead of today a day can be asked about (days).
    static let habitReach = 31

    /// A title as it is compared: its letters, in lower case. Numbers are left out, since they change from one time to
    /// the next ("Run 5 km", "Run 7 km") and it is still the same thing to do.
    static func habitKey(_ title: String) -> String {
        title.lowercased().unicodeScalars
            .split { !isLetter($0) }
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
    }

    /// A letter as the web's `\p{L}` has it (a lone accent isn't one, though Swift's `isLetter` says so).
    private static func isLetter(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }

    private static func median(_ list: [Int]) -> Double {
        let s = list.sorted(), m = s.count / 2
        return s.count % 2 == 1 ? Double(s[m]) : Double(s[m - 1] + s[m]) / 2
    }

    /// What to offer for `day` (today or later), from the tasks of the weeks before it (`past`, oldest first): a thing
    /// done on this weekday, or most days lately, or every few days with its usual gap passed. Never what is already on
    /// the day; what is done or planned within a few days of it instead; what was left open the last time (it waits in
    /// "From earlier days"); or what is put down again and again and seldom done. The surest first, with the words it was
    /// last written in.
    static func habitsFor(_ day: DayKey, today: DayKey, past: [Past]) -> [Habit] {
        struct Seen {
            var days: Set<Int> = []
            var done: Set<Int> = []
            var last: Past
        }
        let at = day.ordinal, now = today.ordinal
        var seen: [String: Seen] = [:]
        for t in past {
            let key = habitKey(t.title)
            // (a few letters at least: a lone number or a letter doesn't say what it was)
            guard key.utf16.count >= 3 else { continue }
            var s = seen[key] ?? Seen(last: t)
            s.days.insert(t.date.ordinal)
            if t.done { s.done.insert(t.date.ordinal) }
            if t.date >= s.last.date { s.last = t }
            seen[key] = s
        }

        var found: [(habit: Habit, sure: Double, last: Int)] = []
        for (key, s) in seen where !s.days.contains(at) {
            let before = s.days.filter { $0 < at && $0 >= at - habitDays }.sorted()
            guard before.count >= 2, let last = before.last else { continue }
            let since = at - last
            let gone = before.filter { $0 < now }
            // Left open the last time: it is waiting to be brought along, not to be written again.
            if let latest = gone.last, !s.done.contains(latest) { continue }
            // Put down three times or more and done less than one time in three: experience says no.
            if gone.count >= 3, gone.count(where: s.done.contains) * 3 < gone.count { continue }

            // On this weekday, unless this week it went to a day close by that isn't one of its own (done early, or put
            // off).
            let has = { s.days.contains($0) }
            let weeks = [7, 14, 21, 28, 35].count { has(at - $0) }
            let nearby = (1...habitAhead).flatMap { [at - $0, at + $0] }
            let moved = nearby.contains { has($0) && !has($0 - 7) && !has($0 - 14) }
            let weekly = weeks >= 2 && (has(at - 7) || has(at - 14)) && !moved ? Double(weeks) / 5 + (has(at - 7) ? 0.2 : 0) : 0
            // Most days lately.
            let lately = before.count { $0 >= at - 14 }
            let often = lately >= 4 && since <= 4 ? Double(lately) / 14 : 0
            // Every few days, steadily.
            var steady = 0.0
            let near = before.filter { $0 >= at - 42 }
            if near.count >= 3 {
                let gaps = zip(near.dropFirst(), near).map { $0 - $1 }
                let usual = median(gaps)
                let even = gaps.count { abs(Double($0) - usual) <= max(1, usual * 0.3) }
                if usual >= 2, usual <= 6, even * 2 >= gaps.count, Double(since) >= usual, Double(since) <= usual * 2 + 1 { steady = 0.35 }
            }
            // Planned for one of the next days already: it comes round then, not on this day.
            if nearby.contains(where: { $0 > at && has($0) }) { steady = 0 }
            let sure = max(weekly, often, steady)
            if sure > 0 {
                let title = s.last.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                found.append((Habit(key: key, title: title, goalId: s.last.goalId), sure, last))
            }
        }
        return found
            .sorted { a, b in
                if a.sure != b.sure { return a.sure > b.sure }
                return a.last != b.last ? a.last > b.last : a.habit.key.utf16.lexicographicallyPrecedes(b.habit.key.utf16)
            }
            .prefix(habitMost)
            .map(\.habit)
    }

    /// How many tasks a day of theirs usually holds: the middle one of the days that had any, over the four weeks before
    /// `today`. 0 when there are too few such days to go by.
    static func usualDay(_ today: DayKey, past: [Past]) -> Int {
        var per: [DayKey: Int] = [:]
        for t in past where t.date < today && t.date >= today.adding(days: -28) { per[t.date, default: 0] += 1 }
        return per.count >= 5 ? Int(median(Array(per.values)).rounded()) : 0
    }

    /// A day is light with this many tasks or fewer: that is when something is offered for it.
    static let lightDay = 2

    /// How many things to offer a day that holds `have` tasks, for someone whose days usually hold `usual` (0: not
    /// known): what would fill it to a usual day of theirs, counted as three tasks at least and five at most. One at
    /// least; nothing once the day is no longer light.
    static func roomFor(have: Int, usual: Int) -> Int {
        guard have <= lightDay else { return 0 }
        return max(1, min(5, max(3, usual == 0 ? 4 : usual)) - have)
    }

    /// Something the person did with a day's offers while the app was open: took a step or a habit (`task`: the task it
    /// became), or waved a step away. (A habit waved away is remembered for longer: `Passed`.) The page is worked out as
    /// if none of that had happened and only then loses those lines, so the lines left stay where they are: taking one
    /// neither pushes the others off the page nor pulls a new one in.
    struct Dealt {
        let day: DayKey
        var task: String?
        var step: GoalStep?
        var habit: String?
    }

    /// What of `dealt` still stands for a day: the tasks that came from its offers (`took`), the steps that aren't on
    /// offer because of it (`held`), and the habits taken (`habits`). What was taken stands while its task is on the day
    /// (Undo, a delete or a move to another day ends that); a step waved away stands until it is on offer again.
    static func dealtOn(_ day: DayKey, _ dealt: [Dealt], onDay: Set<String>, steps: [GoalStep]) -> (took: Set<String>, held: [GoalStep], habits: Set<String>) {
        let offered = Set(steps.map(\.id))
        var took: Set<String> = [], held: [GoalStep] = [], habits: Set<String> = []
        for x in dealt where x.day == day && x.task.map(onDay.contains) ?? true {
            if let task = x.task { took.insert(task) }
            if let step = x.step, !offered.contains(step.id), !held.contains(where: { $0.id == step.id }) { held.append(step) }
            if let habit = x.habit, x.task != nil { habits.insert(habit) }
        }
        return (took, held, habits)
    }

    /// The habits a day's page offers, after the goals' steps on offer for it (`steps`, always all there). They come only
    /// while the day is light: as many as would fill it to a usual day of theirs, and two at least (one, when that is all
    /// the room there is) even where the steps alone would fill it. A habit is left out when it is already on the day
    /// (`onDay`), says what a step says, or leads to a goal that has its step for the day already: one on offer, one
    /// among the day's tasks, or one taken or waved away today (`resting`). It keeps its goal only while that goal is
    /// open (`open`).
    ///
    /// A habit taken or waved away for this day (`gone`) goes and leaves its place empty: "not now" isn't a request for
    /// another. So does a step dealt with on this page (`held`), and the tasks the offers became aren't in `onDay`. Only a
    /// habit waved away often enough to be let alone for a while (`muted`) gives its place to the next.
    static func offersFor(steps: [GoalStep], held: [GoalStep] = [], habits: [Habit], onDay: [(title: String, goalId: String?)], usual: Int,
                          open: Set<String>, resting: Set<String>, gone: (String) -> Bool, muted: (String) -> Bool) -> [Habit] {
        let room = roomFor(have: onDay.count, usual: usual)
        guard room > 0, !habits.isEmpty else { return [] }
        var there = Set(onDay.map { habitKey($0.title) })
        var goals = resting.union(onDay.compactMap(\.goalId))
        // (one step a goal: counted by their goals, the ones dealt with among them)
        var planned: Set<String> = []
        for s in steps + held {
            there.insert(habitKey(s.title))
            goals.insert(s.goalId)
            planned.insert(s.goalId)
        }
        return habits
            .filter { h in !there.contains(h.key) && !(h.goalId.map(goals.contains) ?? false) && (gone(h.key) || !muted(h.key)) }
            .prefix(max(room - planned.count, min(room, 2)))
            .filter { !gone($0.key) }
            .map { h in
                var h = h
                if let goal = h.goalId, !open.contains(goal) { h.goalId = nil }
                return h
            }
    }
}
