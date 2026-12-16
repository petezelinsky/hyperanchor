import Foundation

/// What Analytics writes, word for word as the web does (AnalyticsView.tsx, DoneChart.tsx, Effort.tsx, Rhythm.tsx): the
/// period's name, the comparison, the four numbers, a bar's words and the effort's line. Kept apart from the views so
/// the tests can read them.
enum AnalyticsWords {
    /// "1,234", as the web's `num()` writes it in English.
    static func num(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }

    /// "{n} task" / "{n} tasks" (the web's `trn`).
    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        (n == 1 ? one : many).replacingOccurrences(of: "{n}", with: num(n))
    }

    /// "Nov 9 – 15", "November 2026", "2026".
    static func label(_ page: Analytics.Page, today: DayKey) -> String {
        switch page.view {
        case .week: Dates.shortRange(page.start, page.end, thisYear: today.year)
        case .month: "\(Dates.months[page.start.month - 1]) \(page.start.year)"
        case .year: String(page.start.year)
        }
    }

    /// "This week", "Last month", or the period's dates.
    static func name(_ page: Analytics.Page, offset: Int, today: DayKey) -> String {
        let noun = page.view.rawValue
        if page.current { return "This \(noun)" }
        if offset == -1 { return "Last \(noun)" }
        return label(page, today: today)
    }

    /// Which way the comparison goes: up (more), down (fewer), or no arrow.
    enum Direction: Sendable { case up, down, none }

    /// The one comparison under the result.
    static func versus(_ page: Analytics.Page) -> (text: String, direction: Direction) {
        let noun = page.view.rawValue
        switch page.versus {
        case .early:
            return ("Before you started", .none)
        case .first:
            return ("The first \(noun) here", .none)
        case .now(let diff), .before(let diff):
            let than: String
            if case .now = page.versus { than = "this time last \(noun)" } else { than = "the \(noun) before" }
            let n = num(abs(diff))
            if diff > 0 { return ("\(n) more than \(than)", .up) }
            if diff < 0 { return ("\(n) fewer than \(than)", .down) }
            return ("The same as \(than)", .none)
        }
    }

    /// One of the four numbers: its name, the number, and the words under it.
    struct Stat: Hashable, Sendable {
        let name: String
        let value: String
        let note: String
    }

    /// Pace (per day, a year: per week), active days, effort, left open.
    static func stats(_ page: Analytics.Page) -> [Stat] {
        let total = page.total
        let current = page.current
        let pace: Stat = page.view == .year
            ? Stat(name: "Per week", value: page.pace.map { num(Int(JS.round($0))) } ?? "–", note: current ? "so far" : "on average")
            : Stat(name: "Per day", value: page.pace.map(Stats.fmt1) ?? "–", note: current ? "through yesterday" : "on average")
        let effortNote = total.done == 0 ? "nothing done"
            : total.sized == 0 ? "no sizes yet"
            : "\(Stats.fmt1(Double(total.effort) / Double(total.sized))) of 5 per task"
        return [
            pace,
            Stat(name: "Active days", value: num(total.active), note: current ? "of \(num(total.days)) so far" : "of \(num(total.days))"),
            Stat(name: "Effort", value: total.sized > 0 ? num(total.effort) : total.done > 0 ? "–" : "0", note: effortNote),
            Stat(name: "Left open", value: num(page.leftOpen), note: "on days gone by"),
        ]
    }

    // MARK: The chart

    /// "Done per day", or "Done per month" for a year.
    static func chartTitle(_ view: Stats.Period) -> String { view == .year ? "Done per month" : "Done per day" }

    /// "avg 5.7", "avg 12".
    static func average(_ avg: Double) -> String { avg >= 10 ? num(Int(JS.round(avg))) : Stats.fmt1(avg) }

    /// The chart for VoiceOver: "Tasks done per day, Oct 19 – 25. Average 2."
    static func chartDescription(_ page: Analytics.Page, label: String) -> String {
        let what = page.view == .year ? "Tasks done per month" : "Tasks done per day"
        return "\(what), \(label).\(page.avg > 0 ? " Average \(average(page.avg))." : "")"
    }

    /// A bar's words: its name, what it held (a line or three), and its label under the chart, wide and narrow.
    struct BarWords: Hashable, Sendable {
        let name: String
        let lines: [String]
        let wide: String
        let short: String
    }

    static func bar(_ u: Analytics.Unit, view: Stats.Period, today: DayKey) -> BarWords {
        let t = u.tally
        let day = u.start
        let name = view == .year
            ? (u.now ? "\(Dates.months[day.month - 1]), so far" : Dates.months[day.month - 1])
            : (u.now ? "Today" : "\(Dates.dayName(day)), \(Dates.short(day))")
        var lines: [String] = []
        if u.future {
            lines.append(t.planned > 0 ? plural(t.planned, "{n} task planned", "{n} tasks planned") : "Nothing planned yet")
        } else if u.before {
            lines.append("Before you started")
        } else {
            if u.now && view != .year {
                lines.append("\(num(t.done)) of \(num(t.done + t.open)) done")
            } else if t.done > 0 {
                let open = t.open > 0 ? (u.past ? "\(num(t.open)) left open" : "\(num(t.open)) open") : ""
                lines.append(["\(num(t.done)) done", open].filter { !$0.isEmpty }.joined(separator: " · "))
            } else {
                lines.append(u.past ? (view == .year ? "Nothing done" : "A day off") : "Nothing done yet")
            }
            if t.sized > 0 { lines.append("Effort \(num(t.effort)) · \(Stats.fmt1(Double(t.effort) / Double(t.sized))) a task") }
            if t.planned > 0 { lines.append("\(num(t.planned)) planned") }
        }
        let wide: String
        let short: String
        switch view {
        case .year:
            wide = Dates.monthsShort[day.month - 1]
            short = wide
        case .week:
            wide = u.now ? name : "\(Dates.dayShort(day)) \(day.day)"
            short = Dates.dayShort(day)
        case .month:
            let near = abs(day.days(since: today)) <= 2
            wide = u.now ? name : (day.day == 1 || day.day % 7 == 1) && !near ? String(day.day) : ""
            short = wide
        }
        return BarWords(name: name, lines: lines, wide: wide, short: short)
    }

    /// Nothing in the period: what to say, and the way to plan it (or back to now).
    static func empty(_ page: Analytics.Page, label: String) -> (sentence: String, action: String) {
        let noun = page.view.rawValue
        if page.current {
            return ("Nothing planned this \(noun) yet.", page.view == .week ? "Plan your week" : "Plan your month")
        }
        return ("Nothing was planned in \(label).", "Back to this \(noun)")
    }

    // MARK: Effort and the rhythm

    /// The line under Effort: how many done tasks have a size, and who sized them.
    static func effortLine(_ total: Analytics.Tally, current: Bool) -> String {
        let done = total.done
        let sized = total.sized
        if done == 0 { return current ? "Nothing done yet" : "Nothing done then" }
        if sized == 0 { return done == 1 ? "The task done has no size yet" : "None of the \(num(done)) tasks done has a size yet" }
        if sized < done {
            return sized == 1 ? "\(num(sized)) of \(num(done)) tasks done has a size" : "\(num(sized)) of \(num(done)) tasks done have a size"
        }
        let tasks = plural(done, "{n} task done", "{n} tasks done")
        if total.byAI == sized { return "\(tasks), sized by Claude" }
        if total.byAI == 0 { return "\(tasks), sized by you" }
        return "\(tasks), sized by you and Claude"
    }

    /// What a size means: "Some effort · about an hour".
    static func sizeTip(_ size: Int) -> String { "\(Sizes.words[size]) · \(Sizes.times[size])" }

    /// A star of the rhythm, for VoiceOver and the pointer: "Thu, Oct 22 · 3 done".
    static func star(_ c: Analytics.Cell, today: DayKey) -> String {
        let name = c.today ? "Today" : Dates.medium(c.key)
        if c.key > today { return name }
        if c.ahead { return "\(name) · before you started" }
        return "\(name) · \(c.done > 0 ? "\(num(c.done)) done" : "nothing done")"
    }

    // MARK: The AI summary

    /// What the summary is written from: the page's own numbers and the titles of what was done and what's still open
    /// (`summaryInput` in AnalyticsView.tsx), with the period's first and last day so the server keeps it.
    static func summaryInput(_ view: Stats.Period, offset: Int, today: DayKey, firstDay: DayKey?, label: String,
                             byDate: (DayKey) -> [TaskItem]) -> SummaryInput {
        let b = Stats.bounds(view, offset: offset, today: today)
        let current = b.start <= today && today <= b.end
        let days = Stats.fromStart(Stats.dayStats(b, today: today, byDate: byDate), firstDay: firstDay)
        let prev = Stats.summarize(Stats.fromStart(Stats.dayStats(Stats.bounds(view, offset: offset - 1, today: today), today: today, byDate: byDate),
                                                   firstDay: firstDay))
        let sum = Stats.summarize(days)
        let short = Dates.weekdayNames(.short)
        return SummaryInput(
            period: SummaryPeriod(rawValue: view.rawValue) ?? .week,
            label: label,
            current: current,
            today: today,
            done: sum.completed,
            planned: sum.planned,
            upcoming: sum.upcoming,
            activeDays: sum.activeDays,
            elapsedDays: sum.elapsedDays,
            previous: prev.planned > 0 ? .init(done: prev.completed, planned: prev.planned) : nil,
            series: view == .year
                ? Stats.monthStats(days).map { .init(label: Dates.monthsShort[$0.month], done: $0.done, planned: $0.planned) }
                : days.map { .init(label: "\(Dates.dayShort($0.key)) \(Dates.short($0.key))\($0.isToday ? " (today)" : "")", done: $0.done, planned: $0.total) },
            weekdays: view == .week ? [] : Stats.weekdayStats(days).map { .init(day: short[$0.index], done: $0.done, planned: $0.planned) },
            doneTitles: Array(days.flatMap { d in d.tasks.filter(\.done).map(\.title) }.suffix(40)),
            openTitles: sum.open.prefix(25).map { .init(title: $0.task.title, date: Dates.short($0.day.key)) },
            start: b.start,
            end: b.end
        )
    }
}
