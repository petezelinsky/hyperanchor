import Foundation

/// The words of the Analytics page, as the web's blocks write them from the page's numbers (AnalyticsView's Head,
/// DoneChart, Effort, Rhythm, AiSummary and SummaryHistory in src/components/analytics), word for word.
/// AnalyticsPageTests checks them against what those blocks render.
enum AnalyticsWords {
    // MARK: The period

    /// "Dec 7 – 13", "December 2026", "2026".
    static func label(_ page: Stats.Page, today: DayKey) -> String {
        switch page.period {
        case .week: Dates.shortRange(page.start, page.end, thisYear: today.year)
        case .month: "\(Dates.months[page.start.month - 1]) \(page.start.year)"
        case .year: String(page.start.year)
        }
    }

    /// Over the result: "This week", "Last month", or the period's own name further back.
    static func name(_ page: Stats.Page, offset: Int, today: DayKey) -> String {
        let w = page.period.rawValue
        return page.current ? "This \(w)" : offset == -1 ? "Last \(w)" : label(page, today: today)
    }

    /// "task done", "tasks done", after the number.
    static func noun(_ done: Int) -> String { done == 1 ? "task done" : "tasks done" }

    /// Which way the comparison's arrow points (none: the same, the first period, before the start).
    enum Direction: Sendable { case up, down }

    /// The one comparison under the result.
    static func comparison(_ page: Stats.Page) -> (text: String, direction: Direction?) {
        let w = page.period.rawValue
        let diff: Int
        let tail: String
        switch page.versus {
        case .early: return ("Before you started", nil)
        case .first: return ("The first \(w) here", nil)
        case .now(let d):
            diff = d
            tail = "this time last \(w)"
        case .before(let d):
            diff = d
            tail = "the \(w) before"
        }
        let n = Stats.num(abs(diff))
        return diff > 0 ? ("\(n) more than \(tail)", .up) : diff < 0 ? ("\(n) fewer than \(tail)", .down) : ("The same as \(tail)", nil)
    }

    /// One of the four plain numbers beside the result.
    struct Figure: Hashable, Sendable {
        let name: String
        let value: String
        let note: String
    }

    /// Pace, active days, effort, left open.
    static func figures(_ page: Stats.Page) -> [Figure] {
        let t = page.total
        let current = page.current
        let pace = page.period == .year
            ? Figure(name: "Per week", value: page.pace.map { Stats.num(Int(JS.round($0))) } ?? "–", note: current ? "so far" : "on average")
            : Figure(name: "Per day", value: page.pace.map { Stats.fmt1($0) } ?? "–", note: current ? "through yesterday" : "on average")
        return [
            pace,
            Figure(name: "Active days", value: Stats.num(t.active), note: current ? "of \(Stats.num(t.days)) so far" : "of \(Stats.num(t.days))"),
            Figure(
                name: "Effort",
                value: t.sized > 0 ? Stats.num(t.effort) : t.done > 0 ? "–" : "0",
                note: t.done == 0 ? "nothing done" : t.sized == 0 ? "no sizes yet" : "\(Stats.fmt1(Double(t.effort) / Double(t.sized))) of 5 per task"
            ),
            Figure(name: "Left open", value: Stats.num(page.leftOpen), note: "on days gone by"),
        ]
    }

    // MARK: The chart

    /// "Done per day", "Done per month".
    static func chartTitle(_ period: Stats.Period) -> String { period == .year ? "Done per month" : "Done per day" }

    /// The legend over the chart: Done, then Open and Planned where the chart shows them (the average's dashed line
    /// says its own name at its end: "avg 6.5").
    static func legend(_ page: Stats.Page) -> [String] {
        ["Done"]
            + (page.units.contains { $0.tally.open > 0 } ? ["Open"] : [])
            + (page.units.contains { $0.tally.planned > 0 } ? ["Planned"] : [])
    }

    /// "avg 5.7", "avg 12".
    static func average(_ avg: Double) -> String { avg >= 10 ? Stats.num(Int(JS.round(avg))) : Stats.fmt1(avg) }

    /// The chart for VoiceOver: "Tasks done per day, Nov 30 – Dec 6. Average 5.7."
    static func chartSummary(_ page: Stats.Page, label: String) -> String {
        "\(page.period == .year ? "Tasks done per month" : "Tasks done per day"), \(label)."
            + (page.avg > 0 ? " Average \(average(page.avg))." : "")
    }

    /// A line of the scale: how far up, in percent of the chart's height (to the hundredth), and its number.
    static func ticks(_ scale: Stats.Scale) -> [(position: Double, label: String)] {
        stride(from: 0, through: scale.top, by: scale.step).map { (percent(Double($0), of: scale), Stats.num($0)) }
    }

    /// `pc` in DoneChart: a value in percent of the scale's top, to the hundredth.
    static func percent(_ v: Double, of scale: Stats.Scale) -> Double { JS.round(v / Double(scale.top) * 10000) / 100 }

