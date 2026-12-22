import Foundation

// A big task in parts (src/lib/parts.ts). The parts live inside their task: each has its own words, its own size and
// its own box, and the task is done when its last part is. Claude offers the parts of a big task once, as it guesses its
// size (`split`); by hand, any open task can be split. `TaskPartsTests` checks these against the web's own code
// (`HyperanchorTests/Fixtures/web-fixtures.json`, written by `node scripts/ios-fixtures.mjs`).

/// One part of a task: its own words, its own size (or none) and its own box. `withTask` marks a part ticked along with
/// its whole task rather than on its own: opening the task again opens it again.
struct TaskPart: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var size: TaskSize?
    var done: Bool
    var withTask = false

    enum CodingKeys: String, CodingKey { case id, title, size, done, withTask }

    init(id: String, title: String, size: TaskSize? = nil, done: Bool = false, withTask: Bool = false) {
        self.id = id
        self.title = title
        self.size = size
        self.done = done
        self.withTask = withTask
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        size = (try? c.decodeIfPresent(Int.self, forKey: .size)).flatMap { $0.flatMap(TaskSize.init(rawValue:)) }
        done = try c.decode(Bool.self, forKey: .done)
        withTask = (try? c.decodeIfPresent(Bool.self, forKey: .withTask)) == true
    }

    /// As the server keeps it: a size of none is `null`, and `withTask` only on a part ticked along with its task.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        if let size { try c.encode(size.rawValue, forKey: .size) } else { try c.encodeNil(forKey: .size) }
        try c.encode(done, forKey: .done)
        if withTask && done { try c.encode(true, forKey: .withTask) }
    }
}

/// A part as Claude offers it: words that start with a verb, and a size, L at most.
struct SplitPart: Codable, Hashable, Sendable {
    var title: String
    var size: TaskSize
}

enum Parts {
    /// From XL up a task may be several different jobs: only those are offered parts.
    static let splitFrom = TaskSize.xl
    /// By hand there is no real limit: only a guard against runaway scripts, far past what anyone writes.
    static let most = 50
    static let titleMax = 200

    /// A new part's id: short, random, and the part's for good.
    static func newID() -> String { String(UUID().uuidString.lowercased().prefix(8)) }

    /// A part's words as they are kept: one line, spaces run together, at most `titleMax` characters.
    static func clean(_ words: String) -> String {
        let line = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.cut(to: titleMax)
    }

    /// How many of a task's parts are done, and how many it has.
    static func tally(_ parts: [TaskPart]) -> (got: Int, of: Int) {
        (parts.count(where: \.done), parts.count)
    }

    /// How far along a task in parts is (0 to 1); nil for a task in one piece.
    static func progress(_ task: TaskItem) -> Double? {
        guard let parts = task.parts, !parts.isEmpty else { return nil }
        let (got, of) = tally(parts)
        return Double(got) / Double(of)
    }

    /// Claude's offer, while there is one to show: on an open task that is still big (the person may say otherwise) and
    /// in one piece.
    static func offer(_ task: TaskItem) -> [SplitPart]? {
        guard !task.done, task.parts?.isEmpty ?? true, let size = task.size, size.rawValue >= splitFrom.rawValue,
              let split = task.split, !split.isEmpty else { return nil }
        return split
    }

    /// The offer taken: its parts become the task's, each still to do.
    static func from(_ split: [SplitPart]) -> [TaskPart] {
        split.map { TaskPart(id: newID(), title: $0.title, size: $0.size, done: false) }
    }

