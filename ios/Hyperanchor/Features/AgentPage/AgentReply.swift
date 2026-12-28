import Foundation

/// What the agent's page says to the last wish: in a few words what it offers, or, once that is added, what was done (made here, from the
/// offers and the steps), the agent's own sentence under it, and what can be said next.
struct AgentReply: Equatable {
    enum Kind { case planned, moved, told, asks, noted, stuck }

    /// Something to say next: on a card or a capsule, and as it goes to the agent.
    struct Next: Hashable {
        var word: String
        var words: String
        /// The last wish once more, and no new one.
        var again = false
        /// The same as the phone can do it by itself, for when Claude doesn't answer.
        var own: OwnPlan.Ask?
        /// It asks for more than a plan (`Planner.Ask.deep`).
        var deep = false

        init(_ word: String, _ words: String? = nil, again: Bool = false, own: OwnPlan.Ask? = nil, deep: Bool = false) {
            (self.word, self.words, self.again, self.own, self.deep) = (word, words ?? word, again, own, deep)
        }
    }

    var kind: Kind
    var title: String
    var note = ""
    var next: [Next] = []
    /// The one day its title speaks of, where it offers something for one.
    var day: DayKey?

    // MARK: Of a wish answered

    @MainActor
    init?(_ run: Planner.Run?, offers: [AgentOffer] = [], trouble: Planner.Trouble?, stopped: Bool, before: [Planner.Run], store: TaskStore, today: DayKey) {
        if let trouble, !trouble.halfway {
            self = Self.trouble(trouble.failure)
            // (What was offered before it still stands there, to be decided on.)
            guard offers.isEmpty else {
                if trouble.failure != .limit { note = "" }
                return
            }
            // (What was tapped is sent once more with a tap; what was written is back in the line.)
            if trouble.failure != .limit, trouble.failure != .refused { next = [Next(tr("Try again"), again: true)] }
            return
        }
        guard let run else { return nil }
        if run.aside == true || (run.steps.isEmpty && offers.isEmpty) {
            let choices = Self.choices(run.said), (first, rest) = Self.parted(run.said)
            // (What there is to choose from stands on the cards.)
            let title = choices.isEmpty ? first.hasSuffix(".") && !first.hasSuffix("..") ? String(first.dropLast()) : first : (run.said.range(of: ": ", options: .backwards).map { run.said[..<$0.lowerBound] + "?" }).map(String.init) ?? first
            self.init(kind: run.said.hasSuffix("?") ? .asks : .told, title: title, note: choices.isEmpty ? rest : "", next: offers.isEmpty ? choices.map { Next($0) } : [])
            return
        }
        guard offers.isEmpty else {
            self = Self.offering(run, offers, before: before, store, today)
            // (What it sees is said large; the plan under it speaks for itself.)
            if run.deep == true, !run.said.isEmpty, run.partly != true { (title, note, day) = (run.said, "", nil) }
            if stopped || trouble != nil {
                (title, next, day) = (trouble.map { Self.trouble($0.failure).title } ?? tr("Stopped halfway."), [], nil)
                (kind, note) = (trouble == nil ? kind : .stuck, tr("This is as far as it got."))
            }
            return
        }
        let (kind, title) = Self.outcome(run, before: before, store: store, today: today)
        // (It put there what there was, and asks for the rest. With some of what it offered left out its sentence no longer holds.)
        self.init(kind: kind, title: title, note: run.partly == true ? "" : Self.about(run.said, title, kind), next: run.said.hasSuffix("?") ? Self.choices(run.said).map { Next($0) } : [])
    }

    init(kind: Kind, title: String, note: String = "", next: [Next] = []) { (self.kind, self.title, self.note, self.next) = (kind, title, note, next) }

