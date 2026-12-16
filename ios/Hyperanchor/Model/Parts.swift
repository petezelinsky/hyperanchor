import Foundation

/// A big task in parts (src/lib/parts.ts, word for word). The parts live inside their task: each has its own words, its
/// own size and its own box, and the task is done when its last part is. Claude offers the parts of a big task once,
/// as it guesses the size (`TaskItem.split`); by hand, any task can be split.
enum Parts {
    /// From XL up a task may be several different jobs: only those are offered parts.
    static let splitFrom = 4
    /// Claude offers 3 to 5 parts, each one L at most.
    static let offerMin = 3
    static let offerMax = 5
    static let partSizeMax = 3
    /// By hand there is no real limit: only a guard against runaway scripts, far past what anyone writes.
    static let partsMax = 50
    static let titleMax = 200

    /// How many of the parts are done, and how many there are.
    static func tally(_ parts: [TaskPart]) -> (got: Int, of: Int) {
        (parts.filter(\.done).count, parts.count)
    }

    /// Whether two lists of parts say the same (none and an empty list are the same).
    static func same(_ a: [TaskPart]?, _ b: [TaskPart]?) -> Bool {
        (a ?? []) == (b ?? [])
    }

    /// How far along a task in parts is (0…1); nil for a task in one piece.
    static func progress(of task: TaskItem) -> Double? {
        guard let parts = task.parts, !parts.isEmpty else { return nil }
        let (got, of) = tally(parts)
        return Double(got) / Double(of)
    }

    /// Claude's offer, while there is one to show: on an open task that is still big (the person may say otherwise)
    /// and in one piece.
    static func offer(of task: TaskItem) -> [SplitPart]? {
        guard !task.done, task.parts?.isEmpty ?? true, (task.size ?? -1) >= splitFrom, let split = task.split, !split.isEmpty else { return nil }
        return split
    }

    /// Whether a list reads as an offer as Claude makes them (`parseSplit`): 3 to 5 parts, each with its words (one
    /// line, up to 200 characters) and a size, L at most.
    static func isOffer(_ split: [SplitPart]) -> Bool {
        (offerMin...offerMax).contains(split.count) && split.allSatisfy { part in
            !part.title.isEmpty && part.title.count <= titleMax && !part.title.contains(where: \.isNewline) && (0...partSizeMax).contains(part.size)
        }
    }

    /// The offer taken: its parts become the task's, each still to do, each with an id of its own.
    static func from(_ split: [SplitPart]) -> [TaskPart] {
        split.map { TaskPart(title: $0.title, size: $0.size, done: false) }
    }

    /// What a change to done and parts comes to: `done` nil when it stays as it was, `parts` as a change (`.cleared`:
    /// the task is in one piece now).
    struct Settled: Hashable, Sendable {
        var done: Bool?
        var parts: PatchField<[TaskPart]>
    }

    /// Whether a task is done and its parts go together, whoever changes either (`settleParts`): what a change of
    /// `done` and `parts` comes to for a task that was `wasDone` with `wasParts`. New parts decide: the task is done
    /// once every part is (with no parts at all it is a task in one piece again, as done as it was). Done said on its
    /// own: ticking a task ticks the parts still open, marked as ticked along with it, and opening a finished task opens
    /// those again (all its parts, when it was finished part by part), so ticking a task and opening it again leaves
    /// its parts as they were.
    static func settle(wasDone: Bool, wasParts: [TaskPart]?, done: Bool?, parts: PatchField<[TaskPart]>) -> Settled {
        switch parts {
        case .set(let list) where !list.isEmpty:
            return Settled(done: list.allSatisfy(\.done), parts: .set(list))
        case .set, .cleared:
            return Settled(done: done, parts: .cleared)
        case .unchanged:
            break
        }
        guard let ticked = done else { return Settled(done: nil, parts: .unchanged) }
        guard let had = wasParts, !had.isEmpty else { return Settled(done: ticked, parts: .unchanged) }
        if ticked {
            return Settled(done: true, parts: .set(had.map { (p: TaskPart) -> TaskPart in
                var q = p
                if !q.done {
                    q.done = true
                    q.withTask = true
                }
                return q
            }))
        }
        if !had.allSatisfy(\.done) { return Settled(done: false, parts: .unchanged) }
        let along = had.contains(where: \.withTask)
        return Settled(done: false, parts: .set(had.map { (p: TaskPart) -> TaskPart in
            if along && !p.withTask { return p }
            var q = p
            q.done = false
            q.withTask = false
            return q
        }))
    }

    /// A change to a task's parts made from a copy that may be behind (another device may have changed them since):
    /// what turned `base` into `next`, done to the parts the task has `now` (`mergeParts`). A part this change added,
    /// removed or edited is added, removed or edited (only in what it changed); every other part stays as it is now,
    /// parts added elsewhere included. The order is this change's where it moved parts, and now's where it didn't.
    static func merge(now: [TaskPart]?, base: [TaskPart]?, next: [TaskPart]?) -> [TaskPart]? {
        let before = byID(base)
        let after = byID(next)
        var kept: [String: TaskPart] = [:]
        for part in now ?? [] {
            if let was = before[part.id] {
                if let changed = after[part.id] { kept[part.id] = edited(part, from: was, to: changed) }
            } else {
                kept[part.id] = part
            }
        }
        for part in next ?? [] where before[part.id] == nil && kept[part.id] == nil {
            kept[part.id] = part
        }
        let ids = { (list: [TaskPart]?) in (list ?? []).map(\.id).filter { kept[$0] != nil } }
        let moved = (base ?? []).map(\.id).filter { after[$0] != nil } != (next ?? []).map(\.id).filter { before[$0] != nil }
        let order = moved ? weave(ids(next), ids(now)) : weave(ids(now), ids(next))
        let parts = order.prefix(partsMax).compactMap { kept[$0] }
        return parts.isEmpty ? nil : parts
    }

    private static func byID(_ parts: [TaskPart]?) -> [String: TaskPart] {
        Dictionary((parts ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// A part as it is now, with what the change from `was` to `is` changed in it; its box changed, it is its own again.
    private static func edited(_ now: TaskPart, from was: TaskPart, to next: TaskPart) -> TaskPart {
        let ticked = next.done != was.done
        var part = now
        part.title = next.title != was.title ? next.title : now.title
        part.size = next.size != was.size ? next.size : now.size
        part.done = ticked ? next.done : now.done
        part.withTask = now.withTask && !ticked
        return part
    }

    /// `ids` in their order, with the ones only `other` has put in after the one before them there (first, if none is).
    private static func weave(_ ids: [String], _ other: [String]) -> [String] {
        var out = ids
        for (i, id) in other.enumerated() where !out.contains(id) {
            let prev = other[..<i].reversed().first { out.contains($0) }
            let at = prev.flatMap { p in out.firstIndex(of: p).map { $0 + 1 } } ?? 0
            out.insert(id, at: at)
        }
        return out
    }
}

extension TaskItem {
    /// How far along it is (0…1) when it is in parts; nil for a task in one piece.
    var progress: Double? { Parts.progress(of: self) }

    /// Claude's offer of parts, while there is one to show (open, still big, in one piece).
    var offer: [SplitPart]? { Parts.offer(of: self) }
}
