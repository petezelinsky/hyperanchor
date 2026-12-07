import Foundation

/// Analytics' calculations. The first part is ported one to one from src/lib/stats.ts (WebParityTests check it against
/// the web's own code); what follows it is the redesigned page's own arithmetic, ported from the script of its board
/// (RdAnalytics.dc.html), and what the AI summary is written from.
enum Stats {
    enum Period: String, CaseIterable, Identifiable, Sendable {
        case week, month, year
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    struct Bounds: Hashable, Sendable {
        let start: DayKey
        let end: DayKey
        let days: Int
    }

    /// The week/month/year `offset` periods away from today's (offset ≤ 0).
    static func bounds(_ period: Period, offset: Int, today: DayKey) -> Bounds {
        switch period {
        case .week:
            let start = today.startOfWeek.adding(days: offset * 7)
            return Bounds(start: start, end: start.adding(days: 6), days: 7)
        case .month:
            let start = today.addingMonths(offset)
            let days = DayKey.daysIn(year: start.year, month: start.month)
            return Bounds(start: start, end: start.adding(days: days - 1), days: days)
        case .year:
            let start = DayKey(year: today.year + offset, month: 1, day: 1)
            let end = DayKey(year: start.year, month: 12, day: 31)
            return Bounds(start: start, end: end, days: end.days(since: start) + 1)
        }
    }

    /// What Progress needs loaded: the previous period (for comparisons) through the end of this one.
    static func range(_ period: Period, offset: Int, today: DayKey) -> ClosedRange<DayKey> {
        bounds(period, offset: offset - 1, today: today).start...bounds(period, offset: offset, today: today).end
    }

    struct DayStat: Hashable, Sendable, Identifiable {
        let key: DayKey
        let tasks: [TaskItem]
        let done: Int
        let total: Int
        /// Counts towards results: up to and including today (and, on the page, from the person's first task on).
        var elapsed: Bool
        let isToday: Bool
        var id: DayKey { key }
    }

    /// One entry per day of the period.
    static func dayStats(_ b: Bounds, today: DayKey, byDate: (DayKey) -> [TaskItem]) -> [DayStat] {
        (0..<b.days).map { i in
            let key = b.start.adding(days: i)
            let tasks = byDate(key)
            return DayStat(key: key, tasks: tasks, done: tasks.count { $0.done }, total: tasks.count, elapsed: key <= today, isToday: key == today)
        }
    }

    struct OpenTask: Hashable, Sendable, Identifiable {
        let task: TaskItem
        let day: DayStat
        var id: String { task.id }
    }

    struct Summary: Hashable, Sendable {
        let completed: Int
        let planned: Int
        let rate: Double?
        let elapsedDays: Int
        let activeDays: Int
        let avg: Double
        let best: DayStat?
        /// Newest first.
        let open: [OpenTask]
        let upcoming: Int
    }

    static func summarize(_ days: [DayStat]) -> Summary {
        let el = days.filter(\.elapsed)
        let completed = el.reduce(0) { $0 + $1.done }
        let planned = el.reduce(0) { $0 + $1.total }
        let best = el.reduce(nil as DayStat?) { b, d in d.done > (b?.done ?? 0) ? d : b }
        let open = el.flatMap { day in day.tasks.filter { !$0.done }.map { OpenTask(task: $0, day: day) } }.reversed()
        return Summary(
            completed: completed,
            planned: planned,
            rate: planned > 0 ? Double(completed) / Double(planned) : nil,
            elapsedDays: el.count,
            activeDays: el.count { $0.done > 0 },
            avg: el.isEmpty ? 0 : Double(completed) / Double(el.count),
            best: best,
            open: Array(open),
            upcoming: days.filter { !$0.elapsed }.reduce(0) { $0 + $1.total }
        )
    }

    struct WeekdayStat: Hashable, Sendable, Identifiable {
        let index: Int
        var done = 0
        var planned = 0
        var days = 0
        var avg: Double = 0
        var rate: Double?
        var id: Int { index }
    }