    /// What stands there to be added, or not: it is named by what it is, for nothing has been done yet. "A plan for tomorrow", "A lighter
    /// today", "4 tasks to bring back".
    @MainActor
    private static func offering(_ run: Planner.Run, _ offers: [AgentOffer], before: [Planner.Run], _ store: TaskStore, _ today: DayKey) -> AgentReply {
        let new = offers.filter { $0.kind == .new }, moved = offers.filter { $0.kind == .move }, goes = offers.filter { $0.kind == .remove }
        func reply(_ kind: Kind, _ title: String, _ day: DayKey? = nil) -> AgentReply {
            var reply = AgentReply(kind: kind, title: title, note: run.partly == true ? "" : about(run.said, title, kind))
            reply.day = day
            // (Asking for the rest, it has the answers ready.)
            // (Else the two answers stand alone; anything besides them is written.)
            if run.said.hasSuffix("?") { reply.next = choices(run.said).map { Next($0) } }
            return reply
        }
        if !new.isEmpty {
            let days = Set((new + moved).map(\.day)).sorted()
            guard days.count == 1 else { return reply(.planned, plan(days, today)) }
            let one = new.count == 1 && moved.isEmpty
            return reply(.planned, one ? Self.one(days[0], more: store.tasks(on: days[0]).contains { !$0.done }, today) : plan(days, today), days[0])
        }
        // (The plan just before, put on other days.)
        let own = Set(before.flatMap { $0.told().added }), to = Set(moved.map(\.day)).sorted()
        if !moved.isEmpty, moved.count == offers.count, moved.allSatisfy({ own.contains($0.id) }) { return reply(.planned, plan(to, today), to.count == 1 ? to[0] : nil) }
        let from = Set(moved.map(\.task!.date) + goes.map(\.day))
        if !moved.isEmpty, from.allSatisfy({ $0 < today }) { return reply(.moved, trn(moved.count, "{n} task to bring back", "{n} tasks to bring back")) }
        if from.count == 1, let day = from.first {
            let going = Set((moved + goes).map(\.id)), near = Dates.relative(day, today: today)
            if !store.tasks(on: day).contains(where: { !$0.done && !going.contains($0.id) }) { return reply(.moved, tr("A free {day}", ["day": nameTo(day, today, inside: true)])) }
            // (Shorter where the day is near: «Сегодня полегче», but «На пятницу полегче».)
            return reply(.moved, near.map { tr("A lighter {day}|near", ["day": Language.shared.current == .en ? $0.lowercased() : $0]) } ?? tr("A lighter {day}", ["day": nameTo(day, today, inside: true)]))
        }
        return reply(.moved, !moved.isEmpty ? trn(offers.count, "{n} task to move", "{n} tasks to move")
            : goes.count == offers.count ? trn(goes.count, "{n} task to take off", "{n} tasks to take off") : trn(offers.count, "{n} task to change", "{n} tasks to change"))
    }

    private static func plan(_ days: [DayKey], _ today: DayKey) -> String {
        if days.count == 1 { return tr("A plan for {day}", ["day": nameTo(days[0], today, inside: true)]) }
        if days.count == 2 {
            return days.allSatisfy(\.isWeekend) ? tr("A plan for the weekend")
                : tr("A plan for {day} and {other}", ["day": nameTo(days[0], today, inside: true), "other": nameTo(days[1], today, inside: true)])
        }
        return areWeek(days) ? tr("A plan for the week") : trn(days.count, "A plan for {n} day", "A plan for {n} days")
    }

    /// What becomes of what is chosen, on the button: "Add 3".
    static func word(_ offers: [AgentOffer], today: DayKey) -> String {
        let on = offers.filter(\.on), all = on.isEmpty ? offers : on, n = on.count
        if all.allSatisfy({ $0.kind == .move }) { return n > 1 ? tr("Move {n}", ["n": num(n)]) : tr("Move|offers") }
        if all.allSatisfy({ $0.comes(today) }) { return n > 1 ? tr("Add {n}", ["n": num(n)]) : tr("Add") }
        if all.allSatisfy({ $0.kind == .remove }) { return n > 1 ? tr("Take off {n}", ["n": num(n)]) : tr("Take off") }
        return n > 1 ? tr("Apply {n}", ["n": num(n)]) : tr("Apply")
    }

