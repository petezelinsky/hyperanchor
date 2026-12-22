import SwiftUI

/// What the bar on top says for the page on screen, and where its arrows lead (`head` and `nav` in TaskApp.tsx).
@MainActor
struct BarModel {
    struct Head {
        var title: String
        /// In a narrow bar (a phone's), a day that isn't today, tomorrow or yesterday is named in one piece instead:
        /// "Wed, Nov 11", with no date beside it.
        var titleNarrow: String?
        /// The quiet part beside the title: the date in full, a range, the year.
        var soft: String?
        /// The same for phones ("Fri, Nov 13").
        var softShort: String?
        /// The title opens the month to pick a day from (Day and Week).
        var picksDay = false
    }

    struct Nav {
        var prev: String
        var next: String
        var prevDisabled = false
        var nextDisabled = false
        /// Away from the present: the way back to it.
        var back: String?
    }

    let head: Head
    let nav: Nav?

    /// `activeGoals`: how many goals are being worked on (the bar on Goals says it).
    init(router: Router, today: DayKey, activeGoals: Int = 0) {
        let year = { (d: DayKey) in d.year != today.year ? ", \(d.year)" : "" }
        switch router.tab {
        case .day:
            let sel = router.selected
            let relative = Dates.relative(sel, today: today)
            head = Head(
                title: relative ?? Dates.dayName(sel),
                titleNarrow: relative == nil ? Dates.medium(sel) + year(sel) : nil,
                soft: (relative != nil ? Dates.long(sel) : "\(Dates.months[sel.month - 1]) \(sel.day)") + year(sel),
                softShort: (relative != nil ? Dates.medium(sel) : Dates.short(sel)) + year(sel),
                picksDay: true
            )
            nav = Nav(prev: "Previous day", next: "Next day", back: sel != today ? "Back to today" : nil)
        case .week:
            let start = router.selected.startOfWeek
            let weeks = start.days(since: today.startOfWeek) / 7
            head = Head(
                title: weeks == 0 ? "This week" : weeks == -1 ? "Last week" : weeks == 1 ? "Next week" : "Week of \(Dates.short(start))",
                soft: Dates.shortRange(start, start.adding(days: 6), thisYear: today.year),
                picksDay: true
            )
            nav = Nav(prev: "Previous week", next: "Next week", back: weeks != 0 ? "Back to this week" : nil)
        case .month:
            let m = router.month
            head = Head(title: Dates.months[m.month - 1], soft: String(m.year))
            nav = Nav(prev: "Previous month", next: "Next month", back: m != today.startOfMonth ? "Back to this month" : nil)
        case .analytics:
            let b = Stats.bounds(router.period, offset: router.periodOffset, today: today)
            let soft = switch router.period {
            case .week: Dates.shortRange(b.start, b.end, thisYear: today.year)
            case .month: "\(Dates.months[b.start.month - 1]) \(b.start.year)"
            case .year: String(b.start.year)
            }
            head = Head(title: "Analytics", soft: soft)
            let name = router.period.rawValue
            nav = Nav(prev: "Previous \(name)", next: "Next \(name)", nextDisabled: router.periodOffset == 0,
                      back: router.periodOffset != 0 ? "Back to this \(name)" : nil)
        case .goals:
            head = Head(title: "Goals", soft: activeGoals > 0 ? "\(activeGoals) active" : nil)
            nav = nil
        case .agent:
            // The agent's page is today's.
            head = Head(title: "Agent", soft: Dates.long(today), softShort: Dates.medium(today))
            nav = nil
        case .roadmap:
            head = Head(title: "Roadmap", soft: router.roadmapSpan)
            nav = Nav(prev: "Earlier", next: "Later", prevDisabled: router.roadmapStart, nextDisabled: router.roadmapEnd,
                      back: router.roadmapAway ? "Back to today" : nil)
        }
    }
}
