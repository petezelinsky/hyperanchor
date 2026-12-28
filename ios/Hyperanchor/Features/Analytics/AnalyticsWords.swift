import Foundation

/// The words of Analytics, as the web writes them (src/components/analytics: words.ts, and what its blocks say
/// themselves), word for word, in the language on screen. AnalyticsPageTests checks them, those of words.ts against what the
/// web's own code gives.
enum AnalyticsWords {
    // MARK: The period

    /// Each period's names, the way back to it, and what an empty one says, as whole phrases (each language builds them its
    /// own way; `PERIODS` and `NONE_YET` on the web).
    private static func phrases(_ period: Stats.Period) -> (now: String, last: String, back: String, none: String) {
        switch period {
        case .week: (mark("This week"), mark("Last week"), mark("Back to this week"), mark("Nothing planned this week yet."))
        case .month: (mark("This month"), mark("Last month"), mark("Back to this month"), mark("Nothing planned this month yet."))
        case .year: (mark("This year"), mark("Last year"), mark("Back to this year"), mark("Nothing planned this year yet."))
        }
    }

    /// A period's dates; the same without their year, for a phone's bar; and its name: "This week", "Last month", or its
    /// dates (`periodWords`).
    static func period(_ period: Stats.Period, offset: Int, today: DayKey) -> (dates: String, short: String, name: String) {
        let b = Stats.bounds(period, offset: offset, today: today)
        let dates = Dates.period(period, b.start, b.end, thisYear: today.year)
        let short = period == .month ? Dates.months[b.start.month - 1] : Dates.period(period, b.start, b.end, thisYear: b.end.year)
        return (dates, short, offset == 0 ? tr(phrases(period).now) : offset == -1 ? tr(phrases(period).last) : dates)
    }

    /// So many a day or a month, the way the language on screen writes it: to a tenth, and from a hundred on, whole ("3.5" or
    /// "3,5", "1,152"). Hardly any is still some ("<0.1").
    static func often(_ n: Double) -> String {
        if n > 0 && n < 0.05 { return "<\(num(0.1))" }
        return num(n < 100 ? (n * 10).rounded() / 10 : n.rounded())
    }

    // MARK: The result

    /// "task done", "tasks done", after the number.
    static func done(_ n: Int) -> String { trn(n, "task done", "tasks done") }

    /// More, fewer, or the same as the period before.
    private typealias Three = (more: String, fewer: String, same: String)

    /// The comparison's whole sentences: for the person's first period, for their first whole one, and against the one before
    /// it, while it runs and once it is over (`VERSUS` in Head.tsx).
    private static func compared(_ period: Stats.Period) -> (first: String, whole: String, now: Three, before: Three) {
        switch period {
        case .week:
            (mark("Your first week"), mark("Your first full week"),
             (mark("{n} more than a week ago"), mark("{n} fewer than a week ago"), mark("The same as a week ago")),
             (mark("{n} more than the week before"), mark("{n} fewer than the week before"), mark("The same as the week before")))
        case .month:
            (mark("Your first month"), mark("Your first full month"),
             (mark("{n} more than a month ago"), mark("{n} fewer than a month ago"), mark("The same as a month ago")),
             (mark("{n} more than the month before"), mark("{n} fewer than the month before"), mark("The same as the month before")))
        case .year:
            (mark("Your first year"), mark("Your first full year"),
             (mark("{n} more than a year ago"), mark("{n} fewer than a year ago"), mark("The same as a year ago")),
             (mark("{n} more than the year before"), mark("{n} fewer than the year before"), mark("The same as the year before")))
        }
    }

    /// The one comparison under the result, and whether its arrow points up (nil: it has none); nothing while the period
    /// has only just begun.
    static func versus(_ page: Stats.Page) -> (text: String, up: Bool?)? {
        let said = compared(page.period)
        let (diff, than): (Int, Three)
        switch page.versus {
        case .new: return nil
        case .early: return (tr("Before you started"), nil)
        case .first: return (tr(said.first), nil)
        case .whole: return (tr(said.whole), nil)
        case .now(let d): (diff, than) = (d, said.now)
        case .before(let d): (diff, than) = (d, said.before)
        }
        if diff == 0 { return (tr(than.same), nil) }
        return (tr(diff > 0 ? than.more : than.fewer, ["n": num(abs(diff))]), diff > 0)
    }

