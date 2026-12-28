import Foundation

/// Date labels, word for word as on the web (src/lib/dates.ts), in the language on screen.
enum Dates {
    /// The words dates are written with, in one language: the weekdays (by `DayKey.dayOfWeek`: 0 = Sunday) and the months, each
    /// month three ways: on its own as a heading ("November"), inside a date ("November 11", "11 ноября", "11 listopada",
    /// "11 лістапада"), and short ("Nov").
    private struct Words: Sendable {
        let days, daysShort, daysLetter: [String]
        /// After "for": "на пятницу".
        let daysFor: [String]
        let months, monthsIn: [String]
        /// Short, inside a date ("11 мая") and on its own (an axis: "май").
        let monthsShort, monthsShortAlone: [String]
        /// The day comes before the month: "11 November".
        let dayFirst: Bool
        let today, tomorrow, yesterday: String
    }

    private static let en = {
        let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let short = months.map { String($0.prefix(3)) }
        return Words(days: days, daysShort: days.map { String($0.prefix(3)) }, daysLetter: days.map { String($0.prefix(1)) }, daysFor: days,
                     months: months, monthsIn: months, monthsShort: short, monthsShortAlone: short, dayFirst: false,
                     today: "Today", tomorrow: "Tomorrow", yesterday: "Yesterday")
    }()
    private static let ru = Words(
        days: ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"],
        daysShort: ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"], daysLetter: ["В", "П", "В", "С", "Ч", "П", "С"],
        daysFor: ["воскресенье", "понедельник", "вторник", "среду", "четверг", "пятницу", "субботу"],
        months: ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"],
        monthsIn: ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"],
        monthsShort: ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"],
        monthsShortAlone: ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"],
        dayFirst: true, today: "Сегодня", tomorrow: "Завтра", yesterday: "Вчера")
    private static let pl = Words(
        days: ["Niedziela", "Poniedziałek", "Wtorek", "Środa", "Czwartek", "Piątek", "Sobota"],
        daysShort: ["Niedz", "Pon", "Wt", "Śr", "Czw", "Pt", "Sob"], daysLetter: ["N", "P", "W", "Ś", "C", "P", "S"],
        daysFor: ["niedzielę", "poniedziałek", "wtorek", "środę", "czwartek", "piątek", "sobotę"],
        months: ["Styczeń", "Luty", "Marzec", "Kwiecień", "Maj", "Czerwiec", "Lipiec", "Sierpień", "Wrzesień", "Październik", "Listopad", "Grudzień"],
        monthsIn: ["stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "września", "października", "listopada", "grudnia"],
        monthsShort: ["sty", "lut", "mar", "kwi", "maj", "cze", "lip", "sie", "wrz", "paź", "lis", "gru"],
        monthsShortAlone: ["sty", "lut", "mar", "kwi", "maj", "cze", "lip", "sie", "wrz", "paź", "lis", "gru"],
        dayFirst: true, today: "Dziś", tomorrow: "Jutro", yesterday: "Wczoraj")
    private static let be = Words(
        days: ["Нядзеля", "Панядзелак", "Аўторак", "Серада", "Чацвер", "Пятніца", "Субота"],
        daysShort: ["Нд", "Пн", "Аў", "Ср", "Чц", "Пт", "Сб"], daysLetter: ["Н", "П", "А", "С", "Ч", "П", "С"],
        daysFor: ["нядзелю", "панядзелак", "аўторак", "сераду", "чацвер", "пятніцу", "суботу"],
        months: ["Студзень", "Люты", "Сакавік", "Красавік", "Май", "Чэрвень", "Ліпень", "Жнівень", "Верасень", "Кастрычнік", "Лістапад", "Снежань"],
        monthsIn: ["студзеня", "лютага", "сакавіка", "красавіка", "мая", "чэрвеня", "ліпеня", "жніўня", "верасня", "кастрычніка", "лістапада", "снежня"],
        monthsShort: ["сту", "лют", "сак", "кра", "мая", "чэр", "ліп", "жні", "вер", "кас", "ліс", "сне"],
        monthsShortAlone: ["сту", "лют", "сак", "кра", "май", "чэр", "ліп", "жні", "вер", "кас", "ліс", "сне"],
        dayFirst: true, today: "Сёння", tomorrow: "Заўтра", yesterday: "Учора")

    private static var w: Words {
        switch Language.shared.current {
        case .en: en
        case .ru: ru
        case .pl: pl
        case .be: be
        }
    }

    /// The months on their own, as headings ("November 2026").
    static var months: [String] { w.months }
    /// The months short and on their own (an axis of a chart).
    static var monthsShort: [String] { w.monthsShortAlone }

    enum WeekdayForm { case full, short, letter, least }

    /// Weekday names in week order (from `DayKey.weekStart`): "Monday" / "Mon" / "M", …; `least`: as short as a calendar has them in
    /// the language, "M", «Пн», "Pn" (in Russian and Polish a letter alone stands for two of the days).
    static func weekdayNames(_ form: WeekdayForm) -> [String] {
        let w = w, names = switch form {
        case .full: w.days
        case .short: w.daysShort
        case .letter: w.daysLetter
        case .least: Language.shared.current == .en ? w.daysLetter : Language.shared.current == .pl ? ["Nd", "Pn", "Wt", "Śr", "Cz", "Pt", "So"] : w.daysShort
        }
        return (0..<7).map { names[($0 + DayKey.weekStart) % 7] }
    }

    /// "Thursday"
    static func dayName(_ d: DayKey) -> String { w.days[d.dayOfWeek] }
    /// "Thursday" as a sentence plans something for it: "for Thursday", «на четверг», "na środę".
    static func dayTo(_ d: DayKey) -> String { w.daysFor[d.dayOfWeek] }
    /// "Thu"
    static func dayShort(_ d: DayKey) -> String { w.daysShort[d.dayOfWeek] }

    /// A day of a month, the way the language orders them: "October 23" / «23 октября».
    private static func dayOf(_ d: DayKey, _ months: [String], _ w: Words) -> String {
        w.dayFirst ? "\(d.day) \(months[d.month - 1])" : "\(months[d.month - 1]) \(d.day)"
    }

    /// "Thursday, October 23"
    static func long(_ d: DayKey) -> String { "\(dayName(d)), \(dayMonth(d))" }
    /// "Thu, Oct 23"
    static func medium(_ d: DayKey) -> String { "\(dayShort(d)), \(short(d))" }
    /// "Oct 23"
    static func short(_ d: DayKey) -> String {
        let w = w
        return dayOf(d, w.monthsShort, w)
    }
    /// "October 23"
    static func dayMonth(_ d: DayKey) -> String {
        let w = w
        return dayOf(d, w.monthsIn, w)
    }

    /// A date as it stands inside a sentence: English keeps its capitals ("to Wed, Nov 11"), the others don't («на ср, 11 ноя»).
    static func midSentence(_ s: String) -> String {
        Language.shared.current == .en ? s : s.prefix(1).lowercased() + s.dropFirst()
    }

    /// A date's year, set after it: ", 2025" / " 2025".
    static func yearAfter(_ year: Int) -> String { w.dayFirst ? " \(year)" : ", \(year)" }
    /// The year after a date that isn't of this year; nothing after one that is.
    static func otherYear(_ d: DayKey, today: DayKey) -> String { d.year == today.year ? "" : yearAfter(d.year) }

    /// "9:05 PM", or "21:05" on a device that writes 24 hours (`formatTime`).
    static func time(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var words = Locale.Components(locale: Language.shared.current.locale)
        words.hourCycle = locale.hourCycle
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(components: words),
                                               calendar: calendar, timeZone: calendar.timeZone))
    }

    /// "Today" / "Tomorrow" / "Yesterday", otherwise nil.
    static func relative(_ key: DayKey, today: DayKey) -> String? {
        switch key.days(since: today) {
        case 0: w.today
        case 1: w.tomorrow
        case -1: w.yesterday
        default: nil
        }
    }

    /// A coming day as it stands after "for": "tomorrow", "Friday" («на пятницу»), and from a week on its date, "January 1"
    /// (`dayFor` on the web).
    static func dayFor(_ key: DayKey, today: DayKey) -> String {
        relative(key, today: today)?.lowercased() ?? (key.days(since: today) < 7 ? dayTo(key) : dayMonth(key))
    }

    /// "October 20 – 26, 2026", "Sep 29 – Oct 5, 2026" or "Dec 29, 2025 – Jan 4, 2026" («20–26 октября 2026»: no spaces between
    /// bare numbers).
    static func range(_ start: DayKey, _ end: DayKey) -> String {
        let w = w
        if start.year != end.year { return "\(short(start))\(yearAfter(start.year)) – \(short(end))\(yearAfter(end.year))" }
        if start.month != end.month { return "\(short(start)) – \(short(end))\(yearAfter(end.year))" }
        if w.dayFirst { return "\(start.day)–\(end.day) \(w.monthsIn[start.month - 1]) \(end.year)" }
        return "\(w.months[start.month - 1]) \(start.day) – \(end.day), \(end.year)"
    }

    /// First and last visible day of the month grid (whole weeks, from the first day of the week) for a month (1…12),
    /// and its number of rows.
    static func monthGrid(year: Int, month: Int) -> (start: DayKey, rows: Int, end: DayKey) {
        let first = DayKey(year: year, month: month, day: 1)
        let last = DayKey(year: year, month: month, day: DayKey.daysIn(year: year, month: month))
        let start = first.startOfWeek
        let rows = Int((Double(last.days(since: start) + 1) / 7).rounded(.up))
        return (start, rows, start.adding(days: rows * 7 - 1))
    }

    /// "Nov 9 – 15", "Oct 26 – Nov 1", with ", 2027" when the week ends in another year than `thisYear`
    /// (`shortRange` on the web).
    static func shortRange(_ start: DayKey, _ end: DayKey, thisYear: Int) -> String {
        let w = w, year = end.year != thisYear ? yearAfter(end.year) : ""
        if start.month != end.month || start.year != end.year { return "\(short(start)) – \(short(end))\(year)" }
        if w.dayFirst { return "\(start.day)–\(end.day) \(w.monthsShort[start.month - 1])\(year)" }
        return "\(w.monthsShort[start.month - 1]) \(start.day) – \(end.day)\(year)"
    }

    /// A period of Analytics by its dates: "Dec 7 – 13", "December 2026", "2026" (with the year where it isn't
    /// `thisYear`); nil: a single day (`datesOf` on the web).
    static func period(_ period: Stats.Period?, _ start: DayKey, _ end: DayKey, thisYear: Int) -> String {
        switch period {
        case .week: shortRange(start, end, thisYear: thisYear)
        case .month: "\(months[start.month - 1]) \(start.year)"
        case .year: String(start.year)
        case nil: start.year == thisYear ? short(start) : "\(short(start))\(yearAfter(start.year))"
        }
    }

    /// "1 task", "3 tasks" — in English only; a sentence with a count is `trn`.
    static func plural(_ n: Int, _ word: String, _ number: (Int) -> String = String.init) -> String { "\(number(n)) \(n == 1 ? word : word + "s")" }
}