    /// Per weekday (in week order, see `DayKey.weekday`) across the elapsed days of the period.
    static func weekdayStats(_ days: [DayStat]) -> [WeekdayStat] {
        var out = (0..<7).map { WeekdayStat(index: $0) }
        for d in days where d.elapsed {
            out[d.key.weekday].done += d.done
            out[d.key.weekday].planned += d.total
            out[d.key.weekday].days += 1
        }
        for i in out.indices {
            out[i].avg = out[i].days > 0 ? Double(out[i].done) / Double(out[i].days) : 0
            out[i].rate = out[i].planned > 0 ? Double(out[i].done) / Double(out[i].planned) : nil
        }
        return out
    }

    struct MonthStat: Hashable, Sendable, Identifiable {
        /// 0…11, as on the web.
        let month: Int
        var done = 0
        var planned = 0
        var rate: Double?
        var activeDays = 0
        var elapsedDays = 0
        var days: [DayStat] = []
        var id: Int { month }
    }

    /// Per month, for the year view.
    static func monthStats(_ days: [DayStat]) -> [MonthStat] {
        var out = (0..<12).map { MonthStat(month: $0) }
        for d in days {
            let m = d.key.month - 1
            out[m].days.append(d)
            guard d.elapsed else { continue }
            out[m].done += d.done
            out[m].planned += d.total
            out[m].elapsedDays += 1
            if d.done > 0 { out[m].activeDays += 1 }
        }
        for i in out.indices { out[i].rate = out[i].planned > 0 ? Double(out[i].done) / Double(out[i].planned) : nil }
        return out
    }

    /// A round axis maximum ≥ v (at least 4).
    static func niceMax(_ v: Double) -> Double {
        if v <= 4 { return 4 }
        let step: Double = v <= 10 ? 2 : v <= 50 ? 5 : v <= 100 ? 10 : 50
        return (v / step).rounded(.up) * step
    }

    /// "1.5" → "1.5", "2.0" → "2".
    static func fmt1(_ n: Double) -> String {
        let s = JS.toFixed(n, 1)
        return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
    }

    /// "42%"
    static func pct(_ r: Double) -> String { "\(Int(JS.round(r * 100)))%" }
}

// MARK: - The page (the redesign's Analytics, as its board's script works it out)

extension Stats {
    /// "1159" → "1,159" (`num` in the board's script).
    static func num(_ n: Int) -> String {
        let digits = String(n.magnitude)
        var out = n < 0 ? "-" : ""
        for (i, digit) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return out
    }

    /// The first day of the week, month or year `day` is in (`startOf`).
    static func start(of period: Period, _ day: DayKey) -> DayKey {
        switch period {
        case .week: day.startOfWeek
        case .month: day.startOfMonth
        case .year: DayKey(year: day.year, month: 1, day: 1)
        }
    }

    /// The last day of the period that starts on `start` (`endOf`).
    static func end(of period: Period, _ start: DayKey) -> DayKey {
        switch period {
        case .week: start.adding(days: 6)
        case .month: DayKey(year: start.year, month: start.month, day: DayKey.daysIn(year: start.year, month: start.month))
        case .year: DayKey(year: start.year, month: 12, day: 31)
        }
    }

    /// The start of the period `k` periods away from the one that starts on `start` (`shift`).
    static func shift(_ period: Period, _ start: DayKey, by k: Int) -> DayKey {
        switch period {
        case .week: start.adding(days: 7 * k)
        case .month: start.addingMonths(k)
        case .year: DayKey(year: start.year + k, month: 1, day: 1)
        }
    }

    /// What a day, or a stretch of days, holds (`day` and `count` in the board's script): tasks done, left open (or still
    /// open today), planned on days ahead, and the effort of what got done, by size.
    struct Tally: Hashable, Sendable {
        var done = 0
        var open = 0
        var planned = 0
        /// The done tasks' sizes added up: XS counts 0 … XXL 5.
        var effort = 0
        /// The done tasks by size, XS to XXL.
        var sizes = [0, 0, 0, 0, 0, 0]
        /// Days gone by (today too) from the person's first day on, and how many of them had something done.
        var days = 0
        var active = 0
    }