    /// "Tomorrow is planned", "Today is lighter", "4 tasks are back": what was done.
    @MainActor
    private static func outcome(_ run: Planner.Run, before: [Planner.Run], store: TaskStore, today: DayKey) -> (Kind, String) {
        var added: [DayKey] = [], moved: [(id: String, from: DayKey, to: DayKey)] = [], gone: [DayKey] = [], taken: [String] = [], changed: Set<String> = [], notes: String?
        for step in run.steps {
            switch step {
            case .added(_, _, let day, _, _): added.append(day)
            case .moved(let id, let from, let to): moved.append((id, from, to))
            case .renamed(let id, _, _), .sized(let id, _, _, _): changed.insert(id)
            case .removed(let task):
                gone.append(task.date)
                taken.append(task.id)
            case .remembered(_, let now): notes = now
            }
        }
        let own = Set(before.flatMap { $0.told().added })
        func lighter(_ day: DayKey, _ kind: Kind = .moved) -> (Kind, String) {
            let holds = store.tasks(on: day).contains { !$0.done }, name = nameTo(day, today)
            // (Shorter where the day is near: «Сегодня задач меньше», but «На пятницу задач меньше».)
            let lighter = Dates.relative(day, today: today).map { tr("{day} is lighter|near", ["day": $0]) } ?? tr("{day} is lighter", ["day": name])
            return (kind, holds ? lighter : tr("{day} is free", ["day": name]))
        }
        if !added.isEmpty {
            let days = Set(added + moved.map(\.to)).sorted()
            // (One of several that were offered is still the day's plan.)
            if days.count == 1, added.count == 1, moved.isEmpty, run.partly != true { return (.planned, one(days[0], more: store.tasks(on: days[0]).count > 1, today)) }
            return (.planned, planned(days, today))
        }
        if !moved.isEmpty {
            // (The plan just before, put on other days.)
            let to = Set(moved.map(\.to)).sorted(), from = Set(moved.map(\.from) + gone).sorted()
            if moved.allSatisfy({ own.contains($0.id) }) { return (.planned, planned(to, today)) }
            if moved.allSatisfy({ $0.from < today }) { return (.planned, trn(moved.count, "{n} task is back", "{n} tasks are back")) }
            if from.count == 1 { return lighter(from[0]) }
            return (.moved, to.count == 1 ? trn(moved.count, "{n} task moved to {day}", "{n} tasks moved to {day}", ["day": nameTo(to[0], today, inside: true)])
                : trn(moved.count, "{n} task moved", "{n} tasks moved"))
        }
        if let day = gone.first {
            // (Its own plan, made lighter, is still a plan.)
            let kind: Kind = taken.allSatisfy(own.contains) ? .planned : .moved
            return Set(gone).count == 1 ? lighter(day, kind) : (kind, trn(gone.count, "{n} task taken off", "{n} tasks taken off"))
        }
        if !changed.isEmpty { return (.moved, trn(changed.count, "{n} task changed", "{n} tasks changed")) }
        return (.noted, notes?.isEmpty == true ? tr("Forgotten") : tr("Noted"))
    }

    /// "One more tomorrow", "One task on Friday".
    private static func one(_ day: DayKey, more: Bool, _ today: DayKey) -> String {
        switch day.days(since: today) {
        case 0: more ? tr("One more today") : tr("One task today")
        case 1: more ? tr("One more tomorrow") : tr("One task tomorrow")
        default: more ? tr("One more on {day}", ["day": nameTo(day, today)]) : tr("One task on {day}", ["day": nameTo(day, today)])
        }
    }

    private static func planned(_ days: [DayKey], _ today: DayKey) -> String {
        if days.count == 1 { return tr("{day} is planned", ["day": nameTo(days[0], today)]) }
        if days.count == 2 {
            return days.allSatisfy(\.isWeekend) ? tr("The weekend is planned")
                : tr("{day} and {other} are planned", ["day": nameTo(days[0], today), "other": nameTo(days[1], today, inside: true)])
        }
        return areWeek(days) ? tr("The week is planned") : trn(days.count, "{n} day is planned", "{n} days are planned")
    }

