import Foundation

/// The days of a week something is done on; bit 0 is Sunday (`DayKey.dayOfWeek`). Or, with the top bit, one day of every month.
struct Weekdays: OptionSet, Hashable, Sendable {
    let rawValue: UInt8

    static let every = Weekdays(rawValue: 0b111_1111), working = Weekdays(rawValue: 0b011_1110)

    static func day(_ dayOfWeek: Int) -> Weekdays { Weekdays(rawValue: 1 << UInt8(dayOfWeek)) }
    /// Once a month, on this day of it; a month that is shorter has it on its last.
    static func monthly(_ day: Int) -> Weekdays { Weekdays(rawValue: monthBit | UInt8(max(0, min(31, day)))) }

    private static let monthBit: UInt8 = 0b1000_0000

    /// The day of the month, where it is once a month.
    var monthDay: Int? { rawValue & Self.monthBit == 0 ? nil : Int(rawValue & 0b1_1111) }
    func has(_ day: DayKey) -> Bool {
        guard let monthDay else { return on(day.dayOfWeek) }
        return day.day == min(monthDay, DayKey.daysIn(year: day.year, month: day.month))
    }
    /// Whether that day of the week is one of them (0: Sunday).
    func on(_ dayOfWeek: Int) -> Bool { monthDay == nil && contains(.day(dayOfWeek)) }
    /// How many days of a week.
    var count: Int { monthDay == nil ? rawValue.nonzeroBitCount : 0 }
}

/// One thing on many days, a tick a day: thirty days of training, Spanish on weekdays. It is made of ordinary tasks, one on each
/// of its days, so every page shows them as what they are, the web too. What holds them together is their ids: the client
/// makes them, and a UUID of version 8 is there to say something of its own (RFC 9562). These say which run a task belongs to, its
/// number in it, and the days of the week the run goes by.
///
/// It is so many times, not so many dates: a day that was missed goes to the end (`TaskStore.settleRuns`), and nothing of it is
/// left behind as a debt.
///
/// Or it has no end (`endless`): the trash on Mondays, the rent on the 1st. Then the next stretch of its days is there, and as they
/// go by more are laid out after them.
struct Run: Identifiable, Equatable, Sendable {
    /// What its tasks' ids have in common.
    let id: String
    let days: Weekdays
    var endless = false
    /// In the order they were done, then in the order they are to be.
    let done: [TaskItem]
    let open: [TaskItem]

    var count: Int { done.count + open.count }
    var goalId: String? { (open.first ?? done.last)?.goalId }
    /// The day the last of it is on.
    var ends: DayKey? { (open.last ?? done.last)?.date }

    /// Today's: still to do, or done. (One left from a day before is today's as well: it moves as soon as the app has seen it.)
    func due(_ today: DayKey) -> TaskItem? { doneOn(today) == nil ? open.first { $0.date <= today } : nil }
    func doneOn(_ day: DayKey) -> TaskItem? { done.last { $0.date == day } }

    /// Which day of it a task is, from 1.
    func number(of id: String) -> Int? { (done + open).firstIndex { $0.id == id }.map { $0 + 1 } }

    /// The 13th of 30.
    struct Place: Hashable, Sendable { var n: Int; var count: Int }

    /// Where each task that is one of many days stands among them.
    static func places(in tasks: some Sequence<TaskItem>) -> [String: Place] {
        all(in: tasks).reduce(into: [:]) { out, run in
            guard !run.endless else { return }
            for (i, task) in (run.done + run.open).enumerated() { out[task.id] = Place(n: i + 1, count: run.count) }
        }
    }

    /// How many of its days in a row have been done up to now (a day still to come today doesn't break it).
    func streak(_ today: DayKey) -> Int {
        let on = Set(done.map(\.date))
        guard let first = done.first?.date else { return 0 }
        var day = on.contains(today) ? today : today.adding(days: -1), n = 0
        while day >= first {
            if on.contains(day) { n += 1 } else if days.has(day) { break }
            day = day.adding(days: -1)
        }
        return n
    }

    // MARK: Made of tasks

