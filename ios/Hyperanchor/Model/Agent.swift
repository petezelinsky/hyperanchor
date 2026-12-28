import Foundation

/*
 * The agent (the web's src/lib/agent.ts): the person writes in their own words what they want planned ("Tasks for Friday, a
 * light day"), and it writes the tasks, going by everything they have done here. The server reads the history and asks Claude;
 * the app puts what comes back before the person (`AgentOffer`), and carries out what they choose of it the way it saves any
 * other change, so Undo and working offline are its own. What both sides keep to is here.
 */

/// What both sides keep to.
enum AgentLimits {
    /// The most a wish can say, what is told of an answer, and the most the agent is told to remember (in the web's characters).
    static let wish = 2000, said = 300, notes = 300
    /// How many wishes before this one it is reminded of, for "lighter" or "not the gym" to make sense.
    static let before = 3
    /// The most tasks that are asked for on one day at once, by hand or in words.
    static let more = 20
    /// From this hour on (the person's own) today is nearly over: what names no day begins with tomorrow.
    static let evening = 18

    /// How many tasks to put on a day that holds `have` of them (`roomOn` on the web): `plan`, up to a usual day of theirs, and
    /// a few in any case; `more`, when they want a lot of it: up to a busy day of theirs, and some more even then, for no day is
    /// ever full; `light`, up to half of a usual one. `often` is what such a day usually holds (0: they leave it empty as a
    /// rule; nil: not known), `busy` what their busy ones did (0: not known). `evening`: it is today, and nearly over.
    static func room(_ have: Int, often: Double?, busy: Double, evening: Bool = false) -> (plan: Int, more: Int, light: Int) {
        let usual = often ?? 4
        func upTo(_ n: Double, _ least: Int, _ most: Int = more) -> Int { min(most, max(least, Int((n + 0.5).rounded(.down)) - have)) }
        return (upTo(usual, often == 1 ? 2 : 3, evening ? 2 : more), upTo(max(busy, usual + 3), 4, evening ? 4 : more), upTo(usual / 2, 1, evening ? 1 : more))
    }
}

/// What the Agent page goes by as it opens (`GET /api/agent`): whether this server can plan, what it reads, and what is left
/// of the agent's own tokens today, apart from the allowance.
struct AgentAbout: Codable, Equatable, Sendable {
    var ready: Bool
    /// How many tasks and open goals of the person's it reads.
    var tasks: Int, goals: Int
    /// What the person told it to remember.
    var notes: String
    /// How many tasks each weekday of theirs usually holds (Sunday first; nil: not known), and a busy day of theirs.
    var usual: [Double?]
    var busy: Double
    /// With fewer than it needs there is no use in asking.
    var left: Int, need: Int

    var spent: Bool { left < need }
    func often(_ day: DayKey) -> Double? { usual.indices.contains(day.dayOfWeek) ? usual[day.dayOfWeek] : nil }
}

/// A day the person fills by hand: how many tasks they want on it, besides those that are there.
struct AgentFill: Codable, Hashable, Sendable {
    var day: DayKey
    var more: Int
}

/// One thing the agent would do to one task, as it stands on its page until the person has decided: chosen, unless they leave it out.
/// A new task has the id it will have: the card it is offered on becomes the task's.
struct AgentOffer: Codable, Identifiable, Equatable, Sendable {
    enum Kind { case new, move, change, remove }

    /// The task's.
    let id: String
    /// As it is now; nil: there is none yet.
    var task: TaskItem?
    var title: String
    var day: DayKey
    var size: TaskSize?
    var goalId: String?
    /// The goal's step on offer that it takes.
    var stepId: String?
    /// The task would go from the list.
    var goes = false
    /// It is meant.
    var on = true

    init(_ new: AgentEvent.New, stepId: String?) {
        (id, title, day, size, goalId, self.stepId) = (TaskItem.newID(), new.title, new.date, new.size, new.goalId, stepId)
    }

    init(_ task: TaskItem) {
        (id, self.task, title, day, size, goalId) = (task.id, task, task.title, task.date, task.size, task.goalId)
    }

    var kind: Kind {
        guard let task else { return .new }
        return goes ? .remove : task.date != day ? .move : .change
    }

    /// It is brought to its day from one gone by: to the person it is one more there, as a new one is.
    func comes(_ today: DayKey) -> Bool { kind == .new || (kind == .move && task!.date < today) }

    /// It leaves the task as it is after all.
    var idle: Bool { task.map { !goes && $0.date == day && $0.title == title && $0.size == size } ?? false }

    /// The task as it would be.
    var after: TaskItem {
        if var task {
            (task.date, task.title, task.size) = (day, title, size)
            return task
        }
        let now = TaskItem.timestamp()
        return TaskItem(id: id, date: day, title: title, notes: "", done: false, goalId: goalId, size: size, sizeBy: .ai, createdAt: now, updatedAt: now)
    }
}

/// What the person asks for, on their own day and time ("HH:MM"), and the day they filled by hand, if they did.
struct AgentWish: Encodable, Equatable, Sendable {
    /// A wish before this one, and what came of it: what the agent said, the tasks it added, and those it moved, with the day
    /// each came from.
    struct Earlier: Encodable, Equatable, Sendable {
        struct Moved: Encodable, Equatable, Sendable {
            var id: String
            var from: DayKey
        }

        var words: String
        var said: String
        var added: [String]
        var moved: [Moved]
    }

    var words: String
    var today: DayKey
    var time: String
    var weekStart: Int
    var before: [Earlier] = []
    var fill: AgentFill?
    /// What it has offered and the person hasn't added yet. The server can't know of it, so the words tell it (`encode`).
    var open: [AgentOffer] = []
    /// The words are about that: it is to come back whole, put right. (Otherwise they ask for something besides it.)
    var anew = false

