import Foundation

/// Analytics' calculations, ported one to one from the web: its periods (src/lib/stats.ts), the page's numbers
/// (src/components/analytics/numbers.ts) and what the AI summary is written from (summaryInput.ts). WebParityTests and
/// AnalyticsPageTests check them against what the web's own code gives.
enum Stats {
    // MARK: Periods

    enum Period: String, CaseIterable, Codable, Identifiable, Sendable {
        case week, month, year
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    struct Bounds: Hashable, Sendable {
        let start: DayKey
        let end: DayKey
    }

    /// The first and last day of the week, month or year `offset` periods away from today's (offset ≤ 0;
    /// `periodBounds`).
    static func bounds(_ period: Period, offset: Int, today: DayKey) -> Bounds {
        switch period {
        case .week:
            let start = today.startOfWeek.adding(days: offset * 7)
            return Bounds(start: start, end: start.adding(days: 6))
        case .month:
            return Bounds(start: today.addingMonths(offset), end: today.addingMonths(offset + 1).adding(days: -1))
        case .year:
            let year = today.year + offset
            return Bounds(start: DayKey(year: year, month: 1, day: 1), end: DayKey(year: year, month: 12, day: 31))
        }
    }

    /// How many periods away from today's the one with `day` in it is (`periodOffset`).
    static func offset(of day: DayKey, _ period: Period, today: DayKey) -> Int {
        switch period {
        case .week: day.startOfWeek.days(since: today.startOfWeek) / 7
        case .month: (day.year - today.year) * 12 + day.month - today.month
        case .year: day.year - today.year
        }
    }

    /// The day `n` periods on from `day`: the same day of the week, or the same date as far as that month has one
    /// (`periodShift`).
    static func shift(_ day: DayKey, by n: Int, _ period: Period) -> DayKey {
        if period == .week { return day.adding(days: n * 7) }
        let month = day.addingMonths(period == .year ? n * 12 : n)
        return month.adding(days: min(day.day, DayKey.daysIn(year: month.year, month: month.month)) - 1)
    }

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
}

// MARK: - The page

// The numbers of the Analytics page, worked out from the tasks alone (no words: AnalyticsWords writes those). A period is
// a week, a month or a year; its bars are its days, or a year's months. Days before the person's first task are not
// theirs to be measured on ("before you started"), and a day still running (today) is not a result yet: what it already
// has counts, what it doesn't have yet is not held against it.

extension Stats {
    /// What some days hold.
    struct Tally: Hashable, Sendable {
        /// Tasks done.
        var done = 0
        /// Not done, on days up to today: left open (still open, today).
        var open = 0
        /// Not done, on days after today: planned.
        var planned = 0
        /// The sizes of the done tasks that have one, added up (XS counts 0, XXL 5).
        var effort = 0
        /// Done tasks that have a size, and how many of each, XS to XXL.
        var sized = 0
        var levels = [0, 0, 0, 0, 0, 0]
        /// Days gone by since the first one (today among them once something is done on it), and those with something
        /// done.
        var days = 0
        var active = 0

        /// Everything there is to do on them, done or not: as tall as a bar stands.
        var all: Int { done + open + planned }

        mutating func add(_ t: Tally) {
            done += t.done
            open += t.open
            planned += t.planned
            effort += t.effort
            sized += t.sized
            for i in levels.indices { levels[i] += t.levels[i] }
            days += t.days
            active += t.active
        }
    }

    /// Where some days stand: over before the person's first one, gone by, running now (today is among them), or ahead.
    enum When: Sendable { case before, past, now, ahead }

    /// A bar of the chart (a day, or a month of the year), or a day in the rhythm.
    struct Unit: Identifiable, Hashable, Sendable {
        let start: DayKey
        let end: DayKey
        let when: When
        let tally: Tally

        var id: DayKey { start }

        /// Its step in the rhythm: 0 (nothing done), 1–2, 3–4, 5–7, 4 (8 tasks or more); nil when it is ahead or before
        /// the first day.
        var level: Int? {
            when == .before || when == .ahead ? nil : [0, 1, 3, 5, 8].lastIndex { tally.done >= $0 }
        }
    }

    /// A week of the rhythm, a star a day; the week a month begins in carries its number (1…12).
    struct RhythmWeek: Hashable, Sendable {
        var month: Int?
        let days: [Unit]
    }