    /// All the runs among some tasks.
    static func all(in tasks: some Sequence<TaskItem>) -> [Run] {
        var groups: [String: (mark: Mark, tasks: [TaskItem])] = [:]
        for task in tasks {
            guard let mark = Mark(task.id) else { continue }
            groups[mark.run, default: (mark, [])].tasks.append(task)
            // (The days were changed on the way: the latest say.)
            if mark.index > groups[mark.run]!.mark.index { groups[mark.run]!.mark = mark }
        }
        return groups.map { key, group in
            Run(id: key, days: group.mark.days, endless: group.mark.endless,
                done: group.tasks.filter(\.done).sorted { ($0.date, $0.id) < ($1.date, $1.id) },
                open: group.tasks.filter { !$0.done }.sorted { ($0.date, $0.id) < ($1.date, $1.id) })
        }
    }

    /// What a goal's days are ticked off on: its latest run that is still going. (One that is over has reached its goal; one that
    /// was given up leaves the days that were done as steps.)
    static func current(of tasks: some Sequence<TaskItem>) -> Run? { latest(all(in: tasks).filter { !$0.open.isEmpty }) }

    /// The same, once the last of its days has been ticked too.
    static func finished(of tasks: some Sequence<TaskItem>) -> Run? { latest(all(in: tasks)).flatMap { $0.open.isEmpty ? $0 : nil } }

    private static func latest(_ runs: [Run]) -> Run? {
        runs.max { ($0.ends ?? DayKey(year: 1, month: 1, day: 1)) < ($1.ends ?? DayKey(year: 1, month: 1, day: 1)) }
    }

    /// `count` days from `day` on, on these days of the week.
    static func dates(from day: DayKey, count: Int, on days: Weekdays, without: Set<DayKey> = []) -> [DayKey] {
        guard !days.isEmpty else { return [] }
        var out: [DayKey] = [], day = day
        while out.count < count {
            if days.has(day), !without.contains(day) { out.append(day) }
            day = day.adding(days: 1)
        }
        return out
    }

    /// As many as one run may have: what a year holds. (So far ahead the app knows the days.)
    static let most = 365
    /// The same of these days of the week.
    static func most(on days: Weekdays) -> Int { days == .every ? most : days.monthDay != nil ? 12 : days.count * 52 }

    /// As a number of times: no end.
    static let always = 0
    /// So many of an endless run are laid out: two months of days, half a year of weeks, a year of months. Once a good part of
    /// them has gone by, more follow (`TaskStore.settleRuns`).
    static func ahead(on days: Weekdays) -> Int { days.monthDay != nil ? 12 : max(26, days.count * 9) }
    static func runsShort(_ open: Int, on days: Weekdays) -> Bool { open > 0 && open * 5 < ahead(on: days) * 4 }

    /// What the id of a run's task says.
    struct Mark {
        let run: String
        let index: Int
        let days: Weekdays
        let endless: Bool

        private static let sign = "-8da1-8000-", always = "-8da1-8001-"
        /// As far as its number goes.
        static let last = 0xfff

        /// xxxxxxxx-xxxx-8da1-8000-iiiwwxxxxxxx: the run, the task's number in it, the days of the week. (8001: it has no end.)
        init?(_ id: String) {
            guard id.utf8.count == 36 else { return nil }
            endless = id.dropFirst(13).hasPrefix(Self.always)
            guard endless || id.dropFirst(13).hasPrefix(Self.sign) else { return nil }
            let tail = id.dropFirst(24)
            guard let index = Int(tail.prefix(3), radix: 16), let days = UInt8(tail.dropFirst(3).prefix(2), radix: 16) else { return nil }
            run = String(id.prefix(13)) + tail.dropFirst(5)
            self.index = index
            self.days = Weekdays(rawValue: days)
        }

        static func id(run: String, index: Int, days: Weekdays, endless: Bool = false) -> String {
            run.prefix(13) + (endless ? always : sign) + hex(index, 3) + hex(Int(days.rawValue), 2) + run.dropFirst(13)
        }

        static func newRun() -> String {
            let random = TaskItem.newID()
            return String(random.prefix(13)) + random.suffix(7)
        }