    private enum Keys: String, CodingKey { case words, today, time, weekStart, before, fill }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(told, forKey: .words)
        try c.encode(today, forKey: .today)
        try c.encode(time, forKey: .time)
        try c.encode(weekStart, forKey: .weekStart)
        try c.encode(before, forKey: .before)
        try c.encodeIfPresent(fill, forKey: .fill)
    }

    /// The words, and what stands offered: "Not the gym", and under it the plan that is meant.
    var told: String {
        let words = String(words.prefix(AgentLimits.wish))
        guard !open.isEmpty else { return words }
        let frame = { (plan: String) in "\(words)\n[\(anew ? tr("Not in my list yet: {plan}. Write all of it again, the way it should be now.", ["plan": plan]) : tr("Not in my list yet, and fine as it is: {plan}.", ["plan": plan]))]" }
        var plan = "", days = Set(open.map(\.day)).sorted()[...]
        // (As many whole days of it as there is room for.)
        while let day = days.popFirst() {
            let here = open.filter { $0.day == day }.map { one in
                guard let task = one.task else { return one.title }
                return one.goes ? "\(task.title) (×)" : task.date == one.day ? "\(task.title) → \(one.title)" : "\(one.title) (\(Dates.long(task.date)) → \(Dates.long(one.day)))"
            }
            let next = plan + (plan.isEmpty ? "" : ". ") + "\(Dates.long(day)): \(here.joined(separator: "; "))"
            guard frame(next).utf16.count <= AgentLimits.wish else { break }
            plan = next
        }
        return plan.isEmpty ? words : frame(plan)
    }
}

/// What a wish streams back, a line of JSON each (`AgentEvent`): a day as it is begun, with how many tasks are to come to it,
/// and each task as soon as it is decided (one moved, changed or removed, as the task is right now); then its sentence and what
/// it now remembers. `done` ends it, with the tokens left today; so does `error`, and what came before it stands.
enum AgentEvent: Equatable, Sendable {
    /// A task as the agent writes it.
    struct New: Decodable, Equatable, Sendable {
        var title: String
        var date: DayKey
        var size: TaskSize?
        var goalId: String?
    }

    case day(DayKey, count: Int)
    /// `stepId`: the goal's step on offer that it takes.
    case add(New, stepId: String?)
    case move(TaskItem, to: DayKey)
    case change(TaskItem, title: String?, size: TaskSize?)
    case remove(TaskItem)
    case say(String)
    case notes(String)
    case done(left: Int)
    case error(String, left: Int?)

    /// A line of the answer; nil for one that says nothing, or can't be read (it is passed over).
    static func read(_ line: String) -> AgentEvent? {
        struct Kind: Decodable { let type: String }
        struct Day: Decodable { let day: DayKey; let count: Int }
        struct Add: Decodable { let task: New; let stepId: String? }
        struct Known: Decodable { let task: TaskItem; let date: DayKey?; let title: String?; let size: TaskSize? }
        struct Said: Decodable { let text: String?; let notes: String?; let left: Int?; let error: String? }
        let data = Data(line.utf8), decoder = JSONDecoder()
        guard let type = try? decoder.decode(Kind.self, from: data).type else { return nil }
        switch type {
        case "day": return (try? decoder.decode(Day.self, from: data)).map { .day($0.day, count: $0.count) }
        case "add": return (try? decoder.decode(Add.self, from: data)).map { .add($0.task, stepId: $0.stepId) }
        case "move", "change", "remove":
            guard let known = try? decoder.decode(Known.self, from: data) else { return nil }
            if type == "remove" { return .remove(known.task) }
            return type == "move" ? known.date.map { .move(known.task, to: $0) } : .change(known.task, title: known.title, size: known.size)
        default:
            guard let said = try? decoder.decode(Said.self, from: data) else { return nil }
            return switch type {
            case "say": said.text.map { .say($0.withoutDots) }
            case "notes": said.notes.map { .notes($0) }
            case "done": .done(left: said.left ?? 0)
            case "error": .error(said.error ?? "failed", left: said.left)
            default: nil
            }
        }
    }
}

/// What the agent was told to remember is one text on the server. Here it stands rule by rule: by its lines and its sentences.
enum AgentMemory {
    private static func parts(_ notes: String) -> [Range<String.Index>] {
        var parts: [Range<String.Index>] = [], from = notes.startIndex, i = notes.startIndex
        while i < notes.endIndex {
            let next = notes.index(after: i)
            let ends = notes[i].isNewline || (".!?;".contains(notes[i]) && next < notes.endIndex && notes[next].isWhitespace)
            if ends || next == notes.endIndex {
                parts.append(from..<next)
                from = next
            }
            i = next
        }
        return parts.filter { !plain(notes[$0]).isEmpty }
    }

    private static func plain(_ part: Substring) -> String {
        part.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".;")))
    }

    static func rules(_ notes: String) -> [String] { parts(notes).map { plain(notes[$0]) } }

    /// The text without one of them.
    static func without(_ rule: String, _ notes: String) -> String {
        guard let part = parts(notes).first(where: { plain(notes[$0]) == rule }) else { return notes }
        var left = notes
        left.removeSubrange(part)
        return left.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The text with one more; nil when there is no room for it.
    static func with(_ rule: String, _ notes: String) -> String? {
        let all = notes.isEmpty ? rule : notes + "\n" + rule
        return all.utf16.count > AgentLimits.notes ? nil : all
    }
}