    /// A bar's words: its name, what it held (a line or three), and its label under the chart, wide and on a phone.
    struct Bar: Hashable, Sendable {
        let name: String
        let lines: [String]
        let wide: String
        let short: String
        /// A year's every other month (February, April…), whose label a phone leaves out, unless it's this one.
        let minor: Bool

        /// For VoiceOver: "Wednesday, Dec 2: 4 done · 2 left open, Effort 6 · 1.5 a task".
        var spoken: String { "\(name): \(lines.joined(separator: ", "))" }
    }

    static func bar(_ u: Stats.Unit, period: Stats.Period, today: DayKey) -> Bar {
        let t = u.tally
        let day = u.start
        let name = period == .year
            ? (u.now ? "\(Dates.months[day.month - 1]), so far" : Dates.months[day.month - 1])
            : (u.now ? "Today" : "\(Dates.dayName(day)), \(Dates.short(day))")
        var lines: [String] = []
        if u.future {
            lines.append(t.planned > 0 ? "\(Stats.num(t.planned)) \(t.planned == 1 ? "task" : "tasks") planned" : "Nothing planned yet")
        } else if u.before {
            lines.append("Before you started")
        } else {
            if u.now && period != .year {
                lines.append("\(Stats.num(t.done)) of \(Stats.num(t.done + t.open)) done")
            } else if t.done > 0 {
                let open = t.open > 0 ? "\(Stats.num(t.open)) \(u.past ? "left open" : "open")" : ""
                lines.append(["\(Stats.num(t.done)) done", open].filter { !$0.isEmpty }.joined(separator: " · "))
            } else {
                lines.append(u.past ? (period == .year ? "Nothing done" : "A day off") : "Nothing done yet")
            }
            if t.sized > 0 { lines.append("Effort \(Stats.num(t.effort)) · \(Stats.fmt1(Double(t.effort) / Double(t.sized))) a task") }
            if t.planned > 0 { lines.append("\(Stats.num(t.planned)) planned") }
        }
        let wide: String
        let short: String
        switch period {
        case .year:
            wide = Dates.monthsShort[day.month - 1]
            short = wide
        case .week:
            wide = u.now ? name : "\(Dates.dayShort(day)) \(day.day)"
            short = Dates.dayShort(day)
        case .month:
            // The first day and every seventh after it, unless today's label is too close.
            let near = abs(day.days(since: today)) <= 2
            wide = u.now ? name : (day.day == 1 || day.day % 7 == 1) && !near ? String(day.day) : ""
            short = wide
        }
        return Bar(name: name, lines: lines, wide: wide, short: short, minor: period == .year && day.month % 2 == 0 && !u.now)
    }

    /// Nothing in the period (nothing done, open or planned): a sentence over the empty chart, and the way on.
    static func empty(_ page: Stats.Page, label: String) -> (sentence: String, action: String)? {
        let t = page.total
        guard t.done == 0 && t.open == 0 && t.planned == 0 else { return nil }
        let w = page.period.rawValue
        if page.current { return ("Nothing planned this \(w) yet.", page.period == .week ? "Plan your week" : "Plan your month") }
        return ("Nothing was planned in \(label).", "Back to this \(w)")
    }

    // MARK: Effort

    /// The line under "Effort", short enough for one line: how many of the done tasks have a size, and who sized them.
    static func effortNote(_ t: Stats.Tally, current: Bool) -> String {
        let n = Stats.num(t.done)
        if t.done == 0 { return current ? "Nothing done yet" : "Nothing done then" }
        if t.sized == 0 { return t.done == 1 ? "The task done has no size yet" : "None of the \(n) tasks done has a size yet" }
        if t.sized < t.done {
            let s = Stats.num(t.sized)
            return t.sized == 1 ? "\(s) of \(n) tasks done has a size" : "\(s) of \(n) tasks done have a size"
        }
        let tasks = t.done == 1 ? "\(n) task done" : "\(n) tasks done"
        if t.byAi == t.sized { return "\(tasks), sized by Claude" }
        if t.byAi == 0 { return "\(tasks), sized by you" }
        return "\(tasks), sized by you and Claude"
    }

    /// A size's column: "A minute · under 5 min · 3 tasks" when pointed at, and for VoiceOver
    /// "Size: XS, A minute · under 5 min: 3 tasks".
    static func level(_ size: TaskSize, count: Int) -> (tip: String, spoken: String) {
        let what = "\(size.word) · \(size.time)"
        let tasks = "\(Stats.num(count)) \(count == 1 ? "task" : "tasks")"
        return ("\(what) · \(tasks)", "Size: \(size.tag), \(what): \(tasks)")
    }

    // MARK: The AI summary

    /// About what a summary costs (the server sets this much aside, and counts what it really cost).
    static let summaryCost = 3000

    /// A period in a sentence about itself: "this week", "that month".
    static func when(_ period: Stats.Period, current: Bool) -> String {
        "\(current ? "this" : "that") \(period.rawValue)"
    }

    /// While Claude reads: "Claude is reading your week…".
    static func summaryReading(_ period: Stats.Period) -> String { "Claude is reading your \(period.rawValue)…" }