    /// The person's days as the page counts them: nothing before their first day (`joined`), done tasks by their size —
    /// one nobody has sized counts as M, some effort, as the board's own guess does — and what isn't done as left open
    /// up to today, planned after it.
    final class Ledger {
        let today: DayKey
        let joined: DayKey
        private let tasks: (DayKey) -> [TaskItem]
        private var memo: [DayKey: Tally] = [:]

        init(today: DayKey, joined: DayKey, tasks: @escaping (DayKey) -> [TaskItem]) {
            self.today = today
            self.joined = joined
            self.tasks = tasks
        }

        /// One day (`day`).
        func day(_ n: DayKey) -> Tally {
            if let known = memo[n] { return known }
            var o = Tally()
            if n >= joined {
                for task in tasks(n) {
                    if task.done {
                        let e = (task.size ?? .m).effort
                        o.done += 1
                        o.effort += e
                        o.sizes[e] += 1
                    } else if n > today {
                        o.planned += 1
                    } else {
                        o.open += 1
                    }
                }
            }
            memo[n] = o
            return o
        }

        /// The days from `a` to `b`, both included (`count`).
        func count(_ a: DayKey, _ b: DayKey) -> Tally {
            var s = Tally()
            var n = a
            while n <= b {
                let x = day(n)
                s.done += x.done
                s.open += x.open
                s.planned += x.planned
                s.effort += x.effort
                for i in 0..<6 { s.sizes[i] += x.sizes[i] }
                if n <= today && n >= joined {
                    s.days += 1
                    if x.done > 0 { s.active += 1 }
                }
                n = n.adding(days: 1)
            }
            return s
        }
    }

    /// Which way the comparison under the period's number goes (its arrow; none when it's the same or the first).
    enum Trend: Sendable { case up, down, flat }

    /// One plain comparison under the number (`versus`): the period so far against as far into the one before, or a
    /// whole period against the whole one before.
    static func versus(_ period: Period, start a: DayKey, current: Bool, done: Int, ledger: Ledger) -> (text: String, trend: Trend) {
        let w = period.rawValue
        let pa = shift(period, a, by: -1)
        if pa < start(of: period, ledger.joined) { return ("The first \(w) here", .flat) }
        let pb: DayKey
        let tail: String
        if current {
            pb = min(pa.adding(days: ledger.today.days(since: a)), end(of: period, pa))
            tail = "this time last \(w)"
        } else {
            pb = end(of: period, pa)
            tail = "the \(w) before"
        }
        let d = done - ledger.count(pa, pb).done
        return d > 0 ? ("\(num(d)) more than \(tail)", .up) : d < 0 ? ("\(num(-d)) fewer than \(tail)", .down) : ("The same as \(tail)", .flat)
    }

    /// A top for the chart's scale and a step between its lines: three or four lines (`nice`).
    static func nice(_ most: Int) -> (top: Int, step: Int) {
        for s in [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000] {
            let k = (most + s - 1) / s
            if k <= 4 { return (max(s, k * s), s) }
        }
        return (most, most)
    }

    /// Tasks done in a day → a step of gray in Rhythm: none, 1–2, 3–4, 5–7, 8 or more (`shadeOf`).
    static func shade(_ done: Int) -> Int {
        [1, 3, 5, 8].lastIndex { done >= $0 }.map { $0 + 1 } ?? 0
    }

    /// Everything Analytics shows for one period (`renderVals` in the board's script): the result and its comparison,
    /// four plain numbers, a bar a day (a month for a year), the effort by size and the rhythm of the last 16 weeks.
    struct Page: Sendable {
        /// One of the four plain numbers beside the result: what it is, the number, and a few words under it.
        struct Figure: Hashable, Sendable {
            let name: String
            let value: String
            let note: String
        }

        /// A line of the chart's scale: how far up (in percent of the chart's height) and its number.
        struct Tick: Hashable, Sendable {
            let position: Double
            let label: String
        }

        enum Segment: Sendable { case done, open, planned }

