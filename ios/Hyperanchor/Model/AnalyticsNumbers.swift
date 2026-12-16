import Foundation

/// The numbers of the Analytics page, worked out from the tasks alone (no words: the page writes those), ported one to
/// one from src/components/analytics/numbers.ts (AnalyticsParityTests check them against the web's own code). A period
/// is a week, a month or a year; its bars are its days, or a year's months. Days before the person's first task are not
/// theirs to be measured on ("before you started"), and a day still running (today) is not a result yet.
enum Analytics {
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
        /// Done tasks that have a size.
        var sized = 0
        /// Of those, the ones Claude sized.
        var byAI = 0
        /// Done tasks per size, XS to XXL.
        var levels = Array(repeating: 0, count: Sizes.names.count)
        /// Days gone by (from the first day, through today)…
        var days = 0
        /// …and those with something done.
        var active = 0

        mutating func add(_ t: Tally) {
            done += t.done
            open += t.open
            planned += t.planned
            effort += t.effort
            sized += t.sized
            byAI += t.byAI
            for i in levels.indices { levels[i] += t.levels[i] }
            days += t.days
            active += t.active
        }
    }

    /// A bar of the chart: a day (a week, a month), or a month (a year).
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

    /// A day of the rhythm.
    struct Cell: Identifiable, Hashable, Sendable {
        let key: DayKey
        let done: Int
        /// 0 (nothing done) to 4 (8 or more); nil for a day still ahead or before the first one.
        let level: Int?
        /// Ahead (nil level), or before the first day.
        let ahead: Bool
        let today: Bool
        var id: DayKey { key }
    }

    /// A week of the rhythm, and the month it names (0…11, as on the web) when one begins in it.
    struct RhythmWeek: Hashable, Sendable {
        var month: Int?
        let cells: [Cell]
    }

    /// How the period compares: over before the first day, the first period, or against the one before (as far into
    /// it as today is into this one, or the whole of it).
    enum Versus: Hashable, Sendable {
        case early
        case first
        case now(diff: Int)
        case before(diff: Int)
    }

    /// The chart's scale: its top line and the step between lines.
    struct Scale: Hashable, Sendable {
        let top: Int
        let step: Int
    }

    struct Page: Sendable {
        let view: Stats.Period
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

    /// Tasks done in a day → a step of gray: none, 1–2, 3–4, 5–7, 8 or more.
    static let shade = [0, 1, 3, 5, 8]
    static let rhythmWeeks = 16

    /// A top for the scale and a step: three or four lines.
    static func niceScale(_ most: Int) -> Scale {
        let steps = [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000]
        for s in steps {
            let lines = (most + s - 1) / s
            if lines <= 4 { return Scale(top: max(s, lines * s), step: s) }
        }
        let s = Int(pow(10, (log10(Double(most) / 4)).rounded(.up)))
        return Scale(top: (most + s - 1) / s * s, step: s)
    }

    /// The first day of the period `d` is in.
    private static func periodStart(_ view: Stats.Period, _ d: DayKey) -> DayKey {
        switch view {
        case .week: d.startOfWeek
        case .month: d.startOfMonth
        case .year: DayKey(year: d.year, month: 1, day: 1)
        }
    }

    /// What Analytics needs loaded for a period: the rhythm's sixteen weeks before it, through the end of the period.
    static func range(_ view: Stats.Period, offset: Int, today: DayKey) -> ClosedRange<DayKey> {
        let b = Stats.bounds(view, offset: offset, today: today)
        let prev = Stats.bounds(view, offset: offset - 1, today: today)
        let end = min(b.end, today)
        let first = end.startOfWeek.adding(days: -7 * (rhythmWeeks - 1))
        return min(first, prev.start)...b.end
    }

    /// The page's numbers for a period. `firstDay` is the person's first day with a task (nil: none yet, so today is
    /// their first); `byDate` gives a day's tasks.
    static func page(_ view: Stats.Period, offset: Int, today: DayKey, firstDay: DayKey?, byDate: (DayKey) -> [TaskItem]) -> Page {
        let joined = firstDay.map { $0 < today ? $0 : today } ?? today
        var memo: [DayKey: Tally] = [:]

        func day(_ key: DayKey) -> Tally {
            if let had = memo[key] { return had }
            var t = Tally()
            if key <= today && key >= joined { t.days = 1 }
            for task in byDate(key) {
                if task.done {
                    t.done += 1
                    if let s = task.size, Sizes.isSize(s) {
                        t.effort += s
                        t.sized += 1
                        t.levels[s] += 1
                        if task.sizeBy == .ai { t.byAI += 1 }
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
        let b = Stats.bounds(view, offset: offset, today: today)
        let current = b.start <= today && today <= b.end
        let total = count(b.start, b.end)

        // One plain comparison: as far into the previous period as today is into this one, or the whole of it.
        let prev = Stats.bounds(view, offset: offset - 1, today: today)
        let first = joined
        let versus: Versus
        if b.end < first {
            versus = .early
        } else if prev.start < periodStart(view, first) {
            versus = .first
        } else if current {
            let same = prev.start.adding(days: today.days(since: b.start))
            versus = .now(diff: total.done - count(prev.start, min(same, prev.end)).done)
        } else {
            versus = .before(diff: total.done - count(prev.start, prev.end).done)
        }

        // The pace, the days left open: over the days gone by, today aside while it runs.
        let settled = current ? (b.start <= yesterday ? count(b.start, yesterday) : Tally()) : total
        let pace: Double? = settled.days == 0 ? nil
            : view == .year ? Double(settled.done) / max(1, Double(settled.days) / 7) : Double(settled.done) / Double(settled.days)
        let leftOpen = b.start > yesterday ? 0 : current ? settled.open : count(b.start, min(b.end, yesterday)).open

        // The bars: the days of a week or a month, the months of a year.
        let spans: [(DayKey, DayKey)] = view == .year
            ? (1...12).map { m in
                let start = DayKey(year: b.start.year, month: m, day: 1)
                return (start, start.adding(days: DayKey.daysIn(year: b.start.year, month: m) - 1))
            }
            : (0..<b.days).map { i in (b.start.adding(days: i), b.start.adding(days: i)) }
        var units: [Unit] = []
        for (start, end) in spans {
            units.append(Unit(start: start, end: end, now: start <= today && today <= end, past: end < today, future: start > today,
                              before: end < first, tally: count(start, end)))
        }
        let most = units.map { $0.tally.done + $0.tally.open + $0.tally.planned }.max() ?? 0
        let gone = units.filter { $0.past && !$0.before }
        let avg = gone.isEmpty ? 0 : Double(gone.reduce(0) { $0 + $1.tally.done }) / Double(gone.count)

        // The rhythm: the sixteen weeks up to the end of the period (or today), a star a day.
        let until = min(b.end, today)
        let from = until.startOfWeek.adding(days: -7 * (rhythmWeeks - 1))
        var weeks: [RhythmWeek] = []
        for w in 0..<rhythmWeeks {
            let start = from.adding(days: 7 * w)
            let last = start.adding(days: 6)
            // The week a month begins in carries its name; the first week, its own month's (unless a name follows too
            // closely).
            let month: Int? = w == 0 ? start.month - 1 : last.day <= 7 ? last.month - 1 : nil
            if w > 0 && w <= 2 && month != nil { weeks[0].month = nil }
            var cells: [Cell] = []
            for i in 0..<7 {
                let key = start.adding(days: i)
                let ahead = key > today || key < joined
                let done = ahead ? 0 : day(key).done
                var level = 0
                for (l, least) in shade.enumerated() where done >= least { level = l }
                cells.append(Cell(key: key, done: done, level: ahead ? nil : level, ahead: ahead, today: key == today))
            }
            weeks.append(RhythmWeek(month: month, cells: cells))
        }

        return Page(view: view, start: b.start, end: b.end, current: current, total: total, versus: versus, pace: pace,
                    leftOpen: leftOpen, units: units, scale: niceScale(max(0, most)), avg: avg, rhythm: weeks)
    }
}