    /// Before a summary is written, what it will be: "How this week is going, in a few lines, written by Claude."
    static func summaryLead(_ period: Stats.Period, current: Bool) -> String {
        current ? "How this \(period.rawValue) is going, in a few lines, written by Claude."
            : "How that \(period.rawValue) went, in a few lines, written by Claude."
    }

    /// How far the period has come towards its (next) summary, under the meter: "Unlocks once 8 tasks are done this
    /// week: 3 to go.", "The next summary unlocks after 1 more task done that week."
    static func summaryUnlock(_ period: Stats.Period, current: Bool, since: Int?, remaining: Int) -> String {
        let when = when(period, current: current)
        if since != nil {
            return "The next summary unlocks after \(Stats.num(remaining)) more \(remaining == 1 ? "task" : "tasks") done \(when)."
        }
        let unlock = SummaryInput.Period(rawValue: period.rawValue)?.unlock ?? 0
        return "Unlocks once \(Stats.num(unlock)) \(unlock == 1 ? "task is" : "tasks are") done \(when): \(Stats.num(remaining)) to go."
    }

    /// Under a summary: "Written today at 9:05 PM · 2,800 tokens".
    static func summaryMeta(_ saved: SavedSummary, today: DayKey) -> String {
        "Written \(writtenAt(saved.createdAt, today: today)) · \(Stats.num(saved.tokens)) \(saved.tokens == 1 ? "token" : "tokens")"
    }

    /// The period the summary is about: its name, and its dates when the name isn't them ("This week · Dec 7 – 13").
    static func summaryAbout(name: String, label: String) -> String { name == label ? name : "\(name) · \(label)" }

    /// The button in the bar, for VoiceOver: whether the period on screen has a summary, or one being written.
    static func summaryToggle(_ mark: SummaryMark) -> String {
        switch mark {
        case .written: "AI summary: one is written for this period"
        case .writing: "AI summary: Claude is writing it"
        case .none: "AI summary"
        }
    }

    /// Why the button is off, said on a tap (and to the pointer): nil when it isn't. `left` is today's tokens left
    /// (nil: not known yet).
    static func summaryWhy(_ period: Stats.Period, current: Bool, state: SummaryState?, remaining: Int, left: Int?) -> String? {
        guard let state else { return nil }
        let when = when(period, current: current)
        let n = "\(Stats.num(remaining)) more \(remaining == 1 ? "task" : "tasks")"
        if remaining > 0 {
            return state.current != nil || state.since != nil
                ? "Write again after \(n) done \(when)"
                : "Finish \(n) \(when) to unlock the summary"
        }
        if let left, left < summaryCost { return "Not enough AI tokens left today. More tomorrow." }
        return nil
    }

    /// What a summary costs, said to the pointer over the button: "About 3,000 tokens of your 41,200 left today."
    static func summaryPrice(left: Int?) -> String {
        guard let left else { return "About \(Stats.num(summaryCost)) tokens." }
        return "About \(Stats.num(summaryCost)) tokens of your \(Stats.num(left)) left today."
    }

    /// The server's own count says the summary waits (its numbers stand): "3 more tasks to finish this week before the
    /// next summary."
    static func summaryLocked(_ period: Stats.Period, current: Bool, written: Bool, need: Int, done: Int) -> String {
        let n = need - done
        let tasks = "\(Stats.num(n)) more \(n == 1 ? "task" : "tasks")"
        return "\(tasks) to finish \(when(period, current: current)) before the \(written ? "next summary" : "summary")."
    }

    /// What the one thing to try is for: "Next week:".
    static func next(_ period: String) -> String {
        ["day", "week", "month", "year"].contains(period) ? "Next \(period):" : "Next week:"
    }

    /// When a summary was written: "today at 9:05 PM", "Nov 3, 9:05 PM", "Dec 30, 2025, 6:12 PM".
    static func writtenAt(_ iso: String, today: DayKey) -> String {
        let millis = TaskSorting.milliseconds(iso)
        let date = Date(timeIntervalSince1970: millis / 1000)
        let day = DayKey(date)
        let time = date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits))
        if day == today { return "today at \(time)" }
        return "\(Dates.short(day))\(day.year != today.year ? ", \(day.year)" : ""), \(time)"
    }

    /// A period's name in the history: "Week".
    static func periodName(_ period: String) -> String { period.prefix(1).uppercased() + period.dropFirst() }

    /// Under "Summary history": "3 summaries, newest first".
    static func historyCount(_ n: Int) -> String {
        "\(Stats.num(n)) \(n == 1 ? "summary" : "summaries"), newest first"
    }

    // MARK: Rhythm

    /// A day of Rhythm, pointed at: "Fri, Dec 4 · 1 done", "Today · nothing done", "Tue, Dec 8" (ahead),
    /// "Mon, Oct 5 · before you started".
    static func tip(_ c: Stats.Cell, today: DayKey) -> String {
        let name = c.today ? "Today" : Dates.medium(c.day)
        if c.day > today { return name }
        if c.ahead { return "\(name) · before you started" }
        return "\(name) · \(c.done > 0 ? "\(Stats.num(c.done)) done" : "nothing done")"
    }
}
