import Foundation

/// How exact a goal's deadline is: a day ("by March 14"), a month ("around March") or a year ("sometime in 2027").
enum DueKind: String, Codable, Hashable, Sendable {
    case day, month, year
}

/// Something a person wants to reach (`Goal` in src/lib/types.ts). Its steps are tasks that carry its id. `due` is nil for
/// "no rush"; for a month or a year it is that month's or year's last day. `doneBefore` counts the steps done before
/// the day its steps were asked for from, so a card can say how many were done in all.
struct Goal: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    /// Why it matters, in the person's words (`description` on the wire).
    var notes: String
    var due: DayKey?
    var dueKind: DueKind?
    /// Each week the AI suggests a few small steps for it (they show in Tasks).
    var ai: Bool
    /// The week (its first day) the AI last suggested steps for.
    var plannedWeek: DayKey?
    /// ISO 8601; nil while it is still being worked on.
    var reachedAt: String?
    var createdAt: String
    var updatedAt: String
    var doneBefore: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, notes = "description", due, dueKind, ai, plannedWeek, reachedAt, createdAt, updatedAt, doneBefore
    }

    init(id: String = TaskItem.newID(), title: String, notes: String = "", due: DayKey? = nil, dueKind: DueKind? = nil, ai: Bool = false,
         plannedWeek: DayKey? = nil, reachedAt: String? = nil, createdAt: String = TaskItem.timestamp(), updatedAt: String? = nil, doneBefore: Int? = 0) {
        self.id = id
        self.title = title
        self.notes = notes
        self.due = due
        self.dueKind = dueKind
        self.ai = ai
        self.plannedWeek = plannedWeek
        self.reachedAt = reachedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.doneBefore = doneBefore
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        due = try c.decodeIfPresent(DayKey.self, forKey: .due)
        dueKind = try? c.decodeIfPresent(DueKind.self, forKey: .dueKind)
        ai = (try? c.decodeIfPresent(Bool.self, forKey: .ai)) ?? false
        plannedWeek = try? c.decodeIfPresent(DayKey.self, forKey: .plannedWeek)
        reachedAt = try c.decodeIfPresent(String.self, forKey: .reachedAt)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt)) ?? createdAt
        doneBefore = try? c.decodeIfPresent(Int.self, forKey: .doneBefore)
    }

    var reached: Bool { reachedAt != nil }

    /// The day it was reached, if it was.
    var reachedDay: DayKey? { reachedAt.flatMap(GoalDates.day(ofISO:)) }
    /// The day it was written down.
    var createdDay: DayKey { GoalDates.day(ofISO: createdAt) ?? .today() }

    static let titleMax = 140
    static let notesMax = 500
    /// As many goals as a person needs: only past this many in all (`GOALS_MAX` in src/lib/validate.ts, a guard against
    /// runaway scripts) does the server turn one away.
    static let max = 1000
}

/// A step the AI suggested for a goal this week: it becomes a task when the person adds it.
struct GoalStep: Codable, Identifiable, Hashable, Sendable {
    enum State: String, Codable, Sendable {
        case new, added, dismissed
    }

    var id: String
    var goalId: String
    var title: String
    /// The day it is suggested for.
    var day: DayKey
    var minutes: Int
    var state: State
}

/// A change to a goal; nil means unchanged. `due` set to `.noRush` clears the deadline.
struct GoalPatch: Encodable, Hashable, Sendable {
    enum Due: Hashable, Sendable {
        case on(DayKey, DueKind)
        case noRush
    }

    var title: String?
    var notes: String?
    var due: Due?
    var ai: Bool?
    /// true: reached now; false: open again.
    var reached: Bool?

    enum CodingKeys: String, CodingKey {
        case title, notes = "description", due, dueKind, ai, reached
    }

