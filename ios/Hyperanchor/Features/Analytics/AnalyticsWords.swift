import Foundation

/// The words of Analytics, as the web writes them (src/components/analytics: words.ts, and what its blocks say
/// themselves), word for word. AnalyticsPageTests checks them, those of words.ts against what the web's own code gives.
enum AnalyticsWords {
    // MARK: The period

    /// A period's dates; the same without their year, for a phone's bar; and its name: "This week", "Last month", or its
    /// dates (`periodWords`).
    static func period(_ period: Stats.Period, offset: Int, today: DayKey) -> (dates: String, short: String, name: String) {
        let b = Stats.bounds(period, offset: offset, today: today)
        let dates = Dates.period(period, b.start, b.end, thisYear: today.year)
        let short = period == .month ? Dates.months[b.start.month - 1] : Dates.period(period, b.start, b.end, thisYear: b.end.year)
        return (dates, short, offset == 0 ? "This \(period.rawValue)" : offset == -1 ? "Last \(period.rawValue)" : dates)
    }

    /// So many a day or a month: to a tenth, and from a hundred on, whole ("3.5", "1,152"). Hardly any is still some
    /// ("<0.1").
    static func often(_ n: Double) -> String {
        if n > 0 && n < 0.05 { return "<0.1" }
        if n >= 100 { return Stats.num(Int(n.rounded())) }
        let tenths = Int((n * 10).rounded())
        return tenths % 10 == 0 ? Stats.num(tenths / 10) : "\(tenths / 10).\(tenths % 10)"
    }

    /// "1 task", "1,152 tasks"
    private static func tasks(_ n: Int) -> String { "\(Stats.num(n)) \(n == 1 ? "task" : "tasks")" }

    // MARK: The result

    /// "task done", "tasks done", after the number.
    static func done(_ n: Int) -> String { n == 1 ? "task done" : "tasks done" }

    /// The one comparison under the result, and whether its arrow points up (nil: it has none); nothing while the period
    /// has only just begun.
    static func versus(_ page: Stats.Page) -> (text: String, up: Bool?)? {
        let period = page.period.rawValue
        let (diff, than): (Int, String)
        switch page.versus {
        case .new: return nil
        case .early: return ("Before you started", nil)
        case .first: return ("Your first \(period)", nil)
        case .whole: return ("Your first full \(period)", nil)
        case .now(let d): (diff, than) = (d, "a \(period) ago")
        case .before(let d): (diff, than) = (d, "the \(period) before")
        }
        if diff == 0 { return ("The same as \(than)", nil) }
        return ("\(Stats.num(abs(diff))) \(diff > 0 ? "more" : "fewer") than \(than)", diff > 0)
    }

    /// One of the four plain numbers beside the result.
    struct Figure: Hashable, Sendable {
        /// "–": there is nothing to count it from yet.
        let value: String
        /// "of 5", quieter, after the number.
        var of: String?
        let name: String
        /// What exactly it counts, for the pointer and VoiceOver.
        let tip: String

        /// "3 of 5"
        var spoken: String { value == "–" ? "None yet" : [value, of].compactMap(\.self).joined(separator: " ") }
    }

    static func figures(_ page: Stats.Page) -> [Figure] {
        let t = page.total
        let year = page.period == .year
        return [
            Figure(value: page.pace.map(often) ?? "–", name: year ? "per month" : "per day",
                   tip: "On average, over the \(year ? "months" : "days") gone by"),
            Figure(value: Stats.num(t.active), of: t.days > 0 ? "of \(Stats.num(t.days))" : nil,
                   name: t.active == 1 ? "active day" : "active days", tip: "Days with something done, of the days gone by"),
            Figure(value: t.done > 0 && t.sized == 0 ? "–" : Stats.num(t.effort), name: "effort",
                   tip: "The sizes of the tasks done, added up: XS is 0, XXL is 5"),
            Figure(value: Stats.num(page.leftOpen), name: "left open", tip: "Not done on the days gone by"),
        ]
    }

    // MARK: Pointing at a chart