    /// Most days of one, or a few here and there in it. (Friday to Sunday are three days.)
    private static func areWeek(_ days: [DayKey]) -> Bool {
        let span = days[days.count - 1].days(since: days[0])
        return span < 7 && (days.count > 3 || span >= days.count)
    }

    // MARK: Words

    /// The agent's sentence under a title that says the day already: "Tomorrow has your gym and the bank call" is "Your gym and
    /// the bank call" there.
    private static func about(_ said: String, _ title: String, _ kind: Kind) -> String {
        guard kind == .planned, let has = said.range(of: #"^(?:The )?\w+ (?:has|have|holds) "#, options: .regularExpression),
              title.lowercased().contains(said[has].split(separator: " ").dropLast().joined(separator: " ").lowercased()) else { return said }
        let rest = said[has.upperBound...]
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }

    /// The same where a sentence plans something for it: «План на пятницу составлен». `inside`: not at its beginning, where English
    /// writes "Today" with a capital.
    private static func nameTo(_ day: DayKey, _ today: DayKey, inside: Bool = false) -> String {
        if let name = Dates.relative(day, today: today) { return inside ? name.lowercased() : Dates.midSentence(name) }
        return day.days(since: today) < 7 ? Dates.dayTo(day) : Dates.midSentence(Dates.medium(day))
    }

    /// A sentence stands as the title, and what comes after it under that.
    static func parted(_ said: String) -> (String, String) {
        guard let end = said.range(of: #"(?<=[.!?])\s+(?=\S)"#, options: .regularExpression) else { return (said, "") }
        return (String(said[..<end.lowerBound]), String(said[end.upperBound...]))
    }

    /// What a question gives to choose from: "What is tomorrow for: work, home or some rest?" is Work, Home and Some rest.
    static func choices(_ said: String) -> [String] {
        guard said.hasSuffix("?"), let colon = said.range(of: ": ", options: .backwards) else { return [] }
        let all = said[colon.upperBound...].dropLast().replacingOccurrences(of: #",?\s(or|или|czy|lub|albo|ці|або)\s"#, with: ",", options: .regularExpression)
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (2...4).contains(all.count) && all.allSatisfy { $0.count <= 28 } ? all.map { $0.prefix(1).uppercased() + $0.dropFirst() } : []
    }

    static func trouble(_ failure: AIFailure) -> AgentReply {
        let (title, note): (String, String) = switch failure {
        case .offline: (tr("You’re offline"), tr("Try again when you’re back."))
        case .busy: (tr("The agent is busy right now"), tr("Try again in a moment."))
        case .limit: (tr("That’s all of today’s plans"), AgentLimits.back())
        case .refused: (tr("The agent can’t help with this one"), tr("Try to put it another way."))
        case .notConfigured: (tr("The agent isn’t available right now"), tr("Your tasks are all here as before."))
        case .failed, .tooLong: (tr("The agent didn’t answer"), tr("These work without it."))
        }
        return AgentReply(kind: .stuck, title: title, note: note)
    }
}

extension Dates {
    /// "Friday, January 9" as a sentence plans something for it: «на пятницу, 9 января».
    static func longTo(_ d: DayKey) -> String { "\(dayTo(d)), \(dayMonth(d))" }
}

extension AgentLimits {
    /// When its tokens for a day start over (midnight, UTC), on the person's own clock: "The agent is back at 13:00.".
    static func back(_ now: Date = .now) -> String {
        let time = UsageSummary.resetsAt(now: now)
        return Calendar.current.isDate(nextMidnight(now), inSameDayAs: now) ? tr("The agent is back at {time}.", ["time": time])
            : tr("The agent is back tomorrow at {time}.", ["time": time])
    }

    static func nextMidnight(_ now: Date = .now) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(86_400)
    }
}
