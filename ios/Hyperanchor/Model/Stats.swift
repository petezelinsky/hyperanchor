import Foundation

/// Analytics' calculations, ported one to one from the web: src/lib/stats.ts (WebParityTests check it against the web's
/// own code), the page's numbers from src/components/analytics/numbers.ts (AnalyticsPageTests, the same way), and what
/// the AI summary is written from.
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

// MARK: - The page (src/components/analytics/numbers.ts)

extension Stats {
    /// "1159" → "1,159" (`num` in src/lib/i18n.ts, in English).
    static func num(_ n: Int) -> String {
        let digits = String(n.magnitude)
        var out = n < 0 ? "-" : ""
        for (i, digit) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return out
    }

    /// The first day of the week, month or year `day` is in (`periodStart`).
    static func start(of period: Period, _ day: DayKey) -> DayKey {
        switch period {
        case .week: day.startOfWeek
        case .month: day.startOfMonth
        case .year: DayKey(year: day.year, month: 1, day: 1)
        }
    }

    /// Rhythm's weeks (`RHYTHM_WEEKS`).
    static let rhythmWeeks = 16

    /// What some days hold (`Tally`).
    struct Tally: Hashable, Sendable {
        /// Tasks done.
        var done = 0
        /// Not done, on days up to today: left open (still open, today).
        var open = 0
        /// Not done, on days after today: planned.
        var planned = 0
        /// The sizes of the done tasks that have one, added up (XS counts 0, XXL 5).
        var effort = 0
        /// Done tasks that have a size.
        var sized = 0
        /// Of those, the ones Claude sized.
        var byAi = 0
        /// Done tasks per size, XS to XXL.
        var levels = [0, 0, 0, 0, 0, 0]
        /// Days gone by (from the first day, through today), and those with something done.
        var days = 0
        var active = 0

        mutating func add(_ t: Tally) {
            done += t.done
            open += t.open
            planned += t.planned
            effort += t.effort
            sized += t.sized
            byAi += t.byAi
            for i in levels.indices { levels[i] += t.levels[i] }
            days += t.days
            active += t.active
        }
    }

    /// A bar: a day, or a year's month (`Unit`).
    struct Unit: Identifiable, Hashable, Sendable {
        /// The first day (a year's bar: the month's first day).
        let start: DayKey
        let end: DayKey
        /// Today is in it.
        let now: Bool
        /// Over before today.
        let past: Bool
        /// Not begun yet.
        let future: Bool
        /// Over before the person's first day.
        let before: Bool
        let tally: Tally

        var id: DayKey { start }
    }

    /// A day of Rhythm (`Cell`).
    struct Cell: Identifiable, Hashable, Sendable {
        let day: DayKey
        let done: Int
        /// 0 (nothing done) to 4 (8 or more); nil for a day still ahead or before the first one.
        let level: Int?
        /// Ahead (nil level), or before the first day.
        let ahead: Bool
        let today: Bool

        var id: DayKey { day }
    }

    /// A week of Rhythm: its seven days and, for the week a month begins in, the month (1…12).
    struct RhythmWeek: Hashable, Sendable {
        var month: Int?
        let cells: [Cell]
    }

    /// How the period compares: over before the first day ("early"), the first period, or against the one before — as
    /// far into it as today is into this one (`now`), or the whole of it (`before`).
    enum Versus: Hashable, Sendable {
        case early, first
        case now(Int)
        case before(Int)
    }

    /// The chart's scale: its top line and the step between lines.
    struct Scale: Hashable, Sendable {
        let top: Int
        let step: Int
    }

    /// The page's numbers for a period (`Page`).
    struct Page: Sendable {
        let period: Period
        let start: DayKey
        let end: DayKey
        /// The period on screen is the one running now.
        let current: Bool
        let total: Tally
        let versus: Versus
        /// Done per day (a year: per week) over the days gone by, today aside while it runs; nil: no day to count yet.
        let pace: Double?
        /// Tasks left open on the days gone by (today aside).
        let leftOpen: Int
        let units: [Unit]
        let scale: Scale
        /// Done per bar over the bars gone by; 0: none gone by yet.
        let avg: Double
        let rhythm: [RhythmWeek]
    }

    /// Tasks done in a day → a step of gray: none, 1–2, 3–4, 5–7, 8 or more (`SHADE`).
    private static let shade = [0, 1, 3, 5, 8]

    /// A top for the scale and a step: three or four lines (`niceScale`).
    static func niceScale(_ most: Int) -> Scale {
        for s in [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000] {
            let k = (max(0, most) + s - 1) / s
            if k <= 4 { return Scale(top: max(s, k * s), step: s) }
        }
        let s = Int(pow(10, (log10(Double(most) / 4)).rounded(.up)))
        return Scale(top: (most + s - 1) / s * s, step: s)
    }