    /// How the period compares with the one before it: over before the first day (`early`), the person's first one, or
    /// their first whole one (the first day is somewhere in the one before it), only just begun (`new`: nothing to hold
    /// against each other yet), or so many tasks more or fewer: against the same days of the last one while it runs
    /// (`now`), against the whole of it once it is over (`before`).
    enum Versus: Hashable, Sendable {
        case early, first, whole, new
        case now(Int)
        case before(Int)
    }

    /// What the chart's full height stands for, and the step between its lines.
    struct Scale: Hashable, Sendable {
        let top: Int
        let step: Int
    }

    struct Page: Hashable, Sendable {
        let period: Period
        let start: DayKey
        let end: DayKey
        /// The period on screen is the one running now.
        let current: Bool
        let total: Tally
        /// What the period before it holds.
        let previous: Tally
        let versus: Versus
        /// Done per bar (a day; a month, for a year) over the bars gone by, the one still running aside; nil: none has
        /// yet.
        let pace: Double?
        /// Tasks left open on the days gone by (today aside).
        let leftOpen: Int
        let units: [Unit]
        let scale: Scale
        /// Sixteen weeks.
        let rhythm: [RhythmWeek]
    }

    static let rhythmWeeks = 16

    /// The fullest bar stands as tall as the chart (a day of one or two tasks doesn't), and the step between the lines
    /// leaves four of them at most.
    static func chartScale(_ most: Int) -> Scale {
        let top = max(4, most)
        let steps = [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000]
        return Scale(top: top, step: steps.first { top <= 4 * $0 } ?? Int(pow(10, log10(Double(top) / 4).rounded(.up))))
    }

    /// The first of the sixteen weeks of the rhythm: they end with the period, or with today while it runs.
    private static func rhythmStart(_ end: DayKey, today: DayKey) -> DayKey {
        min(end, today).startOfWeek.adding(days: -7 * (rhythmWeeks - 1))
    }

    /// What Analytics needs loaded for a period: itself, the one before it, and the rhythm's sixteen whole weeks.
    static func analyticsRange(_ period: Period, offset: Int, today: DayKey) -> ClosedRange<DayKey> {
        let end = bounds(period, offset: offset, today: today).end
        let from = rhythmStart(end, today: today)
        return min(from, bounds(period, offset: offset - 1, today: today).start)...max(end, from.adding(days: 7 * rhythmWeeks - 1))
    }

