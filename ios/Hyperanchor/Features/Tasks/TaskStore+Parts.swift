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
        var patch = TaskPatch(parts: PartsChange(next: next, base: task.parts))
        if task.split != nil, next != nil { patch.split = .cleared }
        edit(id, patch)
        let step = remember(undone) { [weak self] in
            guard let self, let t = self.tasks[id], t.parts != task.parts else { return false }
            var back = TaskPatch(done: task.done, parts: PartsChange(next: task.parts, base: t.parts))
            if let split = task.split { back.split = .to(split) }
            self.edit(id, back)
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
        return changeParts(id, to: next, undone: "“\(part.title)” is \(part.done ? "done" : "open") again")
    }

    /// A part's new words; cleared, the part goes ("Part removed", with Undo).
    @discardableResult
    func renamePart(_ id: String, part partID: String, to words: String) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, let part = parts.first(where: { $0.id == partID }) else { return PartsOutcome() }
        let title = Parts.clean(words)
        if title.isEmpty { return removePart(id, part: partID) }
        guard title != part.title else { return PartsOutcome() }
        return changeParts(id, to: parts.map { $0.id == partID ? TaskPart(id: $0.id, title: title, size: $0.size, done: $0.done, withTask: $0.withTask) : $0 },
                           undone: "Edit undone")
    }

    /// A part's size, from its tag. Undo: "Size change undone".
    @discardableResult
    func sizePart(_ id: String, part partID: String, _ size: TaskSize) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, parts.contains(where: { $0.id == partID && $0.size != size }) else { return PartsOutcome() }
        return changeParts(id, to: parts.map { $0.id == partID ? TaskPart(id: $0.id, title: $0.title, size: size, done: $0.done, withTask: $0.withTask) : $0 },
                           undone: "Size change undone")
    }

    /// A part taken out: "Part removed", with Undo ("Part brought back").
    @discardableResult
    func removePart(_ id: String, part partID: String) -> PartsOutcome {
        guard let task = tasks[id], let parts = task.parts, parts.contains(where: { $0.id == partID }) else { return PartsOutcome() }
        return changeParts(id, to: parts.filter { $0.id != partID }, undone: "Part brought back", toast: "Part removed")
    }

    /// A new part at the end, still to do. Undo: "Part removed".
    @discardableResult
    func addPart(_ id: String, words: String) -> PartsOutcome {
        let title = Parts.clean(words)
        guard let task = tasks[id], !title.isEmpty, (task.parts?.count ?? 0) < Parts.most else { return PartsOutcome() }
        return changeParts(id, to: (task.parts ?? []) + [TaskPart(id: Parts.newID(), title: title)], undone: "Part removed")
    }

    /// Claude's offer taken: its parts become the task's. As on the web there's no toast: ⌘Z takes it back ("Split undone").
    func split(_ id: String) {
        guard let task = tasks[id], let offer = Parts.offer(task) else { return }
        edit(id, TaskPatch(parts: PartsChange(next: Parts.from(offer), base: nil), split: .cleared))
        remember("Split undone") { [weak self] in
            guard let self, let t = self.tasks[id], t.parts?.isEmpty == false, t.split == nil else { return false }
            self.edit(id, TaskPatch(parts: PartsChange(next: nil, base: t.parts), split: .to(offer)))
            return true
        }
    }

    /// Claude's offer waved away, for good ("Not now"): "Kept as one task", with Undo ("Split offer is back").
    func keepWhole(_ id: String) -> Notice? {
        guard let task = tasks[id], let offer = Parts.offer(task) else { return nil }
        edit(id, TaskPatch(split: .cleared))
        let step = remember("Split offer is back") { [weak self] in
            guard let self, let t = self.tasks[id], t.split == nil, t.parts?.isEmpty ?? true else { return false }
            self.edit(id, TaskPatch(split: .to(offer)))
            return true
        }
        return Notice(message: "Kept as one task", undo: step)
    }
}