    /// What a mark says when it is pointed at: its name, and what it holds, a line each.
    struct Told: Hashable, Sendable {
        let name: String
        let lines: [String]

        /// For VoiceOver: "Wednesday, Dec 2: 4 tasks done, 2 left open".
        var spoken: String { "\(name): \(lines.joined(separator: ", "))" }
    }

    /// A bar or a star: its day (or, in a year, its month), and what that holds.
    static func told(_ unit: Stats.Unit, today: DayKey, month: Bool = false) -> Told {
        let (day, t) = (unit.start, unit.tally)
        let now = unit.when == .now
        let name = month
            ? Dates.months[day.month - 1] + (now ? ", so far" : "")
            : Dates.relative(day, today: today) ?? "\(Dates.dayName(day)), \(Dates.short(day))"
        if unit.when == .before { return Told(name: name, lines: ["Before you started"]) }

        var lines: [String] = []
        if now && !month && t.open > 0 {
            lines.append("\(Stats.num(t.done)) of \(Stats.num(t.done + t.open)) done")
        } else {
            if t.done > 0 { lines.append("\(tasks(t.done)) done") }
            if t.open > 0 { lines.append("\(Stats.num(t.open)) \(now ? "open" : "left open")") }
        }
        if t.planned > 0 { lines.append("\(tasks(t.planned)) planned") }
        if lines.isEmpty { lines.append(unit.when != .past ? "Nothing planned yet" : month ? "Nothing done" : "A day off") }
        return Told(name: name, lines: lines)
    }

    /// A size's bar in Effort: "Some effort", "3 tasks done".
    static func told(_ size: TaskSize, count: Int) -> Told { Told(name: size.word, lines: ["\(tasks(count)) done"]) }

    // MARK: The chart

    static func chartTitle(_ period: Stats.Period) -> String { period == .year ? "Done per month" : "Done per day" }

    /// What the chart's legend explains: only what the chart shows.
    enum Key: String, Sendable { case done = "Done", open = "Open", average = "Average" }

    static func legend(_ page: Stats.Page) -> [Key] {
        let left = page.total.open + page.total.planned > 0
        let paced = (page.pace ?? 0) > 0
        return (left || paced ? [.done] : []) + (left ? [.open] : []) + (paced ? [.average] : [])
    }

    /// The chart for VoiceOver: "Tasks done per day, Nov 30 – Dec 6. Average 5.7."
    static func chartSummary(_ page: Stats.Page, today: DayKey) -> String {
        let dates = Dates.period(page.period, page.start, page.end, thisYear: today.year)
        let average = page.pace.flatMap { $0 > 0 ? " Average \(often($0))." : nil } ?? ""
        return "Tasks done per \(page.period == .year ? "month" : "day"), \(dates).\(average)"
    }

    /// Too many bars for a number on each (a month), or numbers too long for it: light lines carry the scale then, at these
    /// counts. None: the bars have their own numbers.
    static func lines(_ page: Stats.Page) -> [Int] {
        page.period == .month || page.scale.top >= 1000 ? Array(stride(from: 0, through: page.scale.top, by: page.scale.step)) : []
    }

    /// The number on a bar, and the quieter part of it: a week says how much of the day it was ("5", "/8"); a year, only
    /// what got done; ahead, what is planned.
    static func number(_ unit: Stats.Unit, _ period: Stats.Period) -> (done: String, all: String)? {
        let t = unit.tally
        guard t.all > 0 else { return nil }
        if unit.when == .ahead && t.done == 0 { return ("", Stats.num(t.all)) }
        if period == .year || t.done == t.all { return t.done > 0 ? (Stats.num(t.done), "") : nil }
        return (Stats.num(t.done), "/\(Stats.num(t.all))")
    }

