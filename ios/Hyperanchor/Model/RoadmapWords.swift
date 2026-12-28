import Foundation

/// What the Roadmap says (src/components/roadmap/words.ts), word for word, in the language on screen: when a goal is due,
/// how far it is, and what there is to know about the way to it. Days are day numbers, as in `RoadmapWorld`.
enum RoadmapWords {
    typealias Ahead = RoadmapWorld.Ahead

    private static func day(_ n: Int) -> DayKey { DayKey(ordinal: n) }
    private static func round(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }

    // MARK: Days

    /// Days this far off say their year.
    private static let far = 330
    private static func yearIf(_ n: Int, now: Int) -> String { abs(n - now) > far ? Dates.yearAfter(day(n).year) : "" }

    /// "Dec 10", with the year when it is about a year off or more.
    static func shortDay(_ n: Int, now: Int) -> String { Dates.short(day(n)) + yearIf(n, now: now) }
    /// A day on a line of its own: "Today", "Tomorrow", "Yesterday", else "Dec 10".
    static func lineDay(_ n: Int, now: Int) -> String { Dates.relative(day(n), today: day(now)) ?? shortDay(n, now: now) }
    /// The same after other words: "today", "Dec 10".
    static func midDay(_ n: Int, now: Int) -> String { Dates.relative(day(n), today: day(now))?.lowercased() ?? Dates.midSentence(shortDay(n, now: now)) }
    /// A day with its weekday, for a button's name: "Thu, Dec 10".
    static func fullDay(_ n: Int, now: Int) -> String { Dates.medium(day(n)) + yearIf(n, now: now) }

    /// "Dec 7 – 13", with the year when that is about a year off or more.
    private static func daysWords(_ from: Int, _ to: Int, now: Int) -> String {
        Dates.shortRange(day(from), day(to), thisYear: day(abs(to - now) > far ? now : to).year)
    }

    /// A date in a sentence is never torn in two (from one to another, the line may end after the dash).
    private static func whole(_ date: String) -> String {
        date.replacingOccurrences(of: " ", with: "\u{a0}").replacingOccurrences(of: "–\u{a0}", with: "– ")
    }

    // MARK: How far

    /// When a goal is due, as exactly as its date was set: "Jan 20", "June", "June 2028", "2029", "No date".
    static func dateOf(_ g: Ahead, now: Int) -> String {
        guard let due = g.due else { return tr("No date") }
        let d = day(due)
        switch g.goal.dueKind {
        case .year: return String(d.year)
        case .month: return Dates.months[d.month - 1] + (abs(due - now) > far ? " \(d.year)" : "")
        default: return lineDay(due, now: now)
        }
    }

    /// How far off a day is, as a road sign says it: "30 days", "18 months", "3 years".
    static func distance(_ days: Int) -> String {
        if days < 365 { return trn(days, "{n} day", "{n} days") }
        let months = round(Double(days) / 30.44)
        return months < 24 ? trn(months, "{n} month", "{n} months") : trn(round(Double(days) / 365), "{n} year", "{n} years")
    }

    /// So many days, in months when there are many (nil: in days).
    private static func inMonths(_ days: Int) -> Int? { days < 60 ? nil : round(Double(days) / 30.44) }

    /// How long ago a goal's date was: "10 days overdue", "3 months overdue".
    static func overdue(_ days: Int) -> String {
        inMonths(days).map { trn($0, "{n} month overdue", "{n} months overdue") } ?? trn(days, "{n} day overdue", "{n} days overdue")
    }

    /// How a goal reached did by its date: "7 days early", "On time", "10 days late" (nil: it had none).
    static func arrival(_ r: RoadmapWorld.Reached) -> String? {
        guard let late = r.late else { return nil }
        if late > 0 { return inMonths(late).map { trn($0, "{n} month late", "{n} months late") } ?? trn(late, "{n} day late", "{n} days late") }
        // (Due some time in a month or a year, there is no day to be early for.)
        let early = r.goal.dueKind == .day ? -late : 0
        if early == 0 { return tr("On time") }
        return inMonths(early).map { trn($0, "{n} month early", "{n} months early") } ?? trn(early, "{n} day early", "{n} days early")
    }

    /// Beside a goal's name: how far its date is, or that it is here or has passed (`warn`: said a little louder). When its
    /// plan ends later than its date, that is a forecast, and only the goal that is open says so.
    static func farOf(_ g: Ahead, now: Int) -> (text: String, warn: Bool) {
        guard let due = g.due else { return (g.ahead.isEmpty ? tr("Nothing planned") : "", false) }
        if due < now { return (overdue(now - due), true) }
        if due == now { return (tr("Due today"), true) }
        return (distance(due - now), false)
    }

