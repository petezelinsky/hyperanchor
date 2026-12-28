import Foundation

// A big task's parts, changed (the web's `parts`, `split` and `keepWhole` in TaskApp.tsx). Each change goes with the
// list it was made from, so only it goes in on the server, and whether the task is done follows its parts. Every one can
// be taken back, with the web's words.

extension TaskStore {
    /// What a change to a task's parts did to the task itself.
    struct PartsOutcome {
        /// The toast to show, if the change has one (its Undo takes the change back).
        var notice: Notice?
        /// The last part was ticked: the task ticked itself.
        var finished = false
        /// A part of a finished task was opened: the task is open again.
        var reopened = false
    }

    /// The task's parts are now `next` (one ticked, sized, renamed, added or taken out; nil: none). `undone` is what Undo
    /// says when it takes the change back; `toast`, if given, is said at once, with Undo beside it. Parts written by hand
    /// answer Claude's offer as well: it goes for good.
    @discardableResult
    func changeParts(_ id: String, to next: [TaskPart]?, undone: String, toast: String? = nil) -> PartsOutcome {
        guard let task = tasks[id] else { return PartsOutcome() }
        let next = next?.isEmpty == true ? nil : next
        let offer = next == nil ? nil : task.split
        edit(id, TaskPatch(parts: PartsChange(next: next, base: task.parts), split: offer == nil ? nil : .cleared))
        // Undo takes only this change back: what was done to the parts since stays done.
        let step = remember(undone) { [weak self] in
            guard let self, let t = self.tasks[id] else { return false }
            let back = Parts.merge(now: t.parts, base: next, next: task.parts)
            guard back != t.parts else { return false }
            var patch = TaskPatch(parts: PartsChange(next: back, base: t.parts))
            // In one piece again, it is as done as it was, with Claude's offer.
            if back == nil {
                patch.done = task.done
                patch.split = offer.map(SplitChange.to)
            }
            self.edit(id, patch)
            return true
        }
        let now = tasks[id]?.done ?? task.done
        return PartsOutcome(notice: toast.map { Notice(message: $0, undo: step) }, finished: !task.done && now, reopened: task.done && !now)
    }

    /// One part ticked, or opened again. As on the web there's no toast: ⌘Z (or a shake) takes it back.
    @discardableResult
    func togglePart(_ id: String, part partID: String) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, let part = parts.first(where: { $0.id == partID }) else { return PartsOutcome() }
        let next = parts.map { $0.id == partID ? TaskPart(id: $0.id, title: $0.title, size: $0.size, done: !$0.done) : $0 }
        let title = Self.quoted(part.title)
        return changeParts(id, to: next, undone: part.done ? tr("“{title}” is done again|part", ["title": title]) : tr("“{title}” is open again|part", ["title": title]))
    }

    /// A part's new words; cleared, the part goes ("Part removed", with Undo).
    @discardableResult
    func renamePart(_ id: String, part partID: String, to words: String) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, let part = parts.first(where: { $0.id == partID }) else { return PartsOutcome() }
        let title = Parts.clean(words)
        if title.isEmpty { return removePart(id, part: partID) }
        guard title != part.title else { return PartsOutcome() }
        return changeParts(id, to: parts.map { $0.id == partID ? TaskPart(id: $0.id, title: title, size: $0.size, done: $0.done, withTask: $0.withTask) : $0 },
                           undone: tr("Edit undone"))
    }

    /// A part's size, from its tag. Undo: "Size change undone".
    @discardableResult
    func sizePart(_ id: String, part partID: String, _ size: TaskSize) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, parts.contains(where: { $0.id == partID && $0.size != size }) else { return PartsOutcome() }
        return changeParts(id, to: parts.map { $0.id == partID ? TaskPart(id: $0.id, title: $0.title, size: size, done: $0.done, withTask: $0.withTask) : $0 },
                           undone: tr("Size change undone"))
    }

    /// A part taken out: "Part removed", with Undo ("Part brought back"). With the last open one gone the task is done:
    /// then that is the news.
    @discardableResult
    func removePart(_ id: String, part partID: String) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, parts.contains(where: { $0.id == partID }) else { return PartsOutcome() }
        let rest = parts.filter { $0.id != partID }
        let finishes = !task.done && !rest.isEmpty && rest.allSatisfy(\.done)
        return changeParts(id, to: rest, undone: tr("Part brought back"),
                           toast: finishes ? tr("“{title}” is done", ["title": Self.quoted(task.title)]) : tr("Part removed"))
    }

    /// A new part at the end, still to do. Undo: "Part removed". (Words still on their line as the whole task was ticked are
    /// ticked along with it.)
    @discardableResult
    func addPart(_ id: String, words: String) -> PartsOutcome {
        let title = Parts.clean(words)
        guard let task = tasks[id], !title.isEmpty, (task.parts?.count ?? 0) < Parts.most else { return PartsOutcome() }
        let along = task.done && task.parts?.contains(where: \.withTask) != false
        return changeParts(id, to: (task.parts ?? []) + [TaskPart(id: Parts.newID(), title: title, done: along, withTask: along)], undone: tr("Part removed"))
    }

    /// Claude's offer taken: its parts become the task's. As on the web there's no toast: ⌘Z takes it back ("Split undone").
    func split(_ id: String) {
        guard let task = tasks[id], let offer = Parts.offer(task) else { return }
        edit(id, TaskPatch(parts: PartsChange(next: Parts.from(offer), base: nil), split: .cleared))
        remember(tr("Split undone")) { [weak self] in
            guard let self, let t = self.tasks[id], t.parts?.isEmpty == false, t.split == nil else { return false }
            self.edit(id, TaskPatch(parts: PartsChange(next: nil, base: t.parts), split: .to(offer)))
            return true
        }
    }

    /// Claude's offer waved away, for good ("Keep as one"): "Kept as one task", with Undo ("Split offer is back").
    func keepWhole(_ id: String) -> Notice? {
        guard let task = tasks[id], let offer = Parts.offer(task) else { return nil }
        edit(id, TaskPatch(split: .cleared))
        let step = remember(tr("Split offer is back")) { [weak self] in
            guard let self, let t = self.tasks[id], t.split == nil, t.parts?.isEmpty ?? true else { return false }
            self.edit(id, TaskPatch(split: .to(offer)))
            return true
        }
        return Notice(message: tr("Kept as one task"), undo: step)
    }
}
