import Foundation

/// One talk and what came of it (`Said` in src/components/voice/useSpeak.ts): the tasks it has put in the list, and where
/// the next one goes. It goes on by itself until all of it is there, whatever its screen does, and the next talk can begin
/// meanwhile. What it means for the screen, the list on show and the messages is `SpeakModel`'s.
@MainActor
final class Said {
    /// A task of the talk. `asked`: how it was when the server last read the list, so that what the person has changed by
    /// hand since then stays as they left it. `gone`: taken out of the list again, by the talk or with it.
    private struct Entry {
        let id: String
        var asked: TaskDraft
        /// The day the talk put it on.
        var date: DayKey
        var gone = false

        init(id: String, _ draft: TaskDraft) {
            self.id = id
            asked = draft
            date = draft.date
        }
    }

    /// The day of a task said without one, and the list it is spoken into.
    let day: DayKey
    let talk: Talk
    /// The person has finished with it: nothing more comes from its microphone, or its box.
    var over = false
    /// Done was pressed: what was said last may still be on its way out of the microphone.
    var done = false
    /// What of it was typed.
    var typed = ""
    /// Why it had to stop halfway, for today.
    var why: AIFailure?
    /// Something is to be said about it, once the screen of another talk has gone.
    var untold = false
    /// Takes all of it back. (The store keeps the last few steps; this one goes with them.)
    weak var undo: TaskStore.UndoStep?

    private weak var speak: SpeakModel?
    private let store: TaskStore
    /// The person's own words (their latest tasks), for the speech model to hear better by.
    private let context: String
    /// Said in focus: what is added waits at the end of its day, like a thought jotted down there.
    private let last: Bool
    private var entries: [Entry] = []
    /// Where the last task said for each day went: the next one goes right under it.
    private var places: [DayKey: Double] = [:]

    init(_ speak: SpeakModel, store: TaskStore, talk: Talk, day: DayKey, context: String, last: Bool) {
        self.speak = speak
        self.store = store
        self.talk = talk
        self.day = day
        self.context = context
        self.last = last
        talk.host = self
    }

    /// Its tasks in the list now, in the order they were said.
    var alive: [TaskItem] {
        entries.compactMap { $0.gone ? nil : store.task($0.id) }
    }

    /// Whether anything has come of it at all, whatever became of it since.
    var made: Bool { !entries.isEmpty }

    /// All of it is in the list, or can't get there for now.
    var ready: Bool { talk.closed || talk.stuck != nil }

    /// Something of it is still to reach the server, and can.
    var unfinished: Bool { !ready && (talk.pending || (done && !over)) }

    /// Whether a task is where the talk put it. (One the person has sent to another day is there already.)
    func put(_ task: TaskItem) -> Bool {
        entries.contains { $0.id == task.id && $0.date == task.date }
    }

    // MARK: Its tasks in the store

    /// A new task, in its place; answers its id.
    func create(_ task: TaskDraft) -> String {
        let id = store.create(title: task.title, notes: task.notes, date: task.date, position: place(on: task.date)).id
        entries.append(Entry(id: id, task))
        return id
    }

    /// The task as it is now, if the talk may still change it: what the person has changed by hand since the server read
    /// the list stays as they left it.
    func untouched(_ id: String) -> TaskItem? {
        guard let entry = entries.first(where: { $0.id == id && !$0.gone }), let task = store.task(id),
              task.title == entry.asked.title, task.notes == entry.asked.notes, task.date == entry.asked.date else { return nil }
        return task
    }

    func correct(_ id: String, to task: TaskDraft) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        let moves = store.task(id)?.date != task.date
        entries[i].asked = task
        entries[i].date = task.date
        store.edit(id, TaskPatch(title: task.title, notes: task.notes, date: task.date, position: moves ? place(on: task.date) : nil))
    }

    /// Takes tasks out of the list again.
    func takeOut(_ ids: [String]) {
        for i in entries.indices where ids.contains(entries[i].id) { entries[i].gone = true }
        for id in ids { store.remove(id) }
    }

    /// The same tasks are there after all.
    func putBack(_ tasks: [TaskItem]) {
        for task in tasks { store.restore(task) }
        for i in entries.indices where tasks.contains(where: { $0.id == entries[i].id }) { entries[i].gone = false }
    }

    /// The next place on a day: its top (its end, in focus) for the first task, right under the one before for the rest.
    private func place(on date: DayKey) -> Double {
        let open = store.openInOrder(on: date)
        let place = places[date].map { $0 + 1 }
            ?? (last ? TaskSorting.placeBetween(open.last, nil) : TaskSorting.placeBetween(nil, open.first))
        places[date] = place
        return place
    }
}

// MARK: - What the talk asks and tells

extension Said: TalkHost {
    var online: Bool { speak?.online ?? true }

    func about() -> SpeakAsk {
        SpeakAsk(today: speak?.today ?? day, weekStart: speak?.prefs.weekStart ?? 1, day: day, context: context)
    }

    func list() -> [MadeTask] {
        entries.indices.compactMap { i in
            guard !entries[i].gone, let task = store.task(entries[i].id) else { return nil }
            // (a title being written right now may be empty for a moment)
            entries[i].asked = TaskDraft(title: task.title.isEmpty ? entries[i].asked.title : task.title, notes: task.notes, date: task.date)
            return MadeTask(id: task.id, draft: entries[i].asked)
        }
    }

    func add(_ task: TaskDraft) { speak?.add(task, to: self) }
    func change(_ id: String, to task: TaskDraft) { speak?.change(id, to: task, of: self) }
    func remove(_ id: String) { speak?.remove(id, of: self) }
    func left(_ tokens: Int) { AIOffer.shared.left(tokens) }
    func waiting(_ yes: Bool) { speak?.changed() }
    func fail(_ why: AIFailure?) { speak?.fail(why, of: self) }
    func end() { speak?.ended(self) }
    func signedOut() { speak?.signedOut() }
    func heard(_ n: Int, _ text: String) { speak?.heard(n, text, of: self) }
}