        /// A bar: a day (a week, a month) or a month (a year).
        struct Bar: Identifiable, Hashable, Sendable {
            let index: Int
            let start: DayKey
            let end: DayKey
            /// Under the bar: "Mon 30", "Today", "8" (a month labels some days), "Jan".
            let label: String
            /// "Monday, Nov 30", "Today", "January, so far".
            let name: String
            /// What it held: "4 done · 2 left open", "Effort 6 · 1.5 a task", "7 tasks planned"…
            let lines: [String]
            let now: Bool
            let future: Bool
            let tally: Tally
            /// Heights in percent of the chart's: done (ink), open (gray), planned (paler).
            let done: Double
            let open: Double
            let planned: Double
            /// The segment on top, with the rounded corners.
            let top: Segment?
            /// The three together, where the bar's card stands.
            let stack: Double

            var id: Int { index }
            /// For VoiceOver: "Wednesday, Dec 2: 4 done · 2 left open, Effort 6 · 1.5 a task".
            var spoken: String { "\(name): \(lines.joined(separator: ", "))" }
        }

        struct Chart: Sendable {
            let period: Period
            /// "Done per day", "Done per month".
            let title: String
            /// "Tasks done per day, Nov 30 – Dec 6. Average 5.7."
            let spoken: String
            let bars: [Bar]
            let ticks: [Tick]
            /// The scale's top.
            let top: Int
            /// Done per day (per month in a year) over the days gone by; 0 when none are.
            let average: Double
            let averagePosition: Double
            /// "avg 5.7", "avg 104".
            let averageLabel: String
            let anyOpen: Bool
            let anyPlanned: Bool

            var hasAverage: Bool { average > 0 }
        }

        /// A size in Effort: how many of the done tasks had it, and its bar's height (`mixOf`, 64 points the most).
        struct Level: Identifiable, Hashable, Sendable {
            let size: TaskSize
            let count: Int
            let height: Int

            var id: Int { size.rawValue }
            /// "Size XS, a minute: 2 tasks"
            var spoken: String { "Size \(size.tag), \(size.word.lowercased()): \(Dates.plural(count, "task"))" }
        }

        /// The sixteen weeks up to the end of the period (or today), a square a day (`rhythmOf`).
        struct Rhythm: Sendable {
            struct Cell: Identifiable, Hashable, Sendable {
                let day: DayKey
                /// 0 (nothing done) … 4; nil for a day ahead or before the person's first.
                let shade: Int?
                let today: Bool
                /// In the period on the page.
                let inPeriod: Bool
                /// "Mon, Nov 30 · 8 done", "Today · 2 done", "Tue, Sep 22 · before you started".
                let tip: String
                let done: Int

                var id: DayKey { day }
            }

            /// Under each week's column: the month that begins in it ("" for most).
            let months: [String]
            /// Week by week, each from its first day.
            let cells: [Cell]
        }

        let period: Period
        let start: DayKey
        let end: DayKey
        let today: DayKey
        /// The period running now.
        let current: Bool
        /// "Nov 30 – Dec 6", "December 2026", "2026".
        let label: String
        /// "This week", "Last month", "Nov 2 – 8", "2025".
        let heading: String
        let tally: Tally
        let comparison: String
        let trend: Trend
        let figures: [Figure]
        let chart: Chart
        let levels: [Level]
        /// "What the 19 tasks done took, as Claude rated them".
        let effortNote: String
        let rhythm: Rhythm
        /// What the summary will be, before it's written.
        let invitation: String

        /// "1,159"
        var total: String { num(tally.done) }
        var totalWord: String { tally.done == 1 ? "task done" : "tasks done" }
        /// "This week: 19 tasks done. 1 fewer than this time last week."
        var spokenHead: String { "\(heading): \(tally.done) tasks done. \(comparison)." }

        /// The period `offset` periods from today's (offset ≤ 0).
        init(period: Period, offset: Int, ledger: Ledger) {
            self.init(period: period, start: Stats.shift(period, Stats.start(of: period, ledger.today), by: offset), ledger: ledger)
        }