    /// What Analytics needs loaded for a period: the rhythm's sixteen weeks before it, through the end of the period, and
    /// the period before it (`analyticsRange`).
    static func analyticsRange(_ period: Period, offset: Int, today: DayKey) -> ClosedRange<DayKey> {
        let b = bounds(period, offset: offset, today: today)
        let prev = bounds(period, offset: offset - 1, today: today)
        let first = min(b.end, today).startOfWeek.adding(days: -7 * (rhythmWeeks - 1))
        return min(first, prev.start)...b.end
    }

    /// The page's numbers for a period (`analytics`). `firstDay` is the person's first day with a task (nil: none yet,
    /// so today is their first); `byDate` gives a day's tasks.
    static func analytics(_ period: Period, offset: Int, today: DayKey, firstDay: DayKey?,
                          byDate: (DayKey) -> [TaskItem]) -> Page {
        let joined = firstDay.map { min($0, today) } ?? today
        var memo: [DayKey: Tally] = [:]

        func day(_ key: DayKey) -> Tally {
            if let had = memo[key] { return had }
            var t = Tally()
            if key <= today && key >= joined { t.days = 1 }
            for task in byDate(key) {
                if task.done {
                    t.done += 1
                    if let s = task.size {
                        t.effort += s.effort
                        t.sized += 1
                        t.levels[s.rawValue] += 1
                        if task.sizeBy == .ai { t.byAi += 1 }
                    }
                } else if key > today {
                    t.planned += 1
                } else {
                    t.open += 1
                }
            }
            if t.days > 0 && t.done > 0 { t.active = 1 }
            memo[key] = t
            return t
        }
        func count(_ from: DayKey, _ to: DayKey) -> Tally {
            var t = Tally()
            var d = from
            while d <= to {
                t.add(day(d))
                d = d.adding(days: 1)
            }
            return t
        }

        let yesterday = today.adding(days: -1)
        let b = bounds(period, offset: offset, today: today)
        let current = b.start <= today && today <= b.end
        let total = count(b.start, b.end)

        // One plain comparison: as far into the previous period as today is into this one, or the whole of it.
        let prev = bounds(period, offset: offset - 1, today: today)
        let versus: Versus
        if b.end < joined {
            versus = .early
        } else if prev.start < start(of: period, joined) {
            versus = .first
        } else if current {
            let same = prev.start.adding(days: today.days(since: b.start))
            versus = .now(total.done - count(prev.start, min(same, prev.end)).done)
        } else {
            versus = .before(total.done - count(prev.start, prev.end).done)
        }

        // The pace, the days left open: over the days gone by, today aside while it runs.
        let settled = current ? (b.start <= yesterday ? count(b.start, yesterday) : Tally()) : total
        let pace: Double? = settled.days == 0 ? nil
            : period == .year ? Double(settled.done) / max(1, Double(settled.days) / 7)
            : Double(settled.done) / Double(settled.days)
        let leftOpen = b.start > yesterday ? 0 : current ? settled.open : count(b.start, min(b.end, yesterday)).open

        // The bars: the days of a week or a month, the months of a year.
        let spans: [(DayKey, DayKey)] = period == .year
            ? (1...12).map { m in
                let first = DayKey(year: b.start.year, month: m, day: 1)
                return (first, first.adding(days: DayKey.daysIn(year: first.year, month: m) - 1))
            }
            : (0..<b.days).map { (b.start.adding(days: $0), b.start.adding(days: $0)) }
        let units = spans.map { s, e in
            Unit(start: s, end: e, now: s <= today && today <= e, past: e < today, future: s > today, before: e < joined,
                 tally: count(s, e))
        }
        let most = units.map { $0.tally.done + $0.tally.open + $0.tally.planned }.max() ?? 0
        let gone = units.filter { $0.past && !$0.before }
        let avg = gone.isEmpty ? 0 : Double(gone.reduce(0) { $0 + $1.tally.done }) / Double(gone.count)

        // The rhythm: the sixteen weeks up to the end of the period (or today), a square a day.
        let until = min(b.end, today)
        let from = until.startOfWeek.adding(days: -7 * (rhythmWeeks - 1))
        var weeks: [RhythmWeek] = []
        for w in 0..<rhythmWeeks {
            let first = from.adding(days: 7 * w)
            let last = first.adding(days: 6)
            // The week a month begins in carries its name; the first week, its own month's (unless a name follows too
            // closely).
            let month: Int? = w == 0 ? first.month : last.day <= 7 ? last.month : nil
            if w > 0 && w <= 2 && month != nil { weeks[0].month = nil }
            let cells = (0..<7).map { i -> Cell in
                let key = first.adding(days: i)
                let ahead = key > today || key < joined
                let done = ahead ? 0 : day(key).done
                let level = shade.lastIndex { done >= $0 } ?? 0
                return Cell(day: key, done: done, level: ahead ? nil : level, ahead: ahead, today: key == today)
            }
            weeks.append(RhythmWeek(month: month, cells: cells))
        }

        return Page(period: period, start: b.start, end: b.end, current: current, total: total, versus: versus, pace: pace,
                    leftOpen: leftOpen, units: units, scale: niceScale(most), avg: avg, rhythm: weeks)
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