        private static func hex(_ n: Int, _ width: Int) -> String {
            let digits = String(n, radix: 16)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
    }
}

/// What people say of how often: "every day", "30 days", "on weekdays", "every Monday and Friday", "on the 1st of every month", in the
/// app's four languages. The words are found, not guessed at: anything else stays a plain title.
struct Rhythm: Equatable, Sendable {
    /// ("Every week" has none, and "every month" the day 0: they go by the day it begins on, `on`.)
    var days = Weekdays.every
    /// How many times (nil: they didn't say).
    var count: Int?
    /// The title without those words (all of it, where nothing else is there).
    var title: String
    /// What is left of the text without them ("" when nothing is).
    var rest = ""

    /// As many days as a goal has when nobody says. (A task then has no end.)
    static let usual = 30

    /// Its days, for something that begins on `day`.
    func on(_ day: DayKey) -> Weekdays { days.isEmpty ? .day(day.dayOfWeek) : days.monthDay == 0 ? .monthly(day.day) : days }
    /// It goes by days of the week, as a goal does.
    var weekly: Bool { !days.isEmpty && days.monthDay == nil }

    nonisolated(unsafe) private static let everyDay = /(?i)\b(?:every\s?day|each day|daily|каждый день|ежедневно|codziennie|każdego dnia|co dzień|кожны дзень|штодня|штодзённа|штодзень)\b/
    nonisolated(unsafe) private static let working = /(?i)\b(?:on weekdays|every weekday|on workdays|по будням|в будни|w dni robocze|w tygodniu roboczym|па буднях|у будні)\b/
    /// "for 30 days", "30 days in a row", «на 30 дней», «в течение 30 дней», "przez 30 dni", «на працягу 30 дзён».
    nonisolated(unsafe) private static let span = /(?i)(?:\b(?:for|na|przez|на|у|в течение|на протяжении|на працягу)\s+)?(?:\bthe next\s+)?\b(\d{1,3})[\s-]?(days?|weeks?|months?|дней|дня|день|недел[иьюя]|месяц(?:а|ев)?|dni|dzień|tygodni(?:e|a)?|tydzień|miesi[ąę]c[ey]?|дзён|дні|дзень|тыдн[іяў]+|тыдзень|месяц[ыаў]*)\b(?:\s+(?:in a row|straight|подряд|z rzędu|запар))?/
    /// "in 5 days", «через 5 дней»: a date, not a rhythm.
    nonisolated(unsafe) private static let later = /(?i)\b(?:in|within|after|через|спустя|za|po|праз)\s+$/

    /// The days of the week by name, Sunday first; and as they are said of all of them ("on Mondays", «по понедельникам»).
    private static let names = ["sundays?|sun|воскресень[еяю]|niedziel[aęe]|нядзел[яюі]", "mondays?|mon|понедельник|poniedział(?:ek|ki)|панядзел(?:ак|кі)",
                                "tuesdays?|tues?|вторник|wtor(?:ek|ki)|аўтор(?:ак|кі)", "wednesdays?|wed|сред[ауы]|środ[aęy]|серад[ауы]",
                                "thursdays?|thurs?|thu|четверг|czwart(?:ek|ki)|чацв(?:ер|яргі)", "fridays?|fri|пятниц[ауы]|piąt(?:ek|ki)|пятніц[ауы]",
                                "saturdays?|sat|суббот[ауы]|sobot[aęy]|субот[ауы]"]
    private static let plurals = ["sundays|воскресеньям|niedziele|нядзелях", "mondays|понедельникам|poniedziałki|панядзелках", "tuesdays|вторникам|wtorki|аўторках",
                                  "wednesdays|средам|środy|серадах", "thursdays|четвергам|czwartki|чацвяргах", "fridays|пятницам|piątki|пятніцах",
                                  "saturdays|субботам|soboty|суботах"]
    /// "every Monday, Wednesday and Friday", «по вторникам и четвергам», "w poniedziałki i środy".
    nonisolated(unsafe) private static let someDays: Regex<Substring> = {
        let each = "(?:every|each|кажд(?:ый|ую|ое)|co|w każd[yą]|кожн(?:ы|ую))", all = "(?:on|по|we?|па)"
        let and = "(?:\\s*,\\s*|\\s+)(?:(?:and|и|i|і|oraz)\\s+)?"
        func list(_ lead: String, _ names: [String]) -> String {
            let name = "(?:\(names.joined(separator: "|")))\\b"
            return "\(lead)\\s+\(name)(?:\(and)(?:\(lead)\\s+)?\(name))*"
        }
        return try! Regex("(?i)\\b(?:\(list(each, names + plurals))|\(list(all, plurals)))", as: Substring.self)
    }()
    private static func named(_ words: Substring) -> Weekdays {
        (0..<7).reduce(into: Weekdays()) { days, i in
            if let name = try? Regex("(?i)\\b(?:\(names[i])|\(plurals[i]))\\b"), words.firstMatch(of: name) != nil { days.insert(.day(i)) }
        }
    }