        /// The period that starts on `a`.
        init(period: Period, start a: DayKey, ledger: Ledger) {
            let today = ledger.today
            let here = Stats.start(of: period, today)
            let b = Stats.end(of: period, a)
            let cur = a == here
            let w = period.rawValue
            self.period = period
            self.today = today
            start = a
            end = b
            current = cur
            label = switch period {
            case .week: Dates.shortRange(a, b, thisYear: today.year)
            case .month: "\(Dates.months[a.month - 1]) \(a.year)"
            case .year: String(a.year)
            }
            heading = cur ? "This \(w)" : a == Stats.shift(period, here, by: -1) ? "Last \(w)" : label

            let tot = ledger.count(a, b)
            tally = tot
            let vs = Stats.versus(period, start: a, current: cur, done: tot.done, ledger: ledger)
            comparison = vs.text
            trend = vs.trend

            // The four numbers beside the result: today, still under way, isn't a result yet.
            let gone = tot.days
            let upTo = cur ? max(0, gone - 1) : gone
            let doneTo = cur ? tot.done - ledger.day(today).done : tot.done
            let pace = period == .year
                ? Figure(name: "Per week", value: num(Int(JS.round(Double(doneTo) / max(1, Double(upTo) / 7)))),
                         note: cur ? "through last week" : "on average")
                : Figure(name: "Per day", value: upTo > 0 ? fmt1(Double(doneTo) / Double(upTo)) : "–",
                         note: cur ? "through yesterday" : "on average")
            let left = a < today ? ledger.count(a, min(b, today.adding(days: -1))).open : 0
            figures = [
                pace,
                Figure(name: "Active days", value: num(tot.active), note: "of \(num(gone))\(cur ? " so far" : "")"),
                Figure(name: "Effort", value: num(tot.effort),
                       note: tot.done > 0 ? "\(fmt1(Double(tot.effort) / Double(tot.done))) of 5 per task" : "nothing done"),
                Figure(name: "Left open", value: num(left), note: "on days gone by"),
            ]

            chart = Self.chart(period, periodLabel: label, ledger: ledger, start: a)
            levels = Self.levels(tot)
            effortNote = tot.done > 0 ? "What the \(Dates.plural(tot.done, "task")) done took, as Claude rated them" : "Nothing done \(cur ? "yet" : "then")"
            rhythm = Self.rhythm(a, b, ledger: ledger)
            invitation = "How \(cur ? "this \(w) is going" : "that \(w) went"), in a few lines, written by Claude."
        }

        /// The bars of a period: its days, or the months of a year (`units`).
        private static func units(_ period: Period, _ a: DayKey) -> [(a: DayKey, b: DayKey)] {
            if period == .year {
                return (1...12).map { m in
                    let first = DayKey(year: a.year, month: m, day: 1)
                    return (first, Stats.end(of: .month, first))
                }
            }
            return (0...Stats.end(of: period, a).days(since: a)).map { i in (a.adding(days: i), a.adding(days: i)) }
        }