    /// When a goal is likely to be reached, by its plan: "Likely Jan 30", "On time" (every week planned and nothing left
    /// behind), else "On time so far" (nil: nothing can be said). With more steps than there is time for, by the pace they
    /// get done at: "At this pace Mar 2".
    static func forecast(_ g: Ahead, now: Int) -> String? {
        guard g.due != nil, let eta = g.eta, !g.ahead.isEmpty else { return nil }
        if g.late != 0 { return tr("Likely {date}", ["date": midDay(eta, now: now)]) }
        if case .due(let n)? = g.hurdles.first(where: { if case .pace = $0.what { true } else { false } })?.remedy {
            return tr("At this pace {date}", ["date": midDay(n, now: now)])
        }
        return g.empty.isEmpty && g.missed.isEmpty ? tr("On time") : tr("On time so far")
    }

    /// Where a goal's plan stops, or how far it goes; planned to its end, what of it was left behind (nil: there is nothing
    /// to say but when it is likely reached).
    static func planWords(_ g: Ahead, now: Int) -> String? {
        guard let s = g.empty.first else {
            return !g.missed.isEmpty ? trn(g.missed.count, "{n} step left behind", "{n} steps left behind") : g.late != 0 ? nil : tr("Planned all the way")
        }
        if g.ahead.isEmpty { return tr("Nothing planned yet") }
        // Steps after it as well: the days themselves.
        if let to = s.to, g.ahead.contains(where: { $0.n > to }) { return tr("Nothing planned {days}", ["days": whole(daysWords(s.from, to, now: now))]) }
        if s.from - 1 <= now { return tr("Nothing planned after today") }
        return tr("Nothing planned after {date}", ["date": whole(shortDay(s.from - 1, now: now))])
    }

    // MARK: In the way

    /// What is in the way, and why it is: in Claude's words, or in those of the plan it was counted from.
    static func snagWords(_ h: RoadmapHurdle, now: Int) -> (title: String, why: String) {
        switch h.what {
        case .claude(let o):
            return (o.title, o.why)
        case .full(let tasks, let usual):
            let planned = trn(tasks, "{n} task is planned for {day}.", "{n} tasks are planned for {day}.", ["day": whole(Dates.midSentence(fullDay(h.n, now: now)))])
            return (tr("A day with too much on it"), planned + " " + trn(usual, "You usually get {n} done.", "You usually get {n} done."))
        case .past(let steps):
            return (tr("The plan runs past the date"),
                    trn(steps, "{n} step is planned after {date}.", "{n} steps are planned after {date}.", ["date": whole(shortDay(h.n, now: now))]))
        case .pace(let left, let done):
            return (tr("More steps than time"),
                    trn(left, "{n} step to go.", "{n} steps to go.") + " " + trn(done, "You did {n} in the last 4 weeks.", "You did {n} in the last 4 weeks."))
        case .quiet(let last, let next):
            return (trn((now - last) / 7, "Quiet for {n} week", "Quiet for {n} weeks"),
                    tr("The last step was done on {last}, the next one is planned for {next}.",
                       ["last": whole(midDay(last, now: now)), "next": whole(midDay(next, now: now))]))
        }
    }

    /// The one thing to do about it, as a button says it.
    static func remedyWords(_ h: RoadmapHurdle, now: Int) -> String {
        switch h.remedy {
        case nil: ""
        case .add: tr("Add step")
        case .due(let n): tr("Move the date to {day}", ["day": whole(midDay(n, now: now))])
        case .move(_, let n): n == now ? tr("Move to today|short") : tr("Move the step to {day}", ["day": whole(midDay(n, now: now))])
        }
    }

    // MARK: Weeks, and what to do

    /// A week behind you: "This week", "Last week", "Dec 7 – 13".
    static func weekWords(_ first: Int, now: Int) -> String {
        switch round(Double(RoadmapWorld.weekOf(now) - first) / 7) {
        case 0: tr("This week")
        case 1: tr("Last week")
        default: weekDays(first, now: now)
        }
    }

    /// Its days: "Dec 7 – 13".
    static func weekDays(_ first: Int, now: Int) -> String { daysWords(first, first + 6, now: now) }

    /// What to do about a goal with no step ahead.
    static func addWords(_ g: Ahead) -> String { g.count > 0 || !g.missed.isEmpty ? tr("Add the next step") : tr("Add the first step") }

    /// The stretch worth planning: the nearest one, unless a goal with no date has its next weeks planned already.
    static func stretchToPlan(_ g: Ahead, now: Int) -> RoadmapWorld.Stretch? {
        g.empty.first.flatMap { $0.to == nil && $0.from - now > 21 ? nil : $0 }
    }

    static func untitled(_ title: String) -> String { title.isEmpty ? tr("Untitled") : title }

    /// What a step is called on its goal's own road. Where every one of them is called just as the goal is (a tick a day), it is
    /// the day that tells them apart: "Day 13", and `whole`: "Day 13 of 30".
    static func called(_ s: RoadmapWorld.Step, on goal: Goal, whole: Bool = false) -> String {
        guard let day = s.day, s.title == goal.title else { return untitled(s.title) }
        return whole ? RunWords.day(day.n, of: day.count) : tr("Day {n}", ["n": num(day.n)])
    }
}
