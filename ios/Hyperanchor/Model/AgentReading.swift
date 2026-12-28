import Foundation

/// What a wish says by its words alone, without any AI: the days it is about and how many tasks it asks for, in English,
/// Russian, Polish and Belarusian (a port of src/lib/agentWords.ts). The Agent's page shows it on its days while the person
/// is still writing, so that they see what they are about to get. It would rather see nothing than guess: Claude reads the
/// wish itself, and what it writes is what counts.
struct AgentReading: Equatable, Sendable {
    /// So many tasks, or as many as a plan of the day takes, a full day or a light one.
    enum Ask: Equatable, Sendable {
        case number(Int), plan, more, light
    }

    var days: [DayKey]
    /// nil: it doesn't say, or wants none.
    var ask: Ask?

    /// The person's own calendar. `late`: today is nearly over, and what says nothing else begins with tomorrow. `last`: the
    /// days of the plan just before, which "more" is about.
    struct Now {
        var today: DayKey
        var weekStart: Int
        var late = false
        var last: [DayKey] = []
    }

    /// Whether the words name a day themselves.
    static func names(_ text: String, _ now: Now) -> Bool { !daysIn(tokens(text), now).days.isEmpty }

    static func read(_ text: String, _ now: Now) -> AgentReading {
        let said = tokens(text), found = daysIn(said, now), days = found.days, rest = found.rest
        func at(_ i: Int) -> String { said.indices.contains(i) ? said[i] : "" }

        // How many: a number by the tasks it counts, by "more", or by the day ("5 for Friday"); "a task" is one; and a list of
        // them is as many as it has.
        let count = rest.first { i in
            let n = numberOf(at(i))
            if n == 0 || n > many { return false }
            if let counted = (1...3).first(where: { W.tasks(at(i + $0)) || numberOf(at(i + $0)) > 0 }), W.tasks(at(i + counted)) { return true }
            if at(i) == "a" { return false }
            return W.more(at(i + 1)) || W.more(at(i - 1)) || (W.for(at(i + 1)) && i + 2 < said.count && !rest.contains(i + 2))
        }
        let items = text.components(separatedBy: "\n").count { $0.range(of: #"^\s*(?:[-–—•*]|\d+[.)])\s+\S"#, options: .regularExpression) != nil }
        let after = listed(text)
        let some = count.map { numberOf(at($0)) } ?? (rest.contains { W.task(at($0)) } ? 1 : items > 0 ? items : after)

        let about = rest.filter { $0 != count && !isDash(at($0)) }
        func has(_ list: Words) -> Bool { about.contains { list(at($0)) } }
        // It says nothing but the days, and how full they are to be.
        let plain = about.allSatisfy { i in W.saying.contains { $0(at(i)) } }
        let wants = some > 0 || has(W.planning) || has(W.tasks) || (plain && (!days.isEmpty || has(W.much) || has(W.light)))
        // It is about the tasks that are there, or asks about them. («Что» asks, «что-нибудь» doesn't.)
        let standing = said.contains { W.standing($0) } || said.prefix(2).enumerated().contains { i, w in W.question(w) && !isDash(at(i + 1)) }
        if standing || !wants { return .init(days: days, ask: nil) }

        let ask: Ask = some > 0 ? .number(some) : has(W.light) ? .light : has(W.much) ? .more : .plan
        if days.count > 1 {
            // (one number for several days: for each of them, or for all?)
            let each = found.each || has(W.each) || ["по", "po", "па"].contains(at((count ?? 0) - 1))
            let all = some > 0 && !(count != nil && each)
            return .init(days: days, ask: all || (found.mixed && ask != .plan) ? nil : ask)
        }
        if !days.isEmpty { return .init(days: days, ask: ask) }
        // No day named: it is more of what was just planned, or it is for today.
        if !now.last.isEmpty, has(W.more) || has(W.adding) || has(W.much) {
            return .init(days: now.last, ask: now.last.count == 1 ? ask : some > 0 ? nil : .number(2))
        }
        // (Unless it does name a time, in words not known here.)
        func isTime(_ i: Int) -> Bool { about.contains(i) && !W.small(at(i)) && !W.tasks(at(i)) }
        let unclear = about.contains { W.untilWhen(at($0)) || (W.for(at($0)) && isTime($0 + 1)) }
        return unclear || (ask == .light && !now.last.isEmpty) ? .init(days: [], ask: nil) : .init(days: [found.start], ask: ask)
    }

    // MARK: Days

    /// The furthest day it reads, and the most tasks.
    private static let far = 366, many = 60

    /// What is named from one word on: its days, and where its name ends.
    private struct Named {
        var end: Int, from: Int, to: Int
        var weekday: Int?
        var single: Bool { from == to }
    }

    /// The days a wish names, and what is left of its words (their places), which is what it is about. `each`: what it says goes
    /// for every one of the days. `mixed`: a whole stretch of days is named, and one of them besides ("next week, Friday a light
    /// one").
    private static func daysIn(_ said: [String], _ calendar: Now) -> (days: [DayKey], rest: [Int], each: Bool, mixed: Bool, start: DayKey) {
        func at(_ i: Int) -> String { said.indices.contains(i) ? said[i] : "" }
        let today = calendar.today, now = today.ordinal, start = calendar.late ? now + 1 : now
        func weekdayOf(_ n: Int) -> Int { DayKey(ordinal: n).dayOfWeek }
        func dateOf(_ n: Int) -> Int { DayKey(ordinal: n).day }
        /// The first day of this week; and a weekday of the next one.
        let monday = now - (weekdayOf(now) - calendar.weekStart + 7) % 7
        func inNext(_ weekday: Int) -> Int { monday + 7 + (weekday - calendar.weekStart + 7) % 7 }
        let year = today.year, thisMonth = today.month - 1
        func dateIn(_ i: Int) -> Int { at(i).count <= 2 && isNumber(at(i)) ? Int(at(i)) ?? 0 : 0 }
        func monthIn(_ i: Int) -> Int { W.months.firstIndex { $0(at(i)) } ?? -1 }
        func one(_ day: Int, _ end: Int) -> Named { .init(end: end, from: day, to: day) }

        /// The next such date. (The year after it says nothing new.)
        func dated(_ date: Int, _ month: Int, _ end: Int) -> Named? {
            guard (0...11).contains(month), let n = [year, year + 1].map({ DayKey(year: $0, month: month + 1, day: 1).ordinal + date - 1 }).first(where: { $0 >= now }),
                  dateOf(n) == date else { return nil }
            return one(n, at(end).count == 4 && at(end).hasPrefix("20") && isNumber(at(end)) ? end + 1 : end)
        }
        /// "25.12", "25 December", "the 25th", "December 25", "25–28 December".
        func dateAt(_ i: Int) -> Named? {
            if let sign = at(i).firstIndex(where: { $0 == "." || $0 == "/" }), let a = Int(at(i)[..<sign]) {
                let b = at(i)[at(i).index(after: sign)...].prefix { $0.isNumber }
                if at(i)[sign] == ".", b.count < 2 || W.at(at(i - 1)) { return nil } // (an hour and a half, or half past ten)
                guard let b = Int(b) else { return nil }
                return at(i)[sign] == "/" && b > 12 ? dated(b, a - 1, i + 1) : dated(a, b - 1, i + 1)
            }
            let english = W.english(at(i)) ? 1 : 0, date = dateIn(i + english)
            guard date > 0 else { return nil }
            let to = isDash(at(i + english + 1)) || W.to(at(i + english + 1)) ? dateIn(i + english + 2) : 0
            let after = i + english + (to > date ? 3 : 1), month = english > 0 ? monthIn(i) : monthIn(after)
            if to > date, month >= 0 {
                guard let first = dated(date, month, 0), var last = dated(to, month, english > 0 ? after : after + 1) else { return nil }
                last.from = min(first.from, last.to)
                return last
            }
            let nth = after + (isDash(at(after)) ? 1 : 0)
            if english > 0 { return dated(date, month, W.ordinal(at(nth)) ? nth + 1 : after) }
            if month >= 0 { return dated(date, month, after + 1) }
            guard W.ordinal(at(nth)) else { return nil }
            let named = nth + (at(nth + 1) == "of" ? 2 : 1)
            if monthIn(named) >= 0 { return dated(date, monthIn(named), named + 1) }
            return (now..<now + 62).first { dateOf($0) == date }.map { one($0, nth + 1) }
        }
        func dayAt(_ i: Int) -> Named? {
            if W.today(at(i)) { return one(now, i + 1) }
            if W.afterTomorrow(at(i)) { return one(now + 2, i + 1) }
            if at(i) == "day", at(i + 1) == "after", at(i + 2) == "tomorrow" { return one(now + 2, i + 3) }
            if W.tomorrow(at(i)) { return one(now + 1, i + 1) }
            let next = W.next(at(i)) ? 1 : 0
            guard let weekday = W.weekdays.firstIndex(where: { $0(at(i + next)) }) else { return dateAt(i) }
            // ("Friday, January 1": the date says which one)
            if let date = dateAt(i + next + 1) { return date }
            var it = one(next > 0 ? inNext(weekday) : now + (weekday - weekdayOf(now) + 7) % 7, i + next + 1)
            it.weekday = weekday
            return it
        }
        func stretchAt(_ i: Int) -> Named? {
            let next = W.next(at(i)) ? 1 : 0, many = numberOf(at(i + next))
            let unit = i + next + (many > 0 ? (at(i + next + 1) == "of" ? 2 : 1) : 0), end = unit + 1
            let rest = said.prefix(max(0, i)).contains { W.this($0) }
            func last(_ n: Int) -> Named { .init(end: end, from: start, to: start + n - 1) }
            func month(_ m: Int, _ from: Int) -> Named {
                let first = DayKey(year: year, month: 1, day: 1).addingMonths(m)
                return .init(end: end, from: max(from, first.ordinal), to: first.addingMonths(1).ordinal - 1)
            }
            if many > 0, W.days(at(unit)) { return last(many) }
            if W.month(at(unit)) { return next > 0 ? month(thisMonth + 1, now) : rest ? month(thisMonth, start) : last(max(1, many) * 30) }
            if monthIn(i) >= 0, isWhole(at(i)) { return month(monthIn(i) + (monthIn(i) < thisMonth ? 12 : 0), start) }
            if W.weekend(at(unit)) {
                let saturday = next > 0 ? inNext(6) : weekdayOf(now) == 0 ? now - 1 : now + 6 - weekdayOf(now)
                return .init(end: end, from: saturday, to: saturday + 1)
            }
            guard W.week(at(unit)) else { return nil }
            if many > 1 { return last(many * 7) }
            // (with a day or two of it left, "the week" is the next one)
            if next > 0 || (monday + 7 - start <= 2 && !rest) { return .init(end: end, from: monday + 7, to: monday + 13) }
            return .init(end: end, from: start, to: monday + 6)
        }
        func isNextWeek(_ it: Named?) -> Bool { it?.from == monday + 7 && it?.to == monday + 13 }

        var days: Set<Int> = [], rest: [Int] = [], named: [Named] = [], each = false, daily = false, i = 0
        while i < said.count {
            // "3 a day", «в день по 3»; "every day"
            let aDay = ["a", "per", "в", "у"].contains(at(i)) && ["day", "день", "дзень"].contains(at(i + 1))
            let everyDay = W.daily(at(i)) || (W.each(at(i)) && W.days(at(i + 1)))
            if aDay || everyDay {
                each = true
                daily = daily || everyDay
                i += W.daily(at(i)) ? 1 : 2
                continue
            }
            if W.in(at(i)), monthIn(i + 1) < 0, !W.next(at(i + 1)), let far = stretchAt(i + (at(i + 1) == "a" ? 2 : 1)) {
                i = far.end
                continue
            }
            let day = dayAt(i)
            guard var it = day ?? stretchAt(i) else {
                rest.append(i)
                i += 1
                continue
            }
            let before = named.last, between = before.map { said[min($0.end, i)..<i] } ?? [], last = at(i - 1)
            if let weekday = it.weekday, W.each(last) || ["ам", "ям", "ах", "ях", "days", "ki"].contains(where: at(i).hasSuffix) {
                // "every Monday", "on Mondays"
                _ = weekday
                days.insert(it.from + 7)
                each = true
            } else if let weekday = it.weekday, isNextWeek(before) {
                // "next week, Friday"
                (it.from, it.to) = (inNext(weekday), inNext(weekday))
            } else if isNextWeek(it), let before, let weekday = before.weekday, between.allSatisfy({ W.small($0) }) {
                // "Friday next week"
                days.remove(before.from)
                (it.from, it.to) = (inNext(weekday), inNext(weekday))
                named.removeLast()
            } else if day != nil, let before, before.single, between.count == 1, W.to(last) || isDash(last), !said.contains(where: { W.standing($0) }) {
                // "Thursday to Saturday" (and not a task moved from the one to the other)
                if it.weekday != nil, it.to < before.from { it.to += 7 }
                it.from = min(before.from, it.to)
                named.removeLast()
                _ = rest.popLast()
            } else if day != nil, before == nil, W.until(last) {
                // "until Friday"
                it.from = min(start, it.to)
                _ = rest.popLast()
            }
            let from = max(now, it.from), to = min(it.to, now + far)
            if from <= to { days.formUnion(from...to) }
            named.append(it)
            i = it.end
        }
        let working = said.firstIndex { W.working($0) }
        if days.isEmpty, said.contains(where: { W.evening($0) }) { days.insert(now) }
        if days.isEmpty, daily || working != nil { days.formUnion(start..<start + 7) }
        if working != nil { days = days.filter { weekdayOf($0) % 6 != 0 } }
        return (days.sorted().map(DayKey.init(ordinal:)), rest, each || working.map { ["on", "по", "па"].contains(at($0 - 1)) } ?? false,
                named.contains(where: \.single) && !named.allSatisfy(\.single), DayKey(ordinal: start))
    }

    // MARK: Words

    private static let pattern = try! NSRegularExpression(
        pattern: #"\d{1,2}:\d{2}|\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?(?!\d)|\d+|\p{L}+|[–—-]"#)

    private static func tokens(_ text: String) -> [String] {
        let low = text.lowercased()
        return pattern.matches(in: low, range: NSRange(low.startIndex..., in: low)).compactMap { Range($0.range, in: low).map { String(low[$0]) } }
    }

    /// How many things are listed after a colon.
    private static func listed(_ text: String) -> Int {
        guard let colon = text.range(of: #":\s+(?=\S)"#, options: .regularExpression) else { return 0 }
        return text[colon.upperBound...].split { ",;\n".contains($0) }.count { !$0.allSatisfy(\.isWhitespace) }
    }

    private static func isDash(_ w: String) -> Bool { w == "-" || w == "–" || w == "—" }
    private static func isNumber(_ w: String) -> Bool { !w.isEmpty && w.allSatisfy { $0.isASCII && $0.isNumber } }
    /// The number a word says (0: none).
    private static func numberOf(_ w: String) -> Int { isNumber(w) ? Int(w) ?? .max : (W.numbers.firstIndex { $0(w) } ?? -1) + 1 }
    /// A month with no day by it is all of it, once its name is there in full. («Марта» is a name, and "may" a word.)
    private static func isWhole(_ w: String) -> Bool { (w.utf16.count > 4 && !w.hasPrefix("март")) || W.shortMonth(w) }

    /// Tells whether a word is one of these (parted by spaces). At a bar a word may break off, and at its end it may go on:
    /// "mon|day" is "mon", "monda" and "mondays", so that it stays the same day while it is typed; "задач|" is any of its
    /// forms.
    struct Words: Sendable {
        private let whole: Set<String>
        private let open: [(least: String, full: String)]

        init(_ lists: String...) {
            var whole: Set<String> = [], open: [(String, String)] = []
            for word in lists.joined(separator: " ").split(separator: " ") {
                guard let bar = word.firstIndex(of: "|") else {
                    whole.insert(String(word))
                    continue
                }
                let least = String(word[..<bar])
                open.append((least, least + word[word.index(after: bar)...]))
            }
            (self.whole, self.open) = (whole, open)
        }

        func callAsFunction(_ w: String) -> Bool {
            whole.contains(w) || open.contains { w.hasPrefix($0.full) || (w.hasPrefix($0.least) && $0.full.hasPrefix(w)) }
        }
    }

    private enum W {
        static let today = Words("today tonight сегодня сегодняшн| dziś dzisiaj dzisiejsz| сёння сённяшн|")
        static let afterTomorrow = Words("послезавтра pojutrze паслязаўтра")
        static let tomorrow = Words("tomorrow tmrw завтра завтрашн| послезавтра jutro jutrzejsz| pojutrze заўтра заўтрашн| паслязаўтра")
        /// The days of the week, Sunday first.
        static let weekdays = [
            Words("sun|day вс вск воск|ресен niedz|iel ndz нядз|ел нд"),
            Words("mon|day пн пнд пон|едельн pon|iedział pn панядз|ел"),
            Words("tue|sday вт|орн втр wt|or аўт|ор ат"),
            Words("wed|nesday ср|еда ср|еду ср|еды ср|еде срд śr|od сера|д"),
            Words("thu|rsday чт чтв четв|ерг czw|art чц чацв|ер чацв|яр"),
            Words("fri|day пт птн пятн|иц pt piąt|ek piąt|k пятн|іц"),
            Words("sat|urday сб сбт субб|от sob|ot sob|ót субо|т"),
        ]
        /// Of today, unless another day is named.
        static let evening = Words("evening вечер| wieczor| wieczór вечар|")
        static let months = [
            Words("jan|uar янв|ар stycz|eń stycz|ni sty студз|ен"),
            Words("feb|ruar фев|рал lut|y lut|ego лют|ы лют|аг"),
            Words("mar|ch мар|т mar|c marz|ec сак|авік"),
            Words("apr|il апр|ел kwi|ecień kwi|etni кра|савік"),
            Words("may май мая мае maj maja maju"),
            Words("jun|e июн| cze|rwiec cze|rwc чэр|вен"),
            Words("jul|y июл| lip|iec lip|c ліп|ен"),
            Words("aug|ust авг|уст sie|rpień sie|rpni жні|вень жні|ўн"),
            Words("sep|tember сен|тябр wrz|esień wrz|eśni вер|асень вер|асн"),
            Words("oct|ober окт|ябр paź|dziernik кас|трычнік"),
            Words("nov|ember ноя|бр lis|topad ліс|тапад"),
            Words("dec|ember дек|абр gru|dzień gru|dni сне|жань сне|жн"),
        ]
        static let shortMonth = Words("june july март май июнь июль маі люты luty maj")
        /// The months that come before their day ("December 25"): the English ones. («List 5 tasks» is no «5 listopada».)
        static let english = Words("jan|uary feb|ruary mar|ch apr|il may jun|e jul|y aug|ust sep|tember oct|ober nov|ember dec|ember")
        static let ordinal = Words("st nd rd th го е ое ого му га")

        static let week = Words("week weeks недел| тыдзень тыдн| tydzień tygod| wk")
        static let weekend = Words("weekend| выходн| уикенд| викенд| выхадн|")
        /// Only the days between two weekends.
        static let working = Words("weekdays workdays будни будням буднях будние рабочие робочыя рабочыя robocze powszednie будні")
        static let month = Words("month months месяц| miesiąc| місяц|")
        static let days = Words("day days день дня дней дни dzień dni dnia дзень дні дзён")
        static let next = Words("next следующ| след будущ| przyszł| następn| наступн| будуч|")
        static let this = Words("this rest end эт| остат| конца конец гэт| рэшт| канца канец tym ten tego reszt| końca koniec")
        static let daily = Words("daily ежедневно codziennie dziennie штодня")
        static let each = Words("each every per кажд| każd| кожн|")
        /// "In 3 days", «через неделю»: a day far off, and not the days until then.
        static let `in` = Words("in через праз za")
        /// What makes one stretch of two days ("Monday to Friday"), what makes one of the days until then, and where one begins.
        static let to = Words("to till until through по до do па да")
        static let until = Words("till until through по до do па да")
        static let from = Words("from с со из z ze od з са")

        static let numbers = [
            Words("one a один одну одна одно jeden jedno jedną адзін адну адна"),
            Words("two couple два две пару пара парочк| dwa dwie parę дзве"),
            Words("three few три несколько trzy kilka тры некалькі"),
            Words("four четыре cztery чатыры"),
            Words("five пять pięć пяць"),
            Words("six шесть sześć шэсць"),
            Words("seven семь siedem сем"),
            Words("eight восемь osiem восем"),
            Words("nine девять dziewięć дзевяць"),
            Words("ten десять десяток dziesięć дзесяць"),
        ]
        /// One of them, when no number is given; and any of them.
        static let task = Words("task todo задача задачу задачку дело пункт zadanie rzecz справу")
        static let tasks = Words("task| todo todos things items задач| дело дел дела штук| пункт| zada| rzecz| спраў справу справы")
        static let adding = Words("add добав| докин| закин| dodaj| dorzuć дадай|")
        static let more = Words("more extra another ещё еще плюс доп дополнительн| jeszcze dodatkow| kolejn| яшчэ дадатков|")
        /// A lot of it; and little of it.
        static let much = Words("more full fill busy lots many больше побольше много максимум заполн| забей загруз| загруж| полн| плотн| насыщенн| ещё еще",
                                "więcej dużo pełn| wypełni| zapełni| jeszcze больш болей шмат запоўн| поўн| яшчэ")
        static let light = Words("light lighter easy relaxed легк| лёгк| полегч| спокойн| lekk| lżej| spokojn| спакойн|")

        /// It asks for tasks, whatever they are about.
        static let planning = Words(
            "plan| fill schedule generate suggest план| сплан| заплан| распл| распиш| накид| накин| подкин| наброс| сгенер| придум| предлож|",
            "заполн| состав| разлож| zaplanuj| rozplanuj| rozpisz| rozłóż wygeneruj zaproponuj wymyśl ułóż wypełnij складзі|",
            "распішы накідай прыдумай згенеруй запоўні прапануй")
        /// It is about the tasks that are there, or about having none.
        static let standing = Words(
            "move shift postpone delete remove clear cancel drop less fewer without instead no not",
            "перенес| перенос| перекин| перекид| перемест| передвин| сдвин| отлож| удал| убер| убр| сотри отмен| освобо| очист| разгруз| меньше поменьше",
            "вместо без не нет никаких przenieś przesuń przełóż usuń skasuj odwołaj mniej zamiast bez nie",
            "перанясі| перанес| выдал| прыбяр| менш замест няма")
        /// It begins with a question.
        static let question = Words("what which how show что какие сколько покаж| co jakie ile pokaż што якія колькі пакажы")
        /// Small words, which say nothing of their own.
        static let small = Words(
            "a an the one ones of for on in at to and my me please just only some something s let hey give make day days it up with go coming",
            "i want need",
            "на в во и мне мой мою мои пожалуйста просто только день дня дни что то нибудь давай дай ну чуть немного слушай сделай ближайш|",
            "хочу нужно надо",
            "na w we i mi mój moje proszę tylko dzień dnia dni trochę coś daj zrób chcę najbliższ|",
            "у і мой маю калі ласка дзень дні што толькі крыху небудзь дай зрабі хачу трэба бліжэйш|")
        /// What only says which days, and how full they are to be.
        static let saying = [small, this, from, until, evening, working, days, adding, much, light, more, each]

        /// What a task or a day is asked for with ("5 for Friday"); and what a time begins with ("at 10.30", "until the holidays").
        static let `for` = Words("for на na")
        static let at = Words("at в во о w o а")
        static let untilWhen = Words("till until до do да")
    }
}