        /// The chart (`chartOf`).
        private static func chart(_ period: Period, periodLabel: String, ledger: Ledger, start a: DayKey) -> Chart {
            let today = ledger.today
            let us = units(period, a)
            let vals = us.map { ledger.count($0.a, $0.b) }
            let most = vals.reduce(1) { max($0, $1.done + $1.open + $1.planned) }
            let sc = Stats.nice(most)
            // In percent of the chart's height, to the hundredth.
            let pc = { (v: Double) in JS.round(v / Double(sc.top) * 10000) / 100 }
            let ticks = stride(from: 0, through: sc.top, by: sc.step).map { Tick(position: pc(Double($0)), label: num($0)) }
            // The average: what got done per day (per month in a year) over the days already gone by.
            var gone = 0
            var sum = 0
            for (u, c) in zip(us, vals) where u.b < today && u.b >= ledger.joined {
                gone += 1
                sum += c.done
            }
            let avg = gone > 0 ? Double(sum) / Double(gone) : 0
            let bars = zip(us, vals).enumerated().map { (k, pair) -> Bar in
                let (u, c) = pair
                let now = u.a <= today && today <= u.b
                let past = u.b < today
                let future = u.a > today
                let hD = c.done > 0 ? pc(Double(c.done)) : 0
                let hO = c.open > 0 ? pc(Double(c.open)) : 0
                let hP = c.planned > 0 ? pc(Double(c.planned)) : 0
                let top: Segment? = hP > 0 ? .planned : hO > 0 ? .open : hD > 0 ? .done : nil
                let name: String
                let mark: String
                if period == .year {
                    name = Dates.months[u.a.month - 1] + (now ? ", so far" : "")
                    mark = Dates.monthsShort[u.a.month - 1]
                } else if now {
                    name = "Today"
                    mark = "Today"
                } else {
                    name = "\(Dates.dayName(u.a)), \(Dates.short(u.a))"
                    if period == .week {
                        mark = "\(Dates.dayShort(u.a)) \(u.a.day)"
                    } else {
                        // A month names its weeks' first days, not too close to today.
                        mark = (u.a.day == 1 || u.a.day % 7 == 1) && abs(u.a.days(since: today)) > 2 ? String(u.a.day) : ""
                    }
                }
                var lines: [String] = []
                if future {
                    lines.append(c.planned > 0 ? "\(Dates.plural(c.planned, "task")) planned" : "Nothing planned yet")
                } else if u.b < ledger.joined {
                    lines.append("Before you started")
                } else {
                    if now && period != .year {
                        lines.append("\(c.done) of \(c.done + c.open) done")
                    } else if c.done > 0 {
                        lines.append("\(num(c.done)) done" + (c.open > 0 ? " · \(num(c.open)) \(past ? "left open" : "open")" : ""))
                    } else {
                        lines.append(past ? (period == .year ? "Nothing done" : "A day off") : "Nothing done yet")
                    }
                    if c.done > 0 { lines.append("Effort \(num(c.effort)) · \(fmt1(Double(c.effort) / Double(c.done))) a task") }
                    if c.planned > 0 { lines.append("\(num(c.planned)) planned") }
                }
                return Bar(index: k, start: u.a, end: u.b, label: mark, name: name, lines: lines, now: now, future: future, tally: c,
                           done: hD, open: hO, planned: hP, top: top, stack: JS.round((hD + hO + hP) * 100) / 100)
            }
            let averageLabel = "avg " + (avg >= 10 ? num(Int(JS.round(avg))) : fmt1(avg))
            return Chart(
                period: period,
                title: period == .year ? "Done per month" : "Done per day",
                spoken: (period == .year ? "Tasks done per month, " : "Tasks done per day, ") + periodLabel + ". "
                    + averageLabel.replacingOccurrences(of: "avg", with: "Average") + ".",
                bars: bars, ticks: ticks, top: sc.top, average: avg, averagePosition: pc(avg), averageLabel: averageLabel,
                anyOpen: bars.contains { $0.open > 0 }, anyPlanned: bars.contains { $0.planned > 0 }
            )
        }

        /// The done tasks of the period by size (`mixOf`).
        private static func levels(_ tot: Tally) -> [Level] {
            let most = tot.sizes.reduce(1, max)
            return TaskSize.allCases.map { size in
                let n = tot.sizes[size.rawValue]
                return Level(size: size, count: n, height: n > 0 ? max(3, Int(JS.round(Double(n) / Double(most) * 64))) : 0)
            }
        }

        /// The sixteen weeks up to the end of the period, or today (`rhythmOf`).
        private static func rhythm(_ a: DayKey, _ b: DayKey, ledger: Ledger) -> Rhythm {
            let today = ledger.today
            let first = min(b, today).startOfWeek.adding(days: -7 * 15)
            var months: [String] = []
            var cells: [Rhythm.Cell] = []
            for w in 0..<16 {
                let monday = first.adding(days: 7 * w)
                let sunday = monday.adding(days: 6)
                var name = ""
                if w == 0 {
                    name = Dates.monthsShort[monday.month - 1]
                } else if sunday.day <= 7 {
                    // The week a month begins in carries its name.
                    name = Dates.monthsShort[sunday.month - 1]
                }
                // Two names too close: the second stays.
                if w > 0 && w <= 2 && !name.isEmpty { months[0] = "" }
                months.append(name)
                for k in 0..<7 {
                    let n = monday.adding(days: k)
                    let x = ledger.day(n)
                    let off = n > today || n < ledger.joined
                    let when = n == today ? "Today" : "\(Dates.dayShort(n)), \(Dates.short(n))"
                    let what = n > today ? "" : n < ledger.joined ? " · before you started" : " · " + (x.done > 0 ? "\(x.done) done" : "nothing done")
                    cells.append(Rhythm.Cell(day: n, shade: off ? nil : Stats.shade(x.done), today: n == today, inPeriod: n >= a && n <= b,
                                             tip: when + what, done: x.done))
                }
            }
            return Rhythm(months: months, cells: cells)
        }
    }
}

// MARK: - What the AI summary is written from

extension Stats {
    /// Days before the person's first task aren't theirs to be measured on: averages start when they started.
    static func fromStart(_ days: [DayStat], firstDay: DayKey?) -> [DayStat] {
        guard let firstDay else { return days }
        return days.map { d in
            var d = d
            if d.key < firstDay { d.elapsed = false }
            return d
        }
    }