    /// "on the 1st of every month", "every month on the 15th", «каждый месяц 5-го», «1 числа каждого месяца», "co miesiąc 10.".
    nonisolated(unsafe) private static let monthly = /(?i)\b(?:(?:on\s+)?(?:the\s+)?(\d{1,2})(?:st|nd|rd|th|-?го\s+числа|-?го|\s+числа|-?га\s+чысла|-?га|\s+чысла|\.?\s+dnia|\.)\s+(?:of\s+)?)?(?:every month|each month|каждый месяц|каждого месяца|ежемесячно|co miesiąc|każdego miesiąca|кожны месяц|кожнага месяца|штомесяц|monthly(?=\s*$|\s+on\b))(?:\s+(?:on\s+the\s+)?(\d{1,2})(?:st|nd|rd|th|-?го\s+числа|-?го|\s+числа|-?га\s+чысла|-?га|\s+чысла|\.?\s+dnia|\.)(?!\w))?/
    nonisolated(unsafe) private static let weekly = /(?i)\b(?:every week|each week|weekly(?=\s*$)|каждую неделю|еженедельно|co tydzień|każdego tygodnia|кожны тыдзень|штотыдзень)\b/

    static func read(_ text: String) -> Rhythm? {
        var rhythm = Rhythm(title: text), found = false, left = text
        if let words = left.firstMatch(of: everyDay) {
            left.removeSubrange(words.range)
            found = true
        } else if let words = left.firstMatch(of: working) {
            left.removeSubrange(words.range)
            rhythm.days = .working
            found = true
        } else if let words = left.firstMatch(of: someDays) {
            rhythm.days = named(left[words.range])
            left.removeSubrange(words.range)
            found = true
        } else if let words = left.firstMatch(of: monthly) {
            let day = (words.1 ?? words.2).flatMap { Int($0) } ?? 0
            rhythm.days = .monthly(day)
            left.removeSubrange(words.range)
            found = day <= 31
        } else if let words = left.firstMatch(of: weekly) {
            rhythm.days = []
            left.removeSubrange(words.range)
            found = true
        }
        guard found || rhythm.days == .every else { return nil }
        if let words = left.firstMatch(of: span), left[..<words.range.lowerBound].firstMatch(of: later) == nil, let n = Int(words.1), n > 0 {
            let unit = words.2.lowercased()
            let days = unit.hasPrefix("w") || unit.hasPrefix("нед") || unit.hasPrefix("ty") || unit.hasPrefix("ты") ? n * 7
                : unit.hasPrefix("m") || unit.hasPrefix("мес") ? n * 30 : n
            // (By itself only a stretch of days reads as one: "a 30-day challenge", «30 дней йоги», not "pack for 3 days".)
            if days <= Run.most, found || (days >= 7 && unit.first != "w" && !unit.hasPrefix("m") && !unit.hasPrefix("мес")) {
                // (Weeks and months are so many of its days: eight weeks of Mondays are eight.)
                let ofWeek = rhythm.days == .every ? 7 : max(1, rhythm.days.count)
                rhythm.count = rhythm.days.monthDay != nil ? max(1, days / 30) : ofWeek < 7 && (days == n * 7 || days == n * 30 || days % 7 == 0)
                    ? max(1, Int((Double(days) / 7 * Double(ofWeek)).rounded())) : days
                // The words go where they only say how long; where the title is about them («30 дней йоги») it stays whole.
                let after = left[words.range.upperBound...].trimmingCharacters(in: .whitespaces)
                if after.isEmpty || after.first?.isPunctuation == true { left.removeSubrange(words.range) }
                found = true
            }
        }
        guard found else { return nil }
        let title = left.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—"))
        rhythm.rest = title.prefix(1).uppercased() + title.dropFirst()
        if !title.isEmpty { rhythm.title = rhythm.rest }
        return rhythm
    }
}