    /// One of the four plain numbers beside the result.
    struct Figure: Hashable, Sendable {
        /// "–": there is nothing to count it from yet.
        let value: String
        /// "of 5", quieter, after the number.
        var of: String?
        let name: String
        /// What exactly it counts, for the pointer and VoiceOver: in English, since it tells the four apart too (`tr` where it
        /// is shown).
        let tip: String

        /// "3 of 5"
        var spoken: String { value == "–" ? tr("None yet") : [value, of].compactMap(\.self).joined(separator: " ") }
    }

    static func figures(_ page: Stats.Page) -> [Figure] {
        let t = page.total
        let year = page.period == .year
        return [
            Figure(value: page.pace.map(often) ?? "–", name: tr(year ? "per month" : "per day"),
                   tip: mark(year ? "On average, over the months gone by" : "On average, over the days gone by")),
            Figure(value: num(t.active), of: t.days > 0 ? tr("of {n}", ["n": num(t.days)]) : nil,
                   name: trn(t.active, "active day", "active days"), tip: mark("Days with something done, of the days gone by")),
            Figure(value: t.done > 0 && t.sized == 0 ? "–" : num(t.effort), name: tr("effort"),
                   tip: mark("The sizes of the tasks done, added up: XS is 0, XXL is 5")),
            Figure(value: num(page.leftOpen), name: tr("left open"), tip: mark("Not done on the days gone by")),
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
        let name = !month
            ? Dates.relative(day, today: today) ?? "\(Dates.dayName(day)), \(Dates.short(day))"
            : now ? tr("{month}, so far", ["month": Dates.months[day.month - 1]]) : Dates.months[day.month - 1]
        if unit.when == .before { return Told(name: name, lines: [tr("Before you started")]) }

        var lines: [String] = []
        if now && !month && t.open > 0 {
            lines.append(tr("{done} of {total} done", ["done": num(t.done), "total": num(t.done + t.open)]))
        } else {
            if t.done > 0 { lines.append(trn(t.done, "{n} task done", "{n} tasks done")) }
            if t.open > 0 { lines.append(now ? trn(t.open, "{n} open", "{n} open") : trn(t.open, "{n} left open", "{n} left open")) }
        }
        if t.planned > 0 { lines.append(trn(t.planned, "{n} task planned", "{n} tasks planned")) }
        if lines.isEmpty { lines.append(tr(unit.when != .past ? "Nothing planned yet" : month ? "Nothing done" : "A day off")) }
        return Told(name: name, lines: lines)
    }

    /// A size's bar in Effort: "Some effort", "3 tasks done".
    static func told(_ size: TaskSize, count: Int) -> Told { Told(name: size.word, lines: [trn(count, "{n} task done", "{n} tasks done")]) }

    // MARK: The chart

    static func chartTitle(_ period: Stats.Period) -> String { tr(period == .year ? "Done per month" : "Done per day") }

    /// What the chart's legend explains: only what the chart shows.
    enum Key: String, Sendable {
        case done = "Done", open = "Open", average = "Average"

        /// The word beside its mark.
        var word: String {
            switch self {
            case .done: tr("Done")
            case .open: tr("Open")
            case .average: tr("Average")
            }
        }
    }

    static func legend(_ page: Stats.Page) -> [Key] {
        let left = page.total.open + page.total.planned > 0
        let paced = (page.pace ?? 0) > 0
        return (left || paced ? [.done] : []) + (left ? [.open] : []) + (paced ? [.average] : [])
    }

    /// The chart for VoiceOver: "Tasks done per day, Nov 30 – Dec 6. Average 5.7."
    static func chartSummary(_ page: Stats.Page, today: DayKey) -> String {
        let dates = Dates.period(page.period, page.start, page.end, thisYear: today.year)
        let average = page.pace.flatMap { $0 > 0 ? " \(tr("Average")) \(often($0))." : nil } ?? ""
        return "\(tr(page.period == .year ? "Tasks done per month" : "Tasks done per day")), \(dates).\(average)"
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
        if unit.when == .ahead && t.done == 0 { return ("", num(t.all)) }
        if period == .year || t.done == t.all { return t.done > 0 ? (num(t.done), "") : nil }
        return (num(t.done), "/\(num(t.all))")
    }

    /// A bar's name under the chart, and the shorter one a phone has room for: "Mon 7" ("Mon"), "Dec" ("D"); in a month, a
    /// date every week, clear of today's name (further from it on a phone, where the days stand closer).
    static func axis(_ unit: Stats.Unit, _ period: Stats.Period, today: DayKey) -> (wide: String, short: String) {
        let day = unit.start
        switch period {
        case .year:
            let name = Dates.monthsShort[day.month - 1]
            return (name, name.prefix(1).uppercased())
        case _ where unit.when == .now:
            return (tr("Today"), tr("Today"))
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
        let said = phrases(page.period)
        return page.current ? (tr(said.none), nil) : (tr("Nothing was planned then."), tr(said.back))
    }

    // MARK: Effort and Rhythm

    static func effortNote(_ total: Stats.Tally) -> String {
        tr(total.done > 0 && total.sized == 0 ? "The tasks done have no sizes yet" : "Done tasks by size")
    }

    /// Effort for VoiceOver, in one go: "Done tasks by size: XS – 3 tasks done, …"
    static func effortSummary(_ total: Stats.Tally) -> String {
        let sizes = TaskSize.allCases.map { "\($0.tag) – \(trn(total.levels[$0.rawValue], "{n} task done", "{n} tasks done"))" }
        return "\(effortNote(total)): \(sizes.joined(separator: ", "))"
    }

    static func rhythmNote(_ page: Stats.Page) -> String {
        page.current ? tr("The last 16 weeks") : tr("16 weeks up to {date}", ["date": Dates.short(page.end)])
    }

    // MARK: The AI summary

    /// The button in the bar, for VoiceOver: whether the period on screen has a summary, or one being written.
    static func summary(_ mark: SummaryMark) -> String {
        switch mark {
        case .written: tr("AI summary: one is written for this period")
        case .writing: tr("AI summary: it is being written")
        case .none: tr("AI summary")
        }
    }

    static var reading: String { tr("AI is reading your tasks…") }
    static var ready: String { tr("The summary is ready.") }

    /// Before a summary is written, what it will be.
    static func lead(current: Bool) -> String {
        tr(current ? "How it’s going, in a few lines." : "How it went, in a few lines.")
    }

    /// How many tasks the period's first summary still waits for, or its next one.
    static func unlocks(after n: Int) -> String { trn(n, "Unlocks after {n} more task done", "Unlocks after {n} more tasks done") }
    static func another(after n: Int) -> String { trn(n, "A new one after {n} more task done", "A new one after {n} more tasks done") }

    /// Why a period gone by has no summary, and won't have one.
    static func none(deleted: Bool) -> String { tr(deleted ? "Its summary was deleted." : "Too few tasks done for a summary.") }

    static var spent: String { tr("That’s all of today’s AI tokens. More tomorrow.") }

    /// What a summary's one thing to try is for: "Next week:".
    static func next(_ saved: SavedSummary) -> String {
        switch saved.period {
        case "day": tr("Next day:")
        case "month": tr("Next month:")
        case "year": tr("Next year:")
        default: tr("Next week:")
        }
    }

    /// The kinds of period the history has summaries of, as its switch names them ("all": every one).
    static func kind(_ kind: String) -> String {
        switch kind {
        case "day": tr("Day")
        case "week": tr("Week")
        case "month": tr("Month")
        case "year": tr("Year")
        default: tr("All")
        }
    }

    /// "Written today at 9:05 PM", "Written Nov 3, 9:05 PM", "Written Dec 30, 2025, 6:12 PM"; the time as the device writes
    /// it ("21:05").
    static func written(_ saved: SavedSummary, today: DayKey, locale: Locale = .current) -> String {
        let date = Date(timeIntervalSince1970: TaskSorting.milliseconds(saved.createdAt) / 1000)
        let day = DayKey(date)
        let time = Dates.time(date, locale: locale)
        let when = day == today ? tr("today at {time}", ["time": time]) : "\(Dates.period(nil, day, day, thisYear: today.year)), \(time)"
        return tr("Written {when}", ["when": when])
    }

    /// The period a summary in the history is about: "Dec 7 – 13", "November 2026", "Nov 3, 2025".
    static func about(_ saved: SavedSummary, today: DayKey) -> String {
        Dates.period(Stats.Period(rawValue: saved.period), saved.start, saved.end, thisYear: today.year)
    }
}