    /// A bar's name under the chart, and the shorter one a phone has room for: "Mon 7" ("Mon"), "Dec" ("D"); in a month, a
    /// date every week, clear of today's name (further from it on a phone, where the days stand closer).
    static func axis(_ unit: Stats.Unit, _ period: Stats.Period, today: DayKey) -> (wide: String, short: String) {
        let day = unit.start
        switch period {
        case .year:
            let name = Dates.monthsShort[day.month - 1]
            return (name, String(name.prefix(1)))
        case _ where unit.when == .now:
            return ("Today", "Today")
        case .week:
            return ("\(Dates.dayShort(day)) \(day.day)", Dates.dayShort(day))
        case .month:
            let date = day.day % 7 == 1 ? String(day.day) : ""
            let apart = abs(day.days(since: today))
            return (apart > 1 ? date : "", apart > 3 ? date : "")
        }
    }

    /// Nothing in the period: a sentence over the empty chart; for one gone by, with the way back to now. (The web also
    /// leads from here to where the running one gets planned; in the app nothing on Analytics leads to another page.)
    static func empty(_ page: Stats.Page) -> (sentence: String, action: String?)? {
        guard page.total.all == 0 else { return nil }
        let period = page.period.rawValue
        return page.current ? ("Nothing planned this \(period) yet.", nil) : ("Nothing was planned then.", "Back to this \(period)")
    }

    // MARK: Effort and Rhythm

    static func effortNote(_ total: Stats.Tally) -> String {
        total.done > 0 && total.sized == 0 ? "The tasks done have no sizes yet" : "Done tasks by size"
    }

    /// Effort for VoiceOver, in one go: "Done tasks by size: XS – 3 tasks done, …"
    static func effortSummary(_ total: Stats.Tally) -> String {
        let sizes = TaskSize.allCases.map { "\($0.tag) – \(tasks(total.levels[$0.rawValue])) done" }
        return "\(effortNote(total)): \(sizes.joined(separator: ", "))"
    }

    static func rhythmNote(_ page: Stats.Page) -> String {
        page.current ? "The last 16 weeks" : "16 weeks up to \(Dates.short(page.end))"
    }

    // MARK: The AI summary

    /// The button in the bar, for VoiceOver: whether the period on screen has a summary, or one being written.
    static func summary(_ mark: SummaryMark) -> String {
        switch mark {
        case .written: "AI summary: one is written for this period"
        case .writing: "AI summary: Claude is writing it"
        case .none: "AI summary"
        }
    }

    static let reading = "Claude is reading your tasks…"
    static let ready = "The summary is ready."

    /// Before a summary is written, what it will be.
    static func lead(current: Bool) -> String { "How it\(current ? "’s going" : " went"), in a few lines from Claude." }

    /// How many tasks the period's first summary still waits for, or its next one.
    static func unlocks(after n: Int) -> String { "Unlocks after \(Stats.num(n)) more \(n == 1 ? "task" : "tasks") done" }
    static func another(after n: Int) -> String { "A new one after \(Stats.num(n)) more \(n == 1 ? "task" : "tasks") done" }

    /// Why a period gone by has no summary, and won't have one.
    static func none(deleted: Bool) -> String { deleted ? "Its summary was deleted." : "Too few tasks done for a summary." }

    static let spent = "That’s all of today’s AI tokens. More tomorrow."

    /// What a summary's one thing to try is for: "Next week:".
    static func next(_ saved: SavedSummary) -> String { "Next \(saved.period):" }

    /// "Written today at 9:05 PM", "Written Nov 3, 9:05 PM", "Written Dec 30, 2025, 6:12 PM"; the time as the device writes
    /// it ("21:05").
    static func written(_ saved: SavedSummary, today: DayKey, locale: Locale = .current) -> String {
        let date = Date(timeIntervalSince1970: TaskSorting.milliseconds(saved.createdAt) / 1000)
        let day = DayKey(date)
        let time = Dates.time(date, locale: locale)
        return day == today ? "Written today at \(time)" : "Written \(Dates.period(nil, day, day, thisYear: today.year)), \(time)"
    }

    /// The period a summary in the history is about: "Dec 7 – 13", "November 2026", "Nov 3, 2025".
    static func about(_ saved: SavedSummary, today: DayKey) -> String {
        Dates.period(Stats.Period(rawValue: saved.period), saved.start, saved.end, thisYear: today.year)
    }
}
