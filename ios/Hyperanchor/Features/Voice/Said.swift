import Foundation

/// One talk and what came of it (`Said` in src/components/voice/useSpeak.ts): the tasks it has put in the list, and where
/// the next one goes. It goes on by itself until all of it is there, whatever its screen does, and the next talk can begin
/// meanwhile. What it means for the screen, the list on show and the messages is `SpeakModel`'s.
///
/// Its tasks are there the moment they are said, as this device understood them; a second or two later the server may put some of
/// them right (`Talk`).
@MainActor
final class Said {
    /// A task of the talk. `asked`: how the talk left it, or how it was when the server last read the list, so that what the person has
    /// changed by hand since then stays as they left it. `gone`: taken out of the list again, by the talk or with it.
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
    /// What was said about it at the foot of the window.
    var told: (toast: UUID?, message: String)?
    /// What the server has put right while its tasks were on their way into sight: done once they are there. (Nil: taken out.)
    var later: [(id: String, task: TaskDraft?)] = []
    /// Takes all of it back. (The store keeps the last few steps; this one goes with them.)
    weak var undo: TaskStore.UndoStep?

    private weak var speak: SpeakModel?
    private let store: TaskStore
    /// The person's own words (their latest tasks), for the speech model to hear better by.
    private let context: String
    /// Said in focus: what is added waits at the end of its day, like a thought jotted down there.
    private let last: Bool
    let reads: Bool
    private var entries: [Entry] = []
    /// The other days of a task that was taken out, for when it comes back.
    private var days: [String: [TaskItem]] = [:]
    /// Where the last task said for each day went: the next one goes right under it.
    private var places: [DayKey: Double] = [:]

    /// `reads`: this device reads the words by itself as well.
    init(_ speak: SpeakModel, store: TaskStore, talk: Talk, day: DayKey, context: String, last: Bool, reads: Bool = true) {
        self.speak = speak
        self.store = store
        self.talk = talk
        self.day = day
        self.context = context
        self.last = last
        self.reads = reads
        talk.host = self
    }

    /// Its tasks in the list now, in the order they were said.
    var alive: [TaskItem] {
        entries.compactMap { $0.gone ? nil : store.task($0.id) }
    }

    /// Whether anything has come of it at all, whatever became of it since.
    var made: Bool { !entries.isEmpty }

    /// All of it is in the list (the server may still put some of it right), or can't get there for now.
    var ready: Bool { talk.closed || talk.stuck != nil || (over && !talk.pending) }

    /// Something of it is still to reach the server, and can.
    var unfinished: Bool { !talk.closed && talk.stuck == nil && (talk.working || (done && !over)) }

    /// Whether a task is where the talk put it. (One the person has sent to another day is there already.)
    func put(_ task: TaskItem) -> Bool {
        entries.contains { $0.id == task.id && $0.date == task.date }
    }

    // MARK: Its tasks in the store

    /// A new task, in its place: before `next` among the ones said, or after them. Answers its id.
    func create(_ said: TaskDraft, before next: String? = nil) -> String {
        // ("Work out every day for a month": said once, it is on all of those days.)
        var task = said
        if let rhythm = Rhythm.read(said.title) {
            (task.title, store.repeats) = (rhythm.title, rhythm)
        } else if let rhythm = Rhythm.read(said.notes) {
            (task.notes, store.repeats) = (rhythm.rest, rhythm)
        }
        let i = next.flatMap { id in entries.firstIndex { $0.id == id } } ?? entries.count
        let made = store.create(title: task.title, notes: task.notes, date: task.date, position: place(on: task.date, among: i))
        task.date = made.date
        entries.insert(Entry(id: made.id, task), at: i)
        return made.id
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
        store.edit(id, TaskPatch(title: task.title, notes: task.notes, date: task.date, position: moves ? place(on: task.date, among: i + 1) : nil))
    }

    /// Takes tasks out of the list again.
    func takeOut(_ ids: [String]) {
        for i in entries.indices where ids.contains(entries[i].id) { entries[i].gone = true }
        for id in ids {
            // (with the rest of its days, where it was for many)
            for other in store.besides(id).dropFirst() { if let task = store.remove(other) { days[id, default: []].append(task) } }
            store.remove(id)
        }
    }

    /// The same tasks are there after all.
    func putBack(_ tasks: [TaskItem]) {
        for task in tasks { ([task] + (days.removeValue(forKey: task.id) ?? [])).forEach(store.restore) }
        for i in entries.indices where tasks.contains(where: { $0.id == entries[i].id }) { entries[i].gone = false }
    }

    /// The next place on a day: its top (its end, in focus) for the first task, right under the one before for the rest. `i`: its number
    /// among all that was said; one said before another of that day stands right over it.
    private func place(on date: DayKey, among i: Int) -> Double {
        let open = store.openInOrder(on: date)
        if let next = entries[i...].first(where: { !$0.gone && $0.date == date }), let at = open.firstIndex(where: { $0.id == next.id }) {
            return TaskSorting.placeBetween(at > 0 ? open[at - 1] : nil, open[at])
        }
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
        entries.compactMap { entry in
            guard !entry.gone, let task = store.task(entry.id) else { return nil }
            if let change = later.last(where: { $0.id == entry.id }) { return change.task.map { MadeTask(id: entry.id, draft: $0) } }
            // (a title being written right now may be empty for a moment)
            return MadeTask(id: task.id, draft: TaskDraft(title: task.title.isEmpty ? entry.asked.title : task.title, notes: task.notes, date: task.date))
        }
    }

    func asks(with ids: [String]) {
        let now = Dictionary(list().map { ($0.id, $0.draft) }, uniquingKeysWith: { $1 })
        for i in entries.indices where ids.contains(entries[i].id) && !later.contains(where: { $0.id == entries[i].id }) {
            if let draft = now[entries[i].id] { entries[i].asked = draft }
        }
    }

    func add(_ task: TaskDraft, before next: String?) -> String { speak?.add(task, before: next, to: self) ?? "" }
    func change(_ id: String, to task: TaskDraft) { speak?.change(id, to: task, of: self) }
    func remove(_ id: String) { speak?.remove(id, of: self) }
    func left(_ tokens: Int) { AIOffer.shared.left(tokens) }
    func waiting(_ yes: Bool) { speak?.changed() }
    func fail(_ why: AIFailure?) { speak?.fail(why, of: self) }
    func end() { speak?.ended(self) }
    func signedOut() { speak?.signedOut() }
    func heard(_ n: Int, _ text: String) { speak?.heard(n, text, of: self) }
}