    /// The period's numbers and the titles of what was done and what is still open, as the server writes the summary
    /// from them (`SummaryInput`), with the period's first and last day.
    static func summaryInput(_ period: Period, offset: Int, today: DayKey, firstDay: DayKey?, byDate: (DayKey) -> [TaskItem]) -> SummaryInput {
        let b = bounds(period, offset: offset, today: today)
        let days = fromStart(dayStats(b, today: today, byDate: byDate), firstDay: firstDay)
        let sum = summarize(days)
        let prevSum = summarize(fromStart(dayStats(bounds(period, offset: offset - 1, today: today), today: today, byDate: byDate), firstDay: firstDay))
        let short = Dates.weekdayNames(.short)
        let label = switch period {
        case .week: Dates.shortRange(b.start, b.end, thisYear: today.year)
        case .month: "\(Dates.months[b.start.month - 1]) \(b.start.year)"
        case .year: String(b.start.year)
        }
        return SummaryInput(
            period: SummaryInput.Period(rawValue: period.rawValue) ?? .week,
            start: b.start,
            end: b.end,
            label: label,
            current: offset == 0,
            today: today,
            done: sum.completed,
            planned: sum.planned,
            upcoming: sum.upcoming,
            activeDays: sum.activeDays,
            elapsedDays: sum.elapsedDays,
            previous: prevSum.planned > 0 ? .init(done: prevSum.completed, planned: prevSum.planned) : nil,
            series: period == .year
                ? monthStats(days).map { .init(label: Dates.monthsShort[$0.month], done: $0.done, planned: $0.planned) }
                : days.map { .init(label: "\(Dates.dayShort($0.key)) \(Dates.short($0.key))\($0.isToday ? " (today)" : "")", done: $0.done, planned: $0.total) },
            weekdays: period == .week ? [] : weekdayStats(days).map { .init(day: short[$0.index], done: $0.done, planned: $0.planned) },
            doneTitles: Array(days.flatMap { d in d.tasks.filter(\.done).map(\.title) }.suffix(40)),
            openTitles: sum.open.prefix(25).map { .init(title: $0.task.title, date: Dates.short($0.day.key)) }
        )
    }
}

/// JavaScript's number formatting, so figures match the web digit for digit.
enum JS {
    /// `Number.prototype.toFixed`: rounds the exact binary value of `x`, and an exact tie goes up.
    static func toFixed(_ x: Double, _ digits: Int) -> String {
        // printf's long expansion is exact; rounding it by hand avoids printf's ties-to-even.
        let exact = String(format: "%.60f", abs(x))
        let parts = exact.split(separator: ".")
        let whole = String(parts[0])
        let fraction = Array(parts[1])
        var kept = Array(whole + String(fraction.prefix(digits)))
        if fraction[digits] >= "5" {
            // Add one to the last kept digit, carrying.
            var i = kept.count - 1
            while i >= 0 {
                if kept[i] == "9" {
                    kept[i] = "0"
                    i -= 1
                } else {
                    kept[i] = Character(String(kept[i].wholeNumberValue! + 1))
                    break
                }
            }
            if i < 0 { kept.insert("1", at: 0) }
        }
        let intDigits = kept.count - digits
        let s = digits > 0 ? String(kept.prefix(intDigits)) + "." + String(kept.suffix(digits)) : String(kept)
        return x < 0 ? "-" + s : s
    }

    /// `Math.round`: halves round up (towards +∞).
    static func round(_ x: Double) -> Double { (x + 0.5).rounded(.down) }
}