    /// Whether a task is done and its parts go together, whoever changes either: what a change comes to for a task that
    /// `wasDone` with `wasParts` (`settleParts`). `parts`: nil leaves them as they are, `.some(nil)` takes them all out.
    /// New parts decide: the task is done once every part is (with no parts at all it is a task in one piece again, as
    /// done as it was). Done said on its own: ticking a task ticks the parts still open, marked as ticked along with it,
    /// and opening a finished task opens those again (all its parts, when it was finished part by part).
    static func settle(wasDone: Bool, wasParts: [TaskPart]?, done: Bool?, parts: [TaskPart]??) -> (done: Bool?, parts: [TaskPart]??) {
        if let change = parts {
            if let list = change, !list.isEmpty { return (list.allSatisfy(\.done), .some(list)) }
            return (done, .some(nil))
        }
        guard let done else { return (nil, nil) }
        guard let list = wasParts, !list.isEmpty else { return (done, nil) }
        if done {
            return (true, .some(list.map { $0.done ? $0 : TaskPart(id: $0.id, title: $0.title, size: $0.size, done: true, withTask: true) }))
        }
        guard list.allSatisfy(\.done) else { return (false, nil) }
        let along = list.contains(where: \.withTask)
        return (false, .some(list.map { along && !$0.withTask ? $0 : opened($0) }))
    }

    private static func opened(_ part: TaskPart) -> TaskPart {
        TaskPart(id: part.id, title: part.title, size: part.size, done: false)
    }

    /// A change to a task's parts made from a copy that may be behind (another device may have changed them since): what
    /// turned `base` into `next`, done to the parts the task has `now` (`mergeParts`). A part this change added, removed
    /// or edited is added, removed or edited (only in what it changed); every other part stays as it is now. The order is
    /// this change's where it moved parts, and now's where it didn't.
    static func merge(now: [TaskPart]?, base: [TaskPart]?, next: [TaskPart]?) -> [TaskPart]? {
        let before = byID(base)
        let after = byID(next)
        var kept: [String: TaskPart] = [:]
        for part in now ?? [] {
            let was = before[part.id]
            let isNow = after[part.id]
            if was == nil {
                kept[part.id] = part
            } else if let was, let isNow {
                kept[part.id] = edited(part, was: was, is: isNow)
            }
        }
        for part in next ?? [] where before[part.id] == nil && kept[part.id] == nil { kept[part.id] = part }

        func ids(_ list: [TaskPart]?) -> [String] { (list ?? []).map(\.id).filter { kept[$0] != nil } }
        let moved = (base ?? []).map(\.id).filter { after[$0] != nil } != (next ?? []).map(\.id).filter { before[$0] != nil }
        let order = moved ? weave(ids(next), ids(now)) : weave(ids(now), ids(next))
        let parts = order.prefix(most).compactMap { kept[$0] }
        return parts.isEmpty ? nil : parts
    }

    private static func byID(_ parts: [TaskPart]?) -> [String: TaskPart] {
        Dictionary((parts ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// A part as it is now, with what the change from `was` to `is` changed in it. A box that changed says itself whether it
    /// was ticked along with its task (an Undo ticks it again as it was).
    private static func edited(_ now: TaskPart, was: TaskPart, is next: TaskPart) -> TaskPart {
        let ticked = next.done != was.done
        return TaskPart(id: now.id,
                        title: next.title != was.title ? next.title : now.title,
                        size: next.size != was.size ? next.size : now.size,
                        done: ticked ? next.done : now.done,
                        withTask: ticked ? next.done && next.withTask : now.withTask)
    }

    /// `ids` in their order, with the ones only `other` has put in after the one before them there (first, if none is).
    private static func weave(_ ids: [String], _ other: [String]) -> [String] {
        var out = ids
        for (i, id) in other.enumerated() where !out.contains(id) {
            let prev = other[..<i].reversed().first { out.contains($0) }
            out.insert(id, at: prev.flatMap { out.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return out
    }
}

/// A change to a task's parts (`parts` with `partsBase` on the wire): the whole new list (nil: none), sent with the list
/// it was made from, so only what changed goes in (another device may have changed the rest).
struct PartsChange: Hashable, Sendable {
    var next: [TaskPart]?
    var base: [TaskPart]?
}

/// A change to Claude's offer: put back (Undo), or waved away for good (`null`).
enum SplitChange: Hashable, Sendable {
    case to([SplitPart])
    case cleared

    var parts: [SplitPart]? { if case .to(let parts) = self { parts } else { nil } }
}
