import Foundation

/// The demo's agent: what `/api/agent` does on the server, worked out from the sample tasks without Claude. It plans days,
/// writes down what is named, makes a day lighter or frees it, brings back what was left open, takes a goal a step further, puts
/// its last plan right, answers about the tasks, remembers a rule, and asks when it can't tell what a day is for. Its answer
/// comes as the server's does, one thing at a time.
extension DemoBackend {
    /// The agent's own tokens for a day (`AGENT_TOKENS` on the server), and about what a wish takes.
    private static let agentDay = 60_000, agentNeed = 12_000, agentWish = 5_400

    func agentAbout(today: DayKey) async throws -> AgentAbout {
        try await roundTrip()
        let past = Dictionary(grouping: tasks.values.filter { $0.date < today && $0.date >= today.adding(days: -70) }, by: \.date).mapValues(\.count)
        func middle(_ list: [Int]) -> Double? { list.count < 3 ? nil : Double(list.sorted()[list.count / 2]) }
        return AgentAbout(ready: true, tasks: tasks.count, goals: openGoals.count, notes: agentNotes,
                          usual: (0..<7).map { day in middle(past.filter { $0.key.dayOfWeek == day }.map(\.value)) },
                          busy: past.isEmpty ? 0 : Double(past.values.sorted()[past.count * 4 / 5]), left: agentLeft, need: Self.agentNeed)
    }

    func agentRemember(_ notes: String) async throws -> String {
        try await roundTrip()
        agentNotes = notes
        return notes
    }

