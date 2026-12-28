import Foundation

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

    /// `activeGoals`: how many goals are being worked on (the bar on Goals and on the Roadmap says it). `earliest`: the first day Analytics
    /// goes back to (nil: not known yet).
    init(router: Router, today: DayKey, activeGoals: Int = 0, earliest: @autoclosure () -> DayKey? = nil) {
        let year = { (d: DayKey) in Dates.otherYear(d, today: today) }
        switch router.tab {
        case .day:
            let sel = router.selected
            let relative = Dates.relative(sel, today: today)
            head = Head(
                title: relative ?? Dates.dayName(sel),
                titleNarrow: relative == nil ? Dates.medium(sel) + year(sel) : nil,
                soft: (relative != nil ? Dates.midSentence(Dates.long(sel)) : Dates.dayMonth(sel)) + year(sel),
                softShort: (relative != nil ? Dates.midSentence(Dates.medium(sel)) : Dates.short(sel)) + year(sel),
                picksDay: true
            )
            nav = Nav(prev: tr("Previous day"), next: tr("Next day"), back: sel != today ? tr("Back to today") : nil)
        case .week:
            let start = router.selected.startOfWeek
            let weeks = start.days(since: today.startOfWeek) / 7
            head = Head(
                title: weeks == 0 ? tr("This week") : weeks == -1 ? tr("Last week") : weeks == 1 ? tr("Next week") : tr("Week of {date}", ["date": Dates.short(start)]),
                soft: Dates.shortRange(start, start.adding(days: 6), thisYear: today.year),
                picksDay: true
            )
            nav = Nav(prev: tr("Previous week"), next: tr("Next week"), back: weeks != 0 ? tr("Back to this week") : nil)
        case .month:
            let m = router.month
            head = Head(title: Dates.months[m.month - 1], soft: String(m.year))
            nav = Nav(prev: tr("Previous month"), next: tr("Next month"), back: m != today.startOfMonth ? tr("Back to this month") : nil)
        case .analytics:
            let offset = router.periodOffset(today)
            let words = AnalyticsWords.period(router.period, offset: offset, today: today)
            let start = Stats.bounds(router.period, offset: offset, today: today).start
            // (A phone's bar has no room for the year of this month: "Analytics  December".)
            head = Head(title: tr("Analytics"), titleNarrow: offset < 0 ? words.short : nil, soft: words.dates, softShort: words.short)
            let step = router.period.step
            nav = Nav(prev: step.prev, next: step.next, prevDisabled: earliest().map { start <= $0 } ?? false,
                      nextDisabled: offset == 0, back: offset < 0 ? step.back : nil)
        case .goals:
            head = Head(title: tr("Goals"), soft: activeGoals > 0 ? trn(activeGoals, "{n} active", "{n} active") : nil)
            nav = nil
        case .agent:
            // The agent's page is today's.
            head = Head(title: tr("Agent"), soft: Dates.midSentence(Dates.long(today)), softShort: Dates.midSentence(Dates.medium(today)))
            nav = nil
        case .roadmap:
            head = Head(title: tr("Roadmap"), soft: activeGoals > 0 ? trn(activeGoals, "{n} goal ahead", "{n} goals ahead") : nil)
            nav = nil
        }
    }
}

private extension Stats.Period {
    /// The way from one to the next, and back to the one running now (`PERIODS` in src/components/analytics/words.ts).
    var step: (prev: String, next: String, back: String) {
        switch self {
        case .week: (tr("Previous week"), tr("Next week"), tr("Back to this week"))
        case .month: (tr("Previous month"), tr("Next month"), tr("Back to this month"))
        case .year: (tr("Previous year"), tr("Next year"), tr("Back to this year"))
        }
    }
}