    /// The page's numbers for a period. `firstDay` is the person's first day with a task (nil: none yet, so today is
    /// their first); `byDate` gives a day's tasks.
    static func analytics(_ period: Period, offset: Int, today: DayKey, firstDay: DayKey?,
                          byDate: (DayKey) -> [TaskItem]) -> Page {
        let first = min(firstDay ?? today, today)
        let yesterday = today.adding(days: -1)

        var memo: [DayKey: Tally] = [:]
        func day(_ key: DayKey) -> Tally {
            if let had = memo[key] { return had }
            var t = Tally()
            for task in byDate(key) {
                if task.done {
                    t.done += 1
                    if let size = task.size {
                        t.effort += size.effort
                        t.sized += 1
                        t.levels[size.rawValue] += 1
                    }
                } else if key > today {
                    t.planned += 1
                } else {
                    t.open += 1
                }
            }
            if key >= first && (key < today || (key == today && t.done > 0)) {
                t.days = 1
                if t.done > 0 { t.active = 1 }
            }
            memo[key] = t
            return t
        }
        func count(_ from: DayKey, _ to: DayKey) -> Tally {
            var t = Tally()
            for key in days(from, to) { t.add(day(key)) }
            return t
        }
        func unit(_ start: DayKey, _ end: DayKey) -> Unit {
            Unit(start: start, end: end, when: end < first ? .before : end < today ? .past : start <= today ? .now : .ahead,
                 tally: count(start, end))
        }

        let b = bounds(period, offset: offset, today: today)
        let prev = bounds(period, offset: offset - 1, today: today)
        let current = b.start <= today && today <= b.end
        let total = count(b.start, b.end)
        let previous = count(prev.start, prev.end)

        // One plain comparison. While the period runs, its days gone by stand against the same days of the last one, and
        // today counts only once it is ahead of its own day there (still running, it isn't behind yet). Over, whole
        // against whole.
        let versus: Versus
        if b.end < first {
            versus = .early
        } else if prev.end < first {
            versus = .first
        } else if prev.start < first {
            versus = .whole
        } else if current {
            let same = prev.start.adding(days: today.days(since: b.start))
            let gone = count(b.start, yesterday).done - count(prev.start, min(same.adding(days: -1), prev.end)).done
            let lead = day(today).done - (same <= prev.end ? day(same).done : 0)
            versus = same <= prev.start && lead < 0 ? .new : .now(gone + max(0, lead))
        } else {
            versus = .before(total.done - previous.done)
        }

        // The bars: the days of a week or a month, the months of a year.
        let units = period == .year
            ? (0..<12).map { unit(b.start.addingMonths($0), b.start.addingMonths($0 + 1).adding(days: -1)) }
            : days(b.start, b.end).map { unit($0, $0) }
        let past = units.filter { $0.when == .past }
        // (A first month of a few days says little of what a month is: it is left out once there are whole ones.)
        let whole = past.filter { $0.start >= first }
        let paced = whole.isEmpty ? past : whole
        let pace = paced.isEmpty ? nil : Double(paced.reduce(0) { $0 + $1.tally.done }) / Double(paced.count)

        // The rhythm. The week a month begins in carries its name; the first week, its own month's (unless a name follows
        // too closely).
        let from = rhythmStart(b.end, today: today)
        var rhythm = (0..<rhythmWeeks).map { w in
            let start = from.adding(days: 7 * w)
            let last = start.adding(days: 6)
            return RhythmWeek(month: last.day <= 7 ? last.month : w == 0 ? start.month : nil,
                              days: days(start, last).map { unit($0, $0) })
        }
        if rhythm[1].month != nil || rhythm[2].month != nil { rhythm[0].month = nil }

        return Page(period: period, start: b.start, end: b.end, current: current, total: total, previous: previous,
                    versus: versus, pace: pace, leftOpen: count(b.start, min(b.end, yesterday)).open, units: units,
                    scale: chartScale(units.map(\.tally.all).max() ?? 0), rhythm: rhythm)
    }

    /// Days `from` to `to` (both included), one by one; none when `to` comes first.
    static func days(_ from: DayKey, _ to: DayKey) -> [DayKey] {
        from <= to ? (0...to.days(since: from)).map(from.adding(days:)) : []
    }
}

// MARK: - What the AI summary is written from

extension Stats {
    /// The page's own numbers, and the titles of what got done and of what is open, for the server to write the summary
    /// from (`summaryInput`).
    static func summaryInput(_ period: Period, offset: Int, today: DayKey, firstDay: DayKey?,
                             byDate: (DayKey) -> [TaskItem]) -> SummaryInput {
        let page = analytics(period, offset: offset, today: today, firstDay: firstDay, byDate: byDate)
        func tried(_ t: Tally) -> Int { t.done + t.open }

        let tasks = days(page.start, page.end).flatMap(byDate)
        var weekdays = Dates.weekdayNames(.short).map { SummaryInput.Weekday(day: $0, done: 0, planned: 0) }
        for task in tasks {
            if task.done { weekdays[task.date.weekday].done += 1 }
            if task.done || task.date <= today { weekdays[task.date.weekday].planned += 1 }
        }
        let (total, previous) = (page.total, page.previous)
        return SummaryInput(
            period: period,
            start: page.start,
            end: page.end,
            label: Dates.period(period, page.start, page.end, thisYear: today.year),
            current: page.current,
            today: today,
            done: total.done,
            planned: tried(total),
            upcoming: total.planned,
            activeDays: total.active,
            elapsedDays: total.days,
            previous: tried(previous) > 0 ? .init(done: previous.done, planned: tried(previous)) : nil,
            series: page.units.map { u in
                period == .year
                    ? .init(label: Dates.monthsShort[u.start.month - 1], done: u.tally.done, planned: tried(u.tally))
                    : .init(label: "\(Dates.dayShort(u.start)) \(Dates.short(u.start))\(u.when == .now ? " (today)" : "")",
                            done: u.tally.done, planned: u.tally.all)
            },
            weekdays: period == .week ? [] : weekdays,
            doneTitles: tasks.filter(\.done).suffix(40).map(\.title),
            openTitles: tasks.filter { !$0.done && $0.date <= today }.suffix(25).reversed()
                .map { .init(title: $0.title, date: Dates.short($0.date)) }
        )
    }
}