    init(title: String? = nil, notes: String? = nil, due: Due? = nil, ai: Bool? = nil, reached: Bool? = nil) {
        self.title = title
        self.notes = notes
        self.due = due
        self.ai = ai
        self.reached = reached
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(notes, forKey: .notes)
        if let due {
            switch due {
            case .on(let day, let kind):
                try c.encode(day, forKey: .due)
                try c.encode(kind, forKey: .dueKind)
            case .noRush:
                try c.encodeNil(forKey: .due)
                try c.encodeNil(forKey: .dueKind)
            }
        }
        try c.encodeIfPresent(ai, forKey: .ai)
        try c.encodeIfPresent(reached, forKey: .reached)
    }

    var isEmpty: Bool { title == nil && notes == nil && due == nil && ai == nil && reached == nil }

    /// `other`'s fields win.
    func merged(with other: GoalPatch) -> GoalPatch {
        GoalPatch(title: other.title ?? title, notes: other.notes ?? notes, due: other.due ?? due, ai: other.ai ?? ai,
                  reached: other.reached ?? reached)
    }

    func applied(to goal: Goal, now: Date = .now) -> Goal {
        var g = goal
        if let title { g.title = title }
        if let notes { g.notes = notes }
        if let due {
            switch due {
            case .on(let day, let kind): g.due = day; g.dueKind = kind
            case .noRush: g.due = nil; g.dueKind = nil
            }
        }
        if let ai { g.ai = ai }
        if let reached { g.reachedAt = reached ? (g.reachedAt ?? TaskItem.timestamp(now)) : nil }
        return g
    }
}

/// What `GET /api/goals?from=&week=` answers: the goals (oldest first), the tasks tied to them from `from` on, and the
/// steps the AI suggests for the week that starts on `week`, still on offer.
struct GoalsSnapshot: Decodable, Sendable {
    var goals: [Goal]
    var tasks: [TaskItem]
    var steps: [GoalStep]
}

/// What `POST /api/goals/steps` answers: the week planned, the goals planned for it, every step on offer for it.
struct StepPlan: Decodable, Sendable {
    var week: DayKey
    var planned: [String]
    var steps: [GoalStep]
    /// Other goals still wait for this week's plan: the server plans a few at a time, the soonest first, so ask again.
    var more: Bool?
    var left: Int?
}

enum GoalDates {
    /// The local day an ISO 8601 moment falls on.
    static func day(ofISO iso: String) -> DayKey? {
        let zone = DayKey.calendar.timeZone
        // The moments the app and the server write ("2026-12-07T09:41:00.000Z") are read by their digits: the Roadmap asks
        // this of every task done in a year, each time one changes.
        if let seconds = seconds(ofUTC: iso) {
            let here = seconds + zone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(seconds)))
            return DayKey(ordinal: here >= 0 ? here / 86_400 : (here - 86_399) / 86_400)
        }
        let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let plain = Date.ISO8601FormatStyle()
        guard let date = (try? withFraction.parse(iso)) ?? (try? plain.parse(iso)) else { return nil }
        return DayKey(date)
    }

    /// The seconds since 1970 of "2026-12-07T09:41:00Z", with or without a fraction; nil for a moment written any other way.
    private static func seconds(ofUTC iso: String) -> Int? {
        let c = Array(iso.utf8)
        guard c.count >= 20, c.last == UInt8(ascii: "Z"), c[4] == UInt8(ascii: "-"), c[7] == UInt8(ascii: "-"), c[10] == UInt8(ascii: "T"),
              c[13] == UInt8(ascii: ":"), c[16] == UInt8(ascii: ":"), c.count == 20 || c[19] == UInt8(ascii: ".") else { return nil }
        func number(_ from: Int, _ count: Int) -> Int? {
            var n = 0
            for d in c[from..<from + count] {
                guard d >= 48, d <= 57 else { return nil }
                n = n * 10 + Int(d - 48)
            }
            return n
        }
        guard let y = number(0, 4), let mo = number(5, 2), let d = number(8, 2), let h = number(11, 2), let mi = number(14, 2),
              let s = number(17, 2), (1...12).contains(mo), (1...31).contains(d) else { return nil }
        return DayKey(year: y, month: mo, day: d).ordinal * 86_400 + h * 3600 + mi * 60 + s
    }
}
