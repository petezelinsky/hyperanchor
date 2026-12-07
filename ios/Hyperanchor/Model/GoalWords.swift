import Foundation

/// How goals are put in words, word for word as on the web (src/components/goals/words.ts).
enum GoalWords {
    /// A deadline in a few letters, for the corner of a card: "No rush", "~ Jan", "~ 2027", "Jan 14".
    static func dueShort(_ d: GoalMath.Due, today: DayKey) -> String {
        guard let due = d.due else { return "No rush" }
        let year = due.year
        switch d.kind {
        case .year: return "~ \(year)"
        case .month: return "~ \(Dates.monthsShort[due.month - 1])\(year > today.year + 1 ? " \(year)" : "")"
        default: return Dates.short(due) + (year != today.year ? ", \(year)" : "")
        }
    }

    /// The same in words, beside the slider: "No rush", "Around January", "Sometime next year", "By January 14".
    static func dueLong(_ d: GoalMath.Due, today: DayKey) -> String {
        guard let due = d.due else { return "No rush" }
        let year = due.year
        switch d.kind {
        case .year:
            return year == today.year + 1 ? "Sometime next year" : year == today.year ? "Sometime this year" : "Sometime in \(year)"
        case .month:
            return "Around \(Dates.months[due.month - 1])\(year > today.year + 1 ? " \(year)" : "")"
        default:
            return "By \(Dates.months[due.month - 1]) \(due.day)\(year != today.year ? ", \(year)" : "")"
        }
    }

    /// When a goal was reached, short: "Nov 24" (with the year when it isn't this one).
    static func reachedOn(_ iso: String, today: DayKey) -> String {
        guard let day = GoalDates.day(ofISO: iso) else { return "" }
        return Dates.short(day) + (day.year != today.year ? ", \(day.year)" : "")
    }

    /// A week by its first day: "This week", "Last week", or its days ("Nov 9 – 15").
    static func weekName(_ start: DayKey, today: DayKey) -> String {
        let back = Int((Double(today.startOfWeek.days(since: start)) / 7 + 0.5).rounded(.down))
        switch back {
        case 0: return "This week"
        case 1: return "Last week"
        default: return Dates.shortRange(start, start.adding(days: 6), thisYear: today.year)
        }
    }

    /// A day as a step's row names it: "Today", "Tomorrow", else the weekday ("Thursday"); further off, the date.
    static func stepDay(_ day: DayKey, today: DayKey) -> String {
        if let relative = Dates.relative(day, today: today) { return relative }
        return abs(day.days(since: today)) > 6 ? Dates.short(day) : Dates.dayName(day)
    }

    /// The weekday a step was done on, short: "Tue".
    static func doneDay(_ day: DayKey) -> String { Dates.dayShort(day) }

    /// "30 min"
    static func minutes(_ n: Int) -> String { "\(number(n)) min" }

    /// A number as the web writes it in English (`num`): "1,200", "0.5".
    static func number(_ n: Double) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }

    static func number(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }
}