    func agentPlan(_ wish: AgentWish) async throws -> AsyncThrowingStream<AgentEvent, Error> {
        guard AIGate.isOpen else { throw AgentTrouble(.notConfigured) }
        do { try await roundTrip() } catch { throw AgentTrouble(.offline) }
        guard agentLeft >= Self.agentNeed else { throw AgentTrouble(.limit, left: agentLeft) }
        guard !agentSilent else { throw AgentTrouble(.failed, "demo") }
        var desk = Desk(wish: wish, tasks: tasks, goals: openGoals, notes: agentNotes)
        desk.answer()
        agentSpent += Self.agentWish
        if let notes = desk.events.compactMap({ if case .notes(let n) = $0 { n } else { nil } }).last { agentNotes = notes }
        let events = desk.events + [.done(left: agentLeft)], quick = latency < .milliseconds(100)
        return AsyncThrowingStream { continuation in
            let writing = Task {
                for (i, event) in events.enumerated() {
                    let pause: Double = switch event {
                    case .day: i == 0 ? 1.4 : 0.5
                    case .say: i == 0 ? 1.3 : 0.4
                    case .done: 0
                    default: i == 0 ? 1.4 : 0.34
                    }
                    try? await Task.sleep(for: quick ? .milliseconds(10) : .seconds(pause))
                    if Task.isCancelled { return }
                    continuation.yield(event)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in writing.cancel() }
        }
    }

    private var agentLeft: Int { max(0, Self.agentDay - agentSpent) }

    /// `-aiLeft` (tests, screenshots): the day's tokens are nearly used up, the agent's own along with them.
    func setSilent() { agentSilent = true }

    func setTokensLeft(_ left: Int) {
        tokensUsed = max(0, tokenLimit - left)
        agentSpent = max(0, Self.agentDay - left)
    }

    /// What it goes by for one wish, and what it decides.
    private struct Desk {
        let wish: AgentWish
        var tasks: [String: TaskItem]
        let goals: [Goal]
        let notes: String
        private(set) var events: [AgentEvent] = []

        init(wish: AgentWish, tasks: [String: TaskItem], goals: [Goal], notes: String) {
            (self.wish, self.tasks, self.goals, self.notes) = (wish, tasks, goals, notes)
            // (What it has offered counts as if it were there.)
            for one in wish.open { self.tasks[one.id] = one.goes ? nil : one.after }
        }

        private var today: DayKey { wish.today }
        private func open(_ day: DayKey) -> [TaskItem] {
            tasks.values.filter { $0.date == day && !$0.done }.sorted { TaskSorting.place(of: $0) < TaskSorting.place(of: $1) }
        }
        private func name(_ day: DayKey) -> String { Dates.relative(day, today: today) ?? Dates.dayName(day) }

        /// Said to what is only offered yet, the answer is all of that, put right, as Claude is asked for it.
        mutating func answer() {
            decide()
            guard wish.anew, events.contains(where: { if case .move = $0 { true } else if case .remove = $0 { true } else if case .add = $0 { true } else { false } }) else { return }
            let gone = Set(events.compactMap { if case .remove(let task) = $0 { task.id } else { nil } })
            let more = events.filter { if case .add = $0 { true } else { false } }, said = events.filter { if case .say = $0 { true } else { false } }
            let left = wish.open.filter { !gone.contains($0.id) }.map { one -> AgentEvent in
                let day = tasks[one.id]?.date ?? one.day
                return one.task.map { .move($0, to: day) } ?? .add(.init(title: one.title, date: day, size: one.size, goalId: one.goalId), stepId: one.stepId)
            }
            events = left + more + said
        }

        private mutating func decide() {
            let text = wish.words.lowercased().replacingOccurrences(of: "’", with: "'")
            func has(_ any: String...) -> Bool { any.contains { text.contains($0) } }
            func starts(_ any: String...) -> Bool { any.contains { text.hasPrefix($0) } }
            let last = wish.before.last, late = (Int(wish.time.prefix(2)) ?? 0) >= AgentLimits.evening
            // (Its last plan, as it stands.)
            let own = wish.open.isEmpty ? wish.before.reversed().flatMap(\.added).filter { tasks[$0]?.done == false } : wish.open.map(\.id)
            let on = own.first.flatMap { tasks[$0]?.date }
            let mine = own.filter { tasks[$0]?.date == on }
            let planned = Set(mine.compactMap { tasks[$0]?.date }).sorted()
            let read = AgentReading.read(wish.words, .init(today: today, weekStart: wish.weekStart, late: late, last: planned))
            let goal = goals.first { goal in Self.keys(goal).contains { text.contains($0) } }
            let ruled = starts("remember", "never", "always", "no calls", "запомни", "никогда", "всегда", "zapamiętaj", "nigdy", "zawsze", "запомні")

            if starts(AgentTopic.wish([]).lowercased()) { return week(text) }
            if text == tr("Look at everything I do and at my goals. What matters most to change now? Put it on the next days.").lowercased() { return missing() }
            if starts("forget", "забудь", "zapomnij", "забудз") { return remember("") }
            if ruled { return remember(notes.isEmpty ? Self.rule(wish.words) : notes + " " + Self.rule(wish.words)) }
            if let fill = wish.fill { return plan([fill.day: fill.more], Self.ideas) }
            if text.hasSuffix("?") || starts("what", "when", "how ", "which", "do i", "am i", "что ", "когда", "сколько", "какие") {
                return tell(goal, read.days)
            }
            if last?.said.contains("?") == true, let purpose = Self.purposes.first(where: { $0.keys.contains { text.contains($0) } }) {
                let days = AgentReading.read(last!.words, .init(today: today, weekStart: wish.weekStart, late: late)).days
                return plan(Dictionary(uniqueKeysWithValues: days.map { ($0, min(3, purpose.most)) }), purpose.ideas)
            }
            if !mine.isEmpty, let to = read.days.first, has("instead", "вместо", "лучше", "lepiej", "лепш") { return shift(mine, to: to) }
            if !mine.isEmpty, read.days.isEmpty, has("lighter", "less", "fewer", "легче", "меньше", "lżej", "лягчэй") { return less(mine) }
            if has("left open", "bring back", "what's left", "overdue", "верни", "осталось", "zostało", "засталося") { return bringBack() }
            if has("free", "clear", "освобод", "свободн", "bez zadań", "вызвал") { return lighten(read.days.first ?? today, all: true) }
            if has("lighter", "lighten", "разгруз", "легче", "lżejszy", "mniej zadań", "палегч", "менш задач", "меньше задач") { return lighten(read.days.first ?? today, all: false) }
            if let goal, has("step", "шаг", "krok", "крок") || read.days.isEmpty { return step(goal) }
            if has("move ", "shift ", "перенес"), let to = read.days.last, let one = tasks.values.first(where: { !$0.done && $0.date != to && text.contains($0.title.lowercased()) }) {
                events.append(.day(to, count: 1))
                move([one], to: [to])
                return events.append(.say(Self.say("“\(one.title)” on its new day.", "«\(one.title)»: новый день, \(soon(to)).", "„\(one.title)”: nowy dzień, \(soon(to)).")))
            }
            let named = named(wish.words, else: read.days.first ?? today)
            if !named.isEmpty, !has("plan", "fill", "заплан", "спланир", "заполн", "план ", "zaplanuj", "спланава") { return note(named) }
            let days = read.days.isEmpty ? [today.adding(days: 1)] : read.days
            if days.count == 2, days.allSatisfy(\.isWeekend), read.ask == .plan {
                return events.append(.say(Self.say("What is the weekend for: work, home or some rest?", "Для чего эти выходные: работа, дом или отдых?", "Na co ten weekend: praca, dom czy odpoczynek?")))
            }
            let easy = read.ask == .light
            plan(Dictionary(uniqueKeysWithValues: days.map { day in
                let have = tasks.values.count { $0.date == day }
                if case .number(let n)? = read.ask { return (day, n) }
                return (day, easy ? 2 : read.ask == .more ? 4 : max(1, min(3, 6 - have)))
            }), easy ? Self.ideas.filter { $0.size == .s } : Self.ideas)
        }

        // MARK: Writing

        /// What they don't see for themselves.
        private mutating func missing() {
            let goal = goals.first { DemoWords.english($0.title) == "Portfolio site" }
            for (n, idea) in [Idea(title: "Write the first paragraph of the About page", goal: "Portfolio", size: .s, said: ""), Idea(title: "Ask Dana to look at the two case studies", goal: "Portfolio", size: .xs, said: ""),
                              Idea(title: "Pick the photo for the About page", goal: "Portfolio", size: .s, said: "")].enumerated() where goal != nil {
                events.append(.day(today.adding(days: n + 1), count: 1))
                add(idea, today.adding(days: n + 1))
            }
            events.append(.say(Self.say("The portfolio matters most: only the About page holds it back, and it has moved twice.", "Важнее всего портфолио: его держит одна страница «О нас», и она уже дважды переезжала.",
                                        "Najważniejsze jest portfolio: wstrzymuje je tylko strona „O nas”, przełożona już dwa razy.")))
        }

        /// The first week of someone new, from what they tapped.
        private mutating func week(_ text: String) {
            let topics = AgentTopic.all.filter { text.contains($0.says) } + goals.map { AgentTopic.step(towards: $0.title) }.filter { text.contains($0.says.lowercased()) }
            let all = topics.flatMap { topic in topic.days(from: today).map { ($0, topic) } }.sorted { $0.0 < $1.0 }
            guard let first = all.first else { return events.append(.say(Self.say("What should it be: sport, family, home or some rest?", "Что это будет: спорт, семья, дом или отдых?", "Co to ma być: sport, rodzina, dom czy odpoczynek?"))) }
            for day in Set(all.map(\.0)).sorted() {
                let here = all.filter { $0.0 == day }
                events.append(.day(day, count: here.count))
                for (_, topic) in here { add(Idea(title: topic.title, goal: nil, size: topic.size, said: ""), day) }
            }
            let one = Set(all.map(\.0)).count == all.count
            events.append(.say(Self.say("It starts \(first.0 == today.adding(days: 1) ? "tomorrow" : "on \(name(first.0))"), \(one ? "one thing" : "one or two things") a day.",
                                        "Начало: \(soon(first.0)), \(one ? "по одному делу" : "по одному-два дела") в день.", "Start: \(soon(first.0)), \(one ? "jedna rzecz" : "jedna lub dwie rzeczy") dziennie.")))
        }

        private mutating func plan(_ asked: [DayKey: Int], _ all: [Idea]) {
            // (Someone without goals gets what is good for anyone.)
            let pool = goals.isEmpty ? all.filter { $0.goal == nil } + Self.plain.filter { idea in !all.contains { $0.title == idea.title } } : all
            let there = Set(tasks.values.filter { !$0.done }.map(\.title)), new = pool.filter { !there.contains(DemoWords.here($0.title)) }
            var share = asked, ideas = new.makeIterator(), told: [String] = []
            while share.values.reduce(0, +) > new.count, let day = share.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key { share[day]! -= 1 }
            for day in share.keys.sorted() where share[day]! > 0 {
                events.append(.day(day, count: share[day]!))
                for _ in 0..<share[day]! {
                    guard let idea = ideas.next() else { break }
                    add(idea, day)
                    told.append(idea.said)
                }
            }
            guard !told.isEmpty else { return events.append(.say(Self.say("There is nothing new to put there.", "Нового добавить нечего.", "Nie ma nic nowego do dodania."))) }
            let days = share.keys.sorted()
            let one = days.count == 1, free = days.allSatisfy(\.isWeekend), list = Self.list(told)
            events.append(.say(Self.say("\(one ? name(days[0]) + " has" : free ? "The weekend has" : "The days have") \(list).",
                                        "\(one ? name(days[0]) : free ? "На выходных" : "На эти дни"): \(list).", "\(one ? name(days[0]) : free ? "Na weekend" : "Na te dni"): \(list).")))
        }

        private mutating func add(_ idea: Idea, _ day: DayKey) {
            let goal = idea.goal.flatMap { name in goals.first { DemoWords.english($0.title).localizedCaseInsensitiveContains(name) } }
            events.append(.add(.init(title: DemoWords.here(idea.title), date: day, size: idea.size, goalId: goal?.id), stepId: nil))
        }

        /// The tasks named in the words, each with its own day: "a walk on Monday, gym on Friday".
        private func named(_ words: String, else day: DayKey) -> [(title: String, day: DayKey)] {
            let parts = words.replacingOccurrences(of: "(?i),? (and|и|i|і) |[,;\\n]+", with: "\u{1}", options: .regularExpression).split(separator: "\u{1}").map(String.init)
            var out: [(title: String, day: DayKey?)] = parts.flatMap { part in
                let own = AgentReading.names(part, .init(today: today, weekStart: wish.weekStart)) ? AgentReading.read(part, .init(today: today, weekStart: wish.weekStart)).days.first : nil
                return Self.titles(part).map { ($0, own) }
            }
            // ("A walk and the gym on Friday": the day goes for both.)
            for i in out.indices.reversed() where out[i].day == nil { out[i].day = out.dropFirst(i + 1).first?.day }
            for i in out.indices where out[i].day == nil { out[i].day = i > 0 ? out[i - 1].day : day }
            return out.map { ($0.title, $0.day ?? day) }
        }

        private mutating func note(_ named: [(title: String, day: DayKey)]) {
            let days = Set(named.map(\.day)).sorted()
            for day in days {
                let here = named.filter { $0.day == day }
                events.append(.day(day, count: here.count))
                for (title, _) in here { add(Idea(title: title, goal: nil, size: DemoBackend.sizeOf(title) ?? .m, said: ""), day) }
            }
            guard days.count == 1, let day = days.first else { return events.append(.say(Self.say("Each on its own day.", "Каждое дело в своём дне.", "Każda rzecz w swoim dniu."))) }
            guard !open(day).isEmpty else { return events.append(.say(Self.say("Nothing else is on that day.", "Больше в этот день ничего нет.", "Nic więcej tego dnia nie ma."))) }
            events.append(.say(Self.say("Next to \(Self.count(open(day).count)) that \(open(day).count == 1 ? "was" : "were") there.", "Там уже было: \(Self.count(open(day).count)).", "Tam już było: \(Self.count(open(day).count)).")))
        }

        private mutating func step(_ goal: Goal) {
            guard let day = quiet(1, but: nil).first else { return }
            let there = Set(tasks.values.filter { !$0.done }.map(\.title))
            let about = DemoWords.english(goal.title)
            let idea = Self.ideas.first { idea in idea.goal.map(about.localizedCaseInsensitiveContains) == true && !there.contains(DemoWords.here(idea.title)) }
                ?? Idea(title: AgentTopic.step(towards: goal.title).title, goal: about, size: .m, said: "")
            events.append(.day(day, count: 1))
            add(idea, day)
            events.append(.say(Self.say("Of the days ahead, \(day == today.adding(days: 1) ? "tomorrow" : name(day)) has the least on it.", "Самый свободный из ближайших дней: \(soon(day)).", "Najluźniejszy z najbliższych dni: \(soon(day)).")))
        }

        // MARK: Moving

        /// The days ahead with the least on them, the nearest first, and one task more on each that is taken.
        private func quiet(_ count: Int, but day: DayKey?) -> [DayKey] {
            let ahead = (1...6).map { today.adding(days: $0) }.filter { $0 != day }
            var load = Dictionary(uniqueKeysWithValues: ahead.map { ($0, open($0).count) })
            return (0..<count).compactMap { _ in
                guard let next = ahead.min(by: { (load[$0]!, $0) < (load[$1]!, $1) }) else { return nil }
                load[next]! += 1
                return next
            }
        }

        private mutating func move(_ going: [TaskItem], to days: [DayKey]) {
            for (task, day) in zip(going, days) {
                events.append(.move(task, to: day))
                tasks[task.id]?.date = day
            }
        }

        private mutating func lighten(_ day: DayKey, all: Bool) {
            // (What is under way, and what takes a minute, stays the longest.)
            let there = open(day).sorted { ($0.parts == nil ? 1 : 0, $0.size?.rawValue ?? 0) > ($1.parts == nil ? 1 : 0, $1.size?.rawValue ?? 0) }
            let going = Array(there.prefix(all ? there.count : max(1, there.count / 2)))
            guard !going.isEmpty else { return events.append(.say(Self.say("\(name(day)) is free already.", "\(name(day)): уже свободно.", "\(name(day)): już wolne."))) }
            move(going, to: quiet(going.count, but: day))
            let stay = open(day).map(\.title)
            events.append(.say(stay.isEmpty ? Self.say("\(Self.count(going.count)) for the quieter days.", "На спокойные дни: \(Self.count(going.count)).", "Na spokojniejsze dni: \(Self.count(going.count)).")
                                    : Self.say("Still there: \(Self.list(stay)).", "Осталось: \(Self.list(stay)).", "Zostało: \(Self.list(stay)).")))
        }

        private mutating func bringBack() {
            // (Never the same thing twice.)
            var titles: Set<String> = []
            let left = tasks.values.filter { !$0.done && $0.date < today }.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
            let going = Array(left.filter { titles.insert($0.title).inserted }.prefix(4)), older = left.count - going.count
            guard !going.isEmpty else { return events.append(.say(Self.say("Nothing is left open on the earlier days.", "На прошлых днях ничего не осталось.", "Z poprzednich dni nic nie zostało."))) }
            move(going, to: quiet(going.count, but: nil))
            events.append(.say(older > 0 ? Self.say("On your quieter days. \(older) older can wait.", "На ваши спокойные дни. Остальное (\(older)) может подождать.", "Na twoje spokojniejsze dni. Reszta (\(older)) może poczekać.")
                                    : Self.say("On your quieter days, one or two a day.", "На ваши спокойные дни, по одному-два дела.", "Na twoje spokojniejsze dni, po jednej lub dwie rzeczy.")))
        }

        private mutating func less(_ mine: [String]) {
            for id in mine.suffix(max(1, mine.count / 2)).reversed() { tasks[id].map { events.append(.remove($0)) } }
            events.append(.say(Self.say("Just what can’t wait.", "Только то, что не может ждать.", "Tylko to, co nie może czekać.")))
        }

        private mutating func shift(_ mine: [String], to day: DayKey) {
            events.append(.day(day, count: mine.count))
            move(mine.compactMap { tasks[$0] }, to: Array(repeating: day, count: mine.count))
            events.append(.say(Self.say("The same plan, on another day.", "Тот же план, только день другой.", "Ten sam plan, tylko innego dnia.")))
        }

        // MARK: Talking

        private mutating func remember(_ text: String) {
            events += [.notes(text), .say(text.isEmpty ? Self.say("Plans no longer go by it.", "Планы больше на это не опираются.", "Plany już się tym nie kierują.")
                                                       : Self.say("Every plan keeps to it from now on.", "Теперь это учитывается в каждом плане.", "Od teraz każdy plan to uwzględnia."))]
        }

        private mutating func tell(_ goal: Goal?, _ days: [DayKey]) {
            if let goal {
                let steps = tasks.values.filter { $0.goalId == goal.id }, done = steps.count { $0.done && $0.date > today.adding(days: -84) }
                let left = goal.due.map { "\($0.days(since: today)) days to go, " } ?? ""
                let more = steps.contains { !$0.done && $0.date >= today }, days = goal.due.map { $0.days(since: today) }
                events.append(.say(Self.say("\(left)\(done) \(done == 1 ? "step" : "steps") done in 12 weeks\(more ? "." : ", none ahead yet.")",
                                            "\(days.map { "Осталось дней: \($0). " } ?? "")За 12 недель сделано шагов: \(done).", "\(days.map { "Zostało dni: \($0). " } ?? "")Kroków zrobionych w 12 tygodni: \(done).")))
            } else if days.count == 1 {
                let there = open(days[0])
                events.append(.say(there.isEmpty ? Self.say("\(name(days[0])) is free.", "\(name(days[0])): свободно.", "\(name(days[0])): wolne.")
                                    : Self.say("\(name(days[0])) has \(Self.count(there.count)).", "\(name(days[0])): \(Self.count(there.count)).", "\(name(days[0])): \(Self.count(there.count)).")))
            } else {
                let ahead = (0..<7).map { today.adding(days: $0) }, most = ahead.max { open($0).count < open($1).count } ?? today
                let all = Self.count(ahead.reduce(0) { $0 + open($1).count })
                events.append(.say(Self.say("\(all) in the next 7 days, the most of them \(most == today ? "today" : "on \(Dates.dayName(most))").",
                                            "За 7 дней: \(all). Больше всего: \(soon(most)).", "W 7 dni: \(all). Najwięcej: \(soon(most)).")))
            }
        }

        // MARK: Words

        /// (Claude answers in the language it was asked in; here it is the one on screen.)
        private static func say(_ english: String, _ russian: String, _ polish: String) -> String {
            switch Language.shared.current {
            case .en, .be: english
            case .ru: russian
            case .pl: polish
            }
        }
        /// "tomorrow", "Thursday", inside a sentence.
        private func soon(_ day: DayKey) -> String { Dates.midSentence(name(day)) }
        private static func count(_ n: Int) -> String { trn(n, "{n} task", "{n} tasks") }
        private static func list(_ all: [String]) -> String {
            let all = all.map(DemoWords.here), and = say("and", "и", "i")
            return all.count < 3 ? all.joined(separator: " \(and) ") : all.count == 3 ? "\(all[0]), \(all[1]) \(and) \(all[2])"
                : say("\(all[0]), \(all[1]) and \(all.count - 2) more", "\(all[0]), \(all[1]) и ещё \(all.count - 2)", "\(all[0]), \(all[1]) i jeszcze \(all.count - 2)")
        }

        /// "Remember that I never call before ten" → "I never call before ten."
        private static func rule(_ words: String) -> String {
            let bare = words.replacingOccurrences(of: "(?i)^(please )?(remember|запомни|запомните|zapamiętaj|запомніце)[:,]? ?(that |to |что |że |што )?", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return bare.prefix(1).uppercased() + bare.dropFirst() + (bare.hasSuffix(".") ? "" : ".")
        }

        /// The words a goal is known by.
        private static func keys(_ goal: Goal) -> [String] {
            let title = goal.title.lowercased()
            if title.contains("marathon") || title.contains("марафон") || title.contains("półmaraton") { return ["marathon", "марафон", "maraton"] }
            let common: Set<String> = ["speak", "learn", "write", "every", "month", "year", "without"]
            return [title] + title.split { !$0.isLetter }.map(String.init).filter { $0.count > 4 && !common.contains($0) }
        }

        /// The tasks named in the words, without the days in them; none when they are only a wish for a plan.
        private static func titles(_ words: String) -> [String] {
            let day = "(today|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|the weekend|next week|сегодня|завтра|в понедельник|во вторник|в среду|в четверг|в пятницу|в субботу|в воскресенье|понедельник|вторник|среда|среду|четверг|пятница|пятницу|суббота|субботу|воскресенье|dziś|jutro|poniedziałek|wtorek|środa|środę|czwartek|piątek|sobota|sobotę|niedziela|niedzielę|сёння|заўтра|панядзелак|аўторак|серада|сераду|чацвер|пятніца|пятніцу|субота|суботу|нядзеля|нядзелю)"
            let bare = words.replacingOccurrences(of: "(?i)\\b(on |for |by |на |w |we |na |у |ў )?\(day)\\b", with: "", options: .regularExpression)
            let plain: Set<String> = ["plan", "fill", "my", "the", "a", "an", "for", "me", "please", "light", "calm", "easy", "day", "days", "week", "weekend", "next", "this", "it",
                                      "rest", "of", "one", "two", "three", "four", "five", "tasks", "task", "thing", "things", "something", "some", "few", "couple", "more", "with", "and",
                                      "спланируй", "запланируй", "заполни", "план", "на", "неделю", "мне", "день", "выходные", "легкие", "лёгкие", "легкий", "лёгкий", "спокойный", "ещё", "еще", "одну", "одна", "две", "задачу", "задачи",
                                      "zaplanuj", "mój", "moj", "dzień", "tydzień", "jeszcze", "jedno", "jedną", "zadanie", "na", "w", "lekki", "спланаваць", "яшчэ", "адну", "задачу"]
            let left = bare.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { !plain.contains(String($0)) && Int($0) == nil }
            guard !left.isEmpty else { return [] }
            return bare.replacingOccurrences(of: "(?i),? (and|и) |[,;\\n]+", with: "\u{1}", options: .regularExpression)
                .split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }.filter { !$0.isEmpty }
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        }

        struct Idea {
            let title: String
            let goal: String?
            let size: TaskSize
            let said: String
        }

        private static let plain = [
            Idea(title: "30-minute walk", goal: nil, size: .m, said: "a walk"),
            Idea(title: "Read 20 pages", goal: nil, size: .s, said: "twenty pages"),
            Idea(title: "Call an old friend", goal: nil, size: .s, said: "a call to a friend"),
            Idea(title: "Cook something new", goal: nil, size: .m, said: "something new to cook"),
            Idea(title: "Stretch for 15 minutes", goal: nil, size: .s, said: "some stretching"),
            Idea(title: "Tidy one drawer", goal: nil, size: .xs, said: "one drawer"),
        ]

        private static let ideas = [
            Idea(title: "Outline the second case study", goal: "Portfolio", size: .m, said: "the case study"),
            Idea(title: "Easy 5 km in the park", goal: "marathon", size: .m, said: "an easy run"),
            Idea(title: "20 words for the market", goal: "Polish", size: .s, said: "a few words for the market"),
            Idea(title: "Pick three photos for the home page", goal: "Portfolio", size: .s, said: "three photos"),
            Idea(title: "Set up a monthly transfer", goal: "Japan", size: .s, said: "the transfer"),
            Idea(title: "Portrait 10: Grandpa", goal: "portrait", size: .m, said: "a portrait"),
            Idea(title: "Stretch for 15 minutes", goal: "marathon", size: .s, said: "some stretching"),
            Idea(title: "Ask for the price in Polish", goal: "Polish", size: .s, said: "a word with the baker"),
            Idea(title: "Compare flights to Tokyo", goal: "Japan", size: .m, said: "the flights"),
            Idea(title: "Write to two studios", goal: "Portfolio", size: .m, said: "two letters"),
            Idea(title: "Long run, 14 km", goal: "marathon", size: .l, said: "the long run"),
            Idea(title: "A page of ink studies", goal: "portrait", size: .m, said: "a page of ink"),
            Idea(title: "Grocery run", goal: nil, size: .s, said: "the groceries"),
            Idea(title: "Read 20 pages", goal: nil, size: .s, said: "twenty pages"),
        ]

        /// What a day can be for, when it asks, and the most a day of it holds.
        private static let purposes: [(keys: [String], most: Int, ideas: [Idea])] = [
            (["work", "работ", "prac"], 3, [
                Idea(title: "Outline the second case study", goal: "Portfolio", size: .m, said: "the case study"),
                Idea(title: "Pick three photos for the home page", goal: "Portfolio", size: .s, said: "three photos"),
                Idea(title: "Write to two studios", goal: "Portfolio", size: .m, said: "two letters"),
                Idea(title: "Update the budget sheet", goal: "Japan", size: .s, said: "the budget"),
                Idea(title: "Tidy the inbox", goal: nil, size: .s, said: "the inbox"),
                Idea(title: "Back up the laptop", goal: nil, size: .s, said: "a backup"),
            ]),
            (["home", "дом", "dom"], 3, [
                Idea(title: "Grocery run", goal: nil, size: .s, said: "the groceries"),
                Idea(title: "Clean the kitchen", goal: nil, size: .m, said: "the kitchen"),
                Idea(title: "Laundry", goal: nil, size: .s, said: "the laundry"),
                Idea(title: "Water the plants", goal: nil, size: .xs, said: "the plants"),
                Idea(title: "Pay the rent", goal: nil, size: .xs, said: "the rent"),
                Idea(title: "Cook for the week", goal: nil, size: .m, said: "cooking for the week"),
            ]),
            (["rest", "отдых", "отдох", "odpocz", "адпач"], 2, [
                Idea(title: "Long walk by the river", goal: nil, size: .m, said: "a long walk"),
                Idea(title: "Portrait 10: Grandpa", goal: "portrait", size: .m, said: "a portrait"),
                Idea(title: "Stretch for 15 minutes", goal: "marathon", size: .s, said: "some stretching"),
                Idea(title: "Breakfast with Dana", goal: nil, size: .m, said: "breakfast with Dana"),
                Idea(title: "A film in the evening", goal: nil, size: .m, said: "a film"),
                Idea(title: "Nothing before noon", goal: nil, size: .s, said: "a slow morning"),
            ]),
        ]
    }
}
