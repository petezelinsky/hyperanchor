import Foundation
import Observation

/// A change waiting to reach the server. Kept on disk, so nothing is lost offline or when the app quits.
struct PendingOperation: Codable, Sendable, Identifiable {
    enum Kind: Codable, Sendable {
        case create(TaskItem)
        case update(TaskPatch)
        case delete
        /// A task that takes up a step the AI suggested for a goal: the server marks the step added along with it.
        case createStep(TaskItem, stepId: String)
        /// Such a task taken back (Undo): the step is on offer again.
        case deleteStep
    }

    var id = UUID()
    let taskID: String
    var kind: Kind
    /// The task's title when the change was made, for "Couldn’t save “Gym”." (missing in queues saved before it was kept).
    var title: String?

    var isCreate: Bool {
        switch kind {
        case .create, .createStep: true
        default: false
        }
    }
}

/// Why saving has stopped for now: no connection, or a server that can't take changes at the moment. Either way the
/// changes wait and go out by themselves (the web's `Trouble`).
enum SyncTrouble: Sendable {
    case offline, error
}

/// The app's copy of the tasks — the iOS counterpart of the web's `useTasks`.
///
/// Local state is authoritative while editing: changes apply at once, requests for the same task go out
/// strictly in order (different tasks' side by side), and typing is batched into a save after 600 ms of quiet. While a
/// task has unsaved changes, data from the server doesn't overwrite it; nor does an answer asked for before a change was
/// saved. Changes made offline, or while the server can't take them, wait in a queue on disk and go out by themselves
/// (tried again a little later each time, at once when the connection is back). Only the server's own refusal ends a
/// change: it is let go, with a message, and the loaded ranges reload.
@MainActor
@Observable
final class TaskStore {
    static let saveDelay: Duration = .milliseconds(600)
    /// How many tasks' changes are on their way at once.
    private static let atOnce = 6

    /// Every task the app knows about, by id. Change it only through `put`, `drop` and `replaceAll`,
    /// which keep `index` in step.
    private(set) var tasks: [String: TaskItem] = [:]

    /// Tasks per day, in the order they were added.
    private(set) var index: [DayKey: [TaskItem]] = [:]
    /// The days the server has told of at one time or another: this device has their tasks, if not the latest changes.
    private var known: [ClosedRange<DayKey>] = []
    /// What was left open on earlier days has been read, now or at another time (every launch asks for it).
    private(set) var knowsEarlier = false
    /// The person's first day with a task, as the server last said.
    private var first: DayKey?
    /// Why saving has stopped, while it has.
    private(set) var trouble: SyncTrouble?
    /// Whether the last request reached the server.
    var isOnline: Bool { trouble != .offline }
    /// Changes not yet on the server.
    private(set) var pendingCount = 0

    /// Shown to the person (as a toast), with a way to try again when there is one.
    @ObservationIgnored var onError: ((String, (@MainActor () -> Void)?) -> Void)?
    /// The server rejected the token.
    @ObservationIgnored var onUnauthorized: (() -> Void)?
    /// Tasks were loaded or added (Claude's size guesses look for ones without a size).
    @ObservationIgnored var onTasksChanged: (() -> Void)?
    /// Any task changed at all, here or on the server (what the phone says by itself goes by them).
    @ObservationIgnored var onAnyChange: (() -> Void)?
    /// A task was written, or said, here.
    @ObservationIgnored var onCreated: ((TaskItem) -> Void)?

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let cache: TaskCache?
    @ObservationIgnored private var outbox: [PendingOperation] = [] {
        didSet { if pendingCount != outbox.count { pendingCount = outbox.count } }
    }
    @ObservationIgnored private var drafts: [String: TaskPatch] = [:]
    @ObservationIgnored private var draftTimers: [String: Task<Void, Never>] = [:]
    /// Recently loaded ranges, the one asked for last at the end: re-fetched after a failure or when the app comes back.
    @ObservationIgnored private var ranges: [ClosedRange<DayKey>] = []
    /// The day whose earlier tasks were asked for: they are re-fetched too.
    @ObservationIgnored private var earlierAsked: DayKey?
    /// The reads on their way. They are the store's own: a page that goes away doesn't stop its read, and whoever asks
    /// for the same waits for the one that runs.
    @ObservationIgnored private var reads: [Read: Task<Void, Never>] = [:]
    /// How many changes the server has confirmed, and each task's latest among them. A read that was on its way
    /// meanwhile may show the task as it was before, so what is here stays.
    @ObservationIgnored private var confirmed = 0
    @ObservationIgnored private var confirmedAt: [String: Int] = [:]
    /// The tasks with a change on its way.
    @ObservationIgnored private var inFlight: Set<String> = []
    /// Changes the server may have already, though no answer came: the ones sent once, and the ones from an earlier run.
    /// Nothing is folded into them.
    @ObservationIgnored private var tried: Set<UUID> = []
    /// What was under way before everything was forgotten (`stop`) has no say any more.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var retryDelay: Duration = .seconds(2)
    /// Saving has stopped until the next try (offline, or the server's trouble).
    @ObservationIgnored private var paused = false
    /// Nothing goes out and nothing is tried again while everything is being erased.
    @ObservationIgnored private var held = false
    @ObservationIgnored private var lastCreated = Date.distantPast

    init(backend: Backend, cache: TaskCache?) {
        self.backend = backend
        self.cache = cache
        if let saved = cache?.load() {
            tasks = Dictionary(saved.tasks.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
            index = Self.makeIndex(tasks)
            known = saved.known ?? []
            knowsEarlier = !known.isEmpty
            first = saved.first
            outbox = saved.outbox
            tried = Set(outbox.map(\.id))
            pendingCount = outbox.count
        }
    }

    // MARK: Reading

    /// The day's tasks in the order they were added.
    func tasks(on day: DayKey) -> [TaskItem] { index[day] ?? [] }

    func task(_ id: String) -> TaskItem? { tasks[id] }

    /// The person's first day with a task (the server's, or an earlier one written since; nil: none is known).
    var firstDay: DayKey? { [first, index.keys.min()].compactMap(\.self).min() }

    /// How far back Analytics' arrows go: to the first day, or today for a person without one. Nil: any day, until the
    /// server has said which it is.
    func earliest(_ today: DayKey) -> DayKey? { known.isEmpty ? nil : firstDay ?? today }

    /// Whether this device has the tasks of all these days.
    func knows(_ range: ClosedRange<DayKey>) -> Bool {
        known.contains { $0.contains(range.lowerBound) && $0.contains(range.upperBound) }
    }

    /// Open tasks from `range`, oldest day first.
    func openTasks(in range: ClosedRange<DayKey>) -> [TaskItem] {
        stride(from: range.lowerBound.ordinal, through: range.upperBound.ordinal, by: 1)
            .flatMap { tasks(on: DayKey(ordinal: $0)).filter { !$0.done } }
    }

    private static func makeIndex(_ tasks: [String: TaskItem]) -> [DayKey: [TaskItem]] {
        var index = Dictionary(grouping: tasks.values, by: \.date)
        for (day, list) in index { index[day] = list.sorted(by: TaskSorting.addedBefore) }
        return index
    }

    /// Adds or updates one task; only its day(s) in the index change.
    private func put(_ task: TaskItem) {
        let old = tasks[task.id]
        tasks[task.id] = task
        onAnyChange?()
        if let old, old.date == task.date, old.createdAt == task.createdAt,
           let i = index[task.date]?.firstIndex(where: { $0.id == task.id }) {
            index[task.date]![i] = task
            return
        }
        if let old { removeFromIndex(old) }
        var list = index[task.date] ?? []
        let at = list.firstIndex { TaskSorting.addedBefore(task, $0) } ?? list.count
        list.insert(task, at: at)
        index[task.date] = list
    }

    private func drop(_ id: String) -> TaskItem? {
        guard let old = tasks.removeValue(forKey: id) else { return nil }
        removeFromIndex(old)
        onAnyChange?()
        return old
    }

    private func removeFromIndex(_ task: TaskItem) {
        index[task.date]?.removeAll { $0.id == task.id }
        if index[task.date]?.isEmpty == true { index[task.date] = nil }
    }

    private func replaceAll(_ next: [String: TaskItem]) {
        tasks = next
        index = Self.makeIndex(next)
        onTasksChanged?()
        onAnyChange?()
    }

    // MARK: Loading

    private enum Read: Hashable {
        case days(ClosedRange<DayKey>)
        case earlier(before: DayKey)
    }

    /// Fetches `range` from the server and merges it in: tasks with unsaved changes keep their local state.
    func load(_ range: ClosedRange<DayKey>) async {
        ranges.removeAll { $0 == range }
        ranges.append(range)
        if ranges.count > 6 { ranges.removeFirst(ranges.count - 6) }
        await read(.days(range))
    }

    /// Fetches `range` once, behind what is on screen: not if this device has those days already.
    func learn(_ range: ClosedRange<DayKey>) async {
        if !knows(range) { await read(.days(range)) }
    }

    /// Re-fetches everything loaded recently (coming back to the app, the connection returning): the page on screen and
    /// the tasks from earlier days first, then the rest side by side, without the ranges that lie within another.
    func refresh() async {
        sync()
        guard let shown = ranges.last else { return }
        async let first: Void = read(.days(shown))
        if let earlierAsked { await read(.earlier(before: earlierAsked)) }
        await first
        let rest = ranges.filter { range in
            range != shown && !ranges.contains { $0 != range && $0.lowerBound <= range.lowerBound && $0.upperBound >= range.upperBound }
        }
        await withTaskGroup(of: Void.self) { group in
            for range in rest { group.addTask { await self.read(.days(range)) } }
        }
    }

    private func read(_ what: Read) async {
        if let running = reads[what] { return await running.value }
        let task = Task { [weak self, epoch] in
            guard let self else { return }
            await self.fetch(what)
            if self.epoch == epoch { self.reads[what] = nil }
        }
        reads[what] = task
        await task.value
    }

    /// `known`, with `range`: days in one piece, however many answers they came in.
    private func know(_ range: ClosedRange<DayKey>) {
        let beside = range.lowerBound.adding(days: -1)...range.upperBound.adding(days: 1)
        let touching = known.filter { $0.overlaps(beside) } + [range]
        known.removeAll { $0.overlaps(beside) }
        known.append(touching.map(\.lowerBound).min()!...touching.map(\.upperBound).max()!)
    }

    private func fetch(_ what: Read) async {
        let mark = confirmed, asked = epoch
        do {
            var fetched: [TaskItem], first: DayKey?
            switch what {
            case .days(let range): (fetched, first) = try await backend.fetchTasks(from: range.lowerBound, to: range.upperBound)
            case .earlier(let day): fetched = try await backend.fetchOpenTasks(before: day)
            }
            guard asked == epoch else { return }
            let mine = newer(than: mark)
            var next = tasks
            switch what {
            case .days(let range):
                if first != self.first || !knows(range) {
                    self.first = first
                    know(range)
                    saveSoon()
                }
                for t in tasks.values where range.contains(t.date) && !mine.contains(t.id) { next[t.id] = nil }
            case .earlier(let day):
                if !knowsEarlier { knowsEarlier = true }
                // Open tasks the app had from those days that the server no longer lists open (done or deleted elsewhere)
                // are dropped until their day is loaded again.
                if fetched.count < 500 {
                    for t in tasks.values where t.date < day && !t.done && !mine.contains(t.id) { next[t.id] = nil }
                }
            }
            for t in fetched where !mine.contains(t.id) { next[t.id] = t }
            if next != tasks {
                replaceAll(next)
                saveSoon()
            }
            gotThrough()
            // (Changes from an earlier run may still wait for their first try.)
            sync()
        } catch {
            guard asked == epoch else { return }
            switch error {
            case APIError.offline: fail(.offline)
            case APIError.unauthorized: refused()
            case _ where error.isCancellation: break
            default:
                // (Without the earlier days' tasks the list simply stays as it was; the day's own are unaffected.)
                if case .days = what {
                    onError?(tr("Couldn’t load your tasks.")) { [weak self] in Task { await self?.read(what) } }
                }
            }
        }
    }

    /// The tasks that are newer here than in an answer asked for at `mark`: changes wait to be saved, or were saved since.
    private func newer(than mark: Int) -> Set<String> {
        waitingIDs.union(confirmedAt.lazy.filter { $0.value > mark }.map(\.key))
    }

    /// The server has `id` as it is here now.
    private func confirm(_ id: String) {
        confirmed += 1
        confirmedAt[id] = confirmed
    }

    private func isBusy(_ id: String) -> Bool {
        drafts[id] != nil || outbox.contains { $0.taskID == id }
    }

    // MARK: Changing

    /// The next task that is written is for many days: its words said so (`Rhythm`). It is the first of them.
    @ObservationIgnored var repeats: Rhythm?
    /// And a step towards this goal: it was chosen for it (`GoalStrip`).
    @ObservationIgnored var towards: String?
    /// The last day of a run was ticked in a list: the goal it led to is reached.
    @ObservationIgnored var onRunDone: ((Run) -> Void)?
    /// The days ahead of a run were taken off (or, false, are back again): its goal isn't due at their end any more.
    @ObservationIgnored var onRunGiven: ((Run, Bool) -> Void)?
    /// The days that were ahead of a goal reached before its last one (`restDays`).
    @ObservationIgnored var resting: [String: [TaskItem]] = [:]

    /// Adds a task and returns it. `position` places it in the day's manual order (nil: the end, by its creation time
    /// here; the server's own may differ, since several tasks reach it side by side).
    /// `size` comes with who gave it: the person's pick, or Claude's guess (`sizeBy: .ai`).
    @discardableResult
    func create(id: String? = nil, title: String, notes: String = "", date: DayKey, done: Bool = false, position: Double? = nil, goalId: String? = nil,
                size: TaskSize? = nil, sizeBy: SizeBy = .me, split: [SplitPart]? = nil, stepId: String? = nil) -> TaskItem {
        let goalId = goalId ?? towards
        if id == nil, !done, let rhythm = repeats {
            repeats = nil
            let first = begin(rhythm, title, notes: notes, size: size, sizeBy: sizeBy, goalId: goalId, from: date, position: position).first
            if let first { return first }
        }
        // Strictly increasing, so tasks added in quick succession keep their order.
        let instant = max(Date.now, lastCreated.addingTimeInterval(0.001))
        lastCreated = instant
        let now = TaskItem.timestamp(instant)
        let task = TaskItem(id: id ?? TaskItem.newID(), date: date, title: title, notes: notes, done: done,
                            position: position ?? TaskSorting.milliseconds(now), goalId: goalId,
                            size: size, sizeBy: sizeBy, split: (size?.rawValue ?? -1) >= Parts.splitFrom.rawValue ? split : nil,
                            createdAt: now, updatedAt: now)
        put(task)
        enqueue(task.id, stepId.map { .createStep(task, stepId: $0) } ?? .create(task), title: task.title)
        if size == nil { onTasksChanged?() }
        onCreated?(task)
        return task
    }

    /// Applies `patch` locally and saves it — now, or after 600 ms without further changes (typing).
    func edit(_ id: String, _ patch: TaskPatch, debounce: Bool = false) {
        guard let task = tasks[id], !patch.isEmpty else { return }
        var updated = patch.applied(to: task)
        if updated != task {
            // (Changed now: what was done last is known before the server says so.)
            updated.updatedAt = TaskItem.timestamp()
            put(updated)
        }
        drafts[id] = (drafts[id] ?? TaskPatch()).merged(with: patch)
        if debounce {
            draftTimers[id]?.cancel()
            draftTimers[id] = Task { [weak self] in
                try? await Task.sleep(for: Self.saveDelay)
                guard !Task.isCancelled else { return }
                self?.flush(id)
            }
        } else {
            flush(id)
        }
    }

    /// Sends a task's unsaved typing now. A title left empty is only shown (a task has its words): it waits here until it
    /// has words again, which the end of its edit sees to, and what the server sends leaves the field alone meanwhile.
    func flush(_ id: String) {
        draftTimers.removeValue(forKey: id)?.cancel()
        guard var patch = drafts.removeValue(forKey: id) else { return }
        if let title = patch.title, title.allSatisfy(\.isWhitespace) {
            drafts[id] = TaskPatch(title: title)
            patch.title = nil
        }
        guard !patch.isEmpty else { return }
        enqueue(id, .update(patch), title: tasks[id]?.title)
    }

    /// Sends all unsaved typing and sees everything written to disk (the app is going to the background).
    func flushAll() {
        putDraftsInLine()
        saveNow()
        cache?.finish()
    }

    func move(_ id: String, to date: DayKey) { edit(id, TaskPatch(date: date)) }

    func setDone(_ id: String, _ done: Bool) { edit(id, TaskPatch(done: done)) }

    /// Deletes a task; returns it for undo.
    @discardableResult
    func remove(_ id: String) -> TaskItem? {
        draftTimers.removeValue(forKey: id)?.cancel()
        drafts[id] = nil
        guard let task = drop(id) else { return nil }
        enqueue(id, .delete, title: task.title)
        return task
    }

    /// Puts a deleted task back (undo), keeping its id and its place: the server gives it a new creation time, which it
    /// would sort by if it had never been moved.
    func restore(_ deleted: TaskItem) {
        var task = deleted
        task.position = TaskSorting.place(of: deleted)
        put(task)
        enqueue(task.id, .create(task), title: task.title)
    }

    /// Forgets everything, here and on disk (signing out, erasing the data, deleting the account); what the pages have
    /// asked for stays known, so they go on being refreshed. `keepingUnsent`: the changes still waiting stay on disk with
    /// their tasks, for this account's next visit.
    func reset(keepingUnsent: Bool = false) {
        if keepingUnsent { putDraftsInLine() }
        let waiting = waitingIDs
        if keepingUnsent, !outbox.isEmpty {
            cache?.save(KeptTasks(tasks: tasks.values.filter { waiting.contains($0.id) }, outbox: outbox))
        } else {
            cache?.clear()
        }
        stop()
        for timer in draftTimers.values { timer.cancel() }
        draftTimers = [:]
        drafts = [:]
        outbox = []
        tried = []
        confirmedAt = [:]
        known = []
        knowsEarlier = false
        first = nil
        trouble = nil
        paused = false
        held = false
        undos = []
        undoCount = 0
        resting = [:]
        replaceAll([:])
        cache?.finish()
    }

    /// The session is over: everything written here goes to the disk, the last typing too, and nothing goes out any more
    /// (the same account signing in again finds it).
    func close() {
        paused = true
        putDraftsInLine()
        saveNow()
        cache?.finish()
        stop()
    }

    /// Holds saving back while everything is being erased, and waits for the requests on their way: one arriving after
    /// the erasing would bring its task back.
    func hold() async {
        held = true
        putDraftsInLine()
        await syncTask?.value
    }

    /// …and lets it go on, when the erasing didn't work out. Everything is read again: a try that came due meanwhile was
    /// skipped, and the server may have erased it all with only its answer lost.
    func release() {
        held = false
        resume()
        Task { await refresh() }
    }

    /// Cancels what is under way.
    private func stop() {
        epoch += 1
        syncTask?.cancel()
        retryTask?.cancel()
        saveTask?.cancel()
        for read in reads.values { read.cancel() }
        syncTask = nil
        retryTask = nil
        saveTask = nil
        reads = [:]
        inFlight = []
        retryDelay = .seconds(2)
    }

    private func putDraftsInLine() {
        for id in Array(drafts.keys) { flush(id) }
    }

    // MARK: Earlier days

    /// Every task still open before `day` that the app knows about, most recent day first, newest first within a day:
    /// what Today offers to bring along ("From earlier days"). A day missed of a run isn't among them: it goes to the end of
    /// the run by itself (`settleRuns`), and only the rent, once a month, waits (`waits`).
    func openBefore(_ day: DayKey) -> [TaskItem] {
        tasks.values.filter { !$0.done && $0.date < day && (Run.Mark($0.id) == nil || waits($0, before: day)) }
            .sorted { $0.date != $1.date ? $0.date > $1.date : !TaskSorting.addedBefore($0, $1) }
    }

    /// Fetches every task left open before `today` (however old).
    func loadEarlier(before today: DayKey) async {
        earlierAsked = today
        await read(.earlier(before: today))
    }

    // MARK: Manual order

    /// A day's open tasks in the person's own order, without `excluding`.
    func openInOrder(on day: DayKey, excluding: String? = nil) -> [TaskItem] {
        TaskSorting.inOrder(tasks(on: day).filter { !$0.done && $0.id != excluding })
    }

    /// The position that puts a task at `index` of `list` (a day's open tasks without it). Splitting the same gap over
    /// and over eventually leaves no number in between; then the day is renumbered, in its order, to make room again.
    func position(at index: Int, in list: [TaskItem]) -> Double {
        let before = index > 0 && index - 1 < list.count ? list[index - 1] : nil
        let after = index < list.count ? list[index] : nil
        let p = TaskSorting.placeBetween(before, after)
        if before == nil || after == nil || (p > TaskSorting.place(of: before!) && p < TaskSorting.place(of: after!)) { return p }
        let base = TaskSorting.place(of: list[0])
        for (i, t) in list.enumerated() { edit(t.id, TaskPatch(position: base + Double(i) * 1024)) }
        return base + (Double(index) - 0.5) * 1024
    }

    /// A new task written at the top of its day's open tasks, after `after` (the one written just before it), so a run
    /// of new tasks lands in the order written.
    @discardableResult
    func createAtTop(title: String, notes: String = "", date: DayKey, after: String? = nil, goalId: String? = nil, size: TaskSize? = nil,
                     sizeBy: SizeBy = .me, split: [SplitPart]? = nil, stepId: String? = nil) -> TaskItem {
        create(title: title, notes: notes, date: date, position: top(of: openInOrder(on: date), after: after), goalId: goalId, size: size,
               sizeBy: sizeBy, split: split, stepId: stepId)
    }

    /// The position at the top of a day's open tasks (`open`), or right after one of them.
    private func top(of open: [TaskItem], after: String?) -> Double {
        let at = after.flatMap { id in open.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        // Right behind the one before it: that leaves room for the many that may follow (halving the gap each time would
        // use it up after some twenty).
        let above = at > 0 ? TaskSorting.place(of: open[at - 1]) + 1 : nil
        let below = at < open.count ? TaskSorting.place(of: open[at]) : .infinity
        return above.flatMap { $0 < below ? $0 : nil } ?? position(at: at, in: open)
    }

    /// The way back after a task changed place: to its old day, at its old place among that day's open tasks. (Its old
    /// position may mean something else by then: a day is renumbered when its gaps run out.)
    private func placeBack(_ task: TaskItem) -> @MainActor () -> Bool {
        let index = openInOrder(on: task.date).firstIndex { $0.id == task.id }
        return { [weak self] in
            guard let self, self.tasks[task.id] != nil else { return false }
            let rest = self.openInOrder(on: task.date, excluding: task.id)
            let position = index.map { self.position(at: min($0, rest.count), in: rest) } ?? TaskSorting.place(of: task)
            self.edit(task.id, TaskPatch(date: task.date, position: position))
            return true
        }
    }

    /// A task dropped (or nudged) into `index` of `date`'s open tasks; nil index: the end of another day.
    /// Returns the message for a toast when it went to another day.
    @discardableResult
    func place(_ id: String, on date: DayKey, at index: Int?, today: DayKey) -> Notice? {
        guard let task = tasks[id] else { return nil }
        let list = openInOrder(on: date, excluding: id)
        let position: Double? = index.map { self.position(at: $0, in: list) } ?? (date != task.date ? TaskSorting.placeBetween(list.last, nil) : task.position)
        if date == task.date && position == task.position { return nil }
        let back = placeBack(task)
        edit(id, TaskPatch(date: date, position: position))
        if date == task.date {
            remember(tr("Order restored"), back)
            return nil
        }
        let step = remember(tr("Moved back to {day}", ["day": Self.dayLabel(task.date, today: today)]), back)
        return Notice(message: tr("Moved to {day}", ["day": Self.dayLabel(date, today: today)]), undo: step)
    }

    /// ⌥↑ / ⌥↓ (and the menu's Move up / Move down): one place up or down the day, in the person's own order.
    func nudge(_ id: String, by direction: Int) {
        guard let task = tasks[id], !task.done else { return }
        let list = openInOrder(on: task.date)
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let j = i + direction
        guard j >= 0, j < list.count else { return }
        let back = placeBack(task)
        edit(id, TaskPatch(position: position(at: j, in: list.filter { $0.id != id })))
        remember(tr("Order restored"), back)
    }

    // MARK: Actions (each one can be taken back)

    /// A message for the toast, and the step its Undo takes back.
    struct Notice {
        let message: String
        let undo: UndoStep?
        /// The (first) task that has just been added.
        var added: String?
    }

    /// A task's title as a message quotes it: a long one is cut, so the sentence around it is read to its end (`quoted` on
    /// the web).
    nonisolated static func quoted(_ title: String) -> String {
        guard title.isLonger(than: 60) else { return title }
        var words = title.cut(to: 58)
        while words.last?.isWhitespace == true { words.removeLast() }
        return words + "…"
    }

    /// "today", "tomorrow", "yesterday" or "Thu, Nov 12", as it stands in a sentence (`dayLabel` on the web).
    static func dayLabel(_ day: DayKey, today: DayKey) -> String {
        Dates.relative(day, today: today)?.lowercased() ?? Dates.midSentence(Dates.medium(day))
    }

    /// Ticks a task, or opens it again; the step that takes it back.
    @discardableResult
    func toggle(_ id: String) -> UndoStep? {
        guard let task = tasks[id] else { return nil }
        setDone(id, !task.done)
        let step = remember(task.done ? tr("“{title}” is done again", ["title": Self.quoted(task.title)]) : tr("“{title}” is open again", ["title": Self.quoted(task.title)])) { [weak self] in
            guard let self, let t = self.tasks[id], t.done != task.done else { return false }
            self.setDone(id, task.done)
            return true
        }
        if !task.done, let run = run(of: task), run.open.isEmpty { onRunDone?(run) }
        return step
    }

    /// Moves a task to another day, to the end of that day's order; Undo puts it back in the place it had.
    func moveTo(_ id: String, _ date: DayKey, today: DayKey) -> Notice? {
        guard let task = tasks[id], task.date != date else { return nil }
        return place(id, on: date, at: nil, today: today)
    }

    /// Deletes a task; Undo puts it back as it was.
    func delete(_ id: String) -> Notice? {
        guard let task = remove(id) else { return nil }
        let step = remember(tr("Restored “{title}”", ["title": Self.quoted(task.title)])) { [weak self] in
            guard let self, self.tasks[id] == nil else { return false }
            self.restore(task)
            return true
        }
        return Notice(message: tr("Deleted “{title}”", ["title": Self.quoted(task.title)]), undo: step)
    }

    /// Brings tasks left open on earlier days to `today`, to its end, in the order they stand in.
    func moveAllToToday(_ ids: [String], today: DayKey) -> Notice? {
        // (One ticked a moment ago is still among them, on its way out: it is done where it was.)
        let list = ids.compactMap { tasks[$0] }.filter { !$0.done }
        guard !list.isEmpty else { return nil }
        let first = TaskSorting.placeBetween(openInOrder(on: today).last, nil)
        for (i, t) in list.enumerated() { edit(t.id, TaskPatch(date: today, position: first + Double(i))) }
        let step = remember(trn(list.count, "Moved back", "Moved {n} tasks back")) { [weak self] in
            guard let self else { return false }
            let back = list.filter { self.tasks[$0.id] != nil }
            for t in back { self.edit(t.id, TaskPatch(date: t.date, position: TaskSorting.place(of: t))) }
            return !back.isEmpty
        }
        return Notice(message: trn(list.count, "Moved {n} task to today", "Moved {n} tasks to today"), undo: step)
    }

    /// Remembers how to take back tasks that were just added, however they came (`rememberAdded` on the web). `gone` is what
    /// Undo then says.
    @discardableResult
    func rememberAdded(_ ids: [String], gone: String? = nil, onUndo: @escaping @MainActor () -> Void = {}) -> UndoStep {
        // (One for many days goes with all of them.)
        let ids = ids.flatMap(besides)
        return remember(gone ?? trn(ids.count, "Task removed", "{n} tasks removed")) { [weak self] in
            guard let self else { return false }
            let left = ids.filter { self.tasks[$0] != nil }
            guard !left.isEmpty else { return false }
            for id in left { self.remove(id) }
            onUndo()
            return true
        }
    }

    /// The end of editing a task's words: remembers the words it had before, for Undo.
    func finishedEditing(_ id: String, before: TaskItem) {
        flush(id)
        guard let t = tasks[id], t.title != before.title || t.notes != before.notes else { return }
        passOn(id, TaskPatch(title: t.title, notes: t.notes))
        remember(tr("Edit undone")) { [weak self] in
            guard let self, self.tasks[id] != nil else { return false }
            let words = TaskPatch(title: before.title, notes: before.notes)
            self.edit(id, words)
            self.passOn(id, words)
            return true
        }
    }

    // MARK: Undo

    /// One action that can be taken back: `run` does it (false when it no longer applies); `done` is what to say after
    /// (`run` may word it: only then does Speak know how many tasks were said).
    final class UndoStep {
        var done: String
        let run: @MainActor () -> Bool
        init(done: String, run: @escaping @MainActor () -> Bool) {
            self.done = done
            self.run = run
        }
    }

    /// The tasks that came from the Roadmap, since the app was opened: one more goes under those that still lead its day, so
    /// several written or moved there in a row stand in that order.
    @ObservationIgnored private var fromMap: Set<String> = []

    /// How many steps can be taken back (the last 20 actions).
    private(set) var undoCount = 0
    @ObservationIgnored private var undos: [UndoStep] = [] {
        didSet { if undoCount != undos.count { undoCount = undos.count } }
    }

    @discardableResult
    func remember(_ done: String, _ run: @escaping @MainActor () -> Bool) -> UndoStep {
        let step = UndoStep(done: done, run: run)
        undos = Array((undos + [step]).suffix(20))
        return step
    }

    /// A toast's own Undo: takes back that step, wherever it is in the list.
    @discardableResult
    func undo(_ step: UndoStep) -> Bool {
        guard let i = undos.firstIndex(where: { $0 === step }) else { return false }
        undos.remove(at: i)
        return step.run()
    }

    /// ⌘Z / shake: takes back the latest action that still applies, and returns what to say.
    func undoLast() -> String? {
        while let step = undos.popLast() {
            if step.run() { return step.done }
        }
        return nil
    }

    // MARK: Sync

    private func enqueue(_ taskID: String, _ kind: PendingOperation.Kind, title: String?) {
        // Fold into the task's last queued change while it has never been sent. (After a try without an answer the server
        // may have it: what comes next goes on its own, or it would be lost.)
        if let i = outbox.lastIndex(where: { $0.taskID == taskID }), !tried.contains(outbox[i].id) {
            if let title { outbox[i].title = title }
            switch (outbox[i].kind, kind) {
            case (.create(let t), .update(let p)):
                outbox[i].kind = .create(p.applied(to: t))
                return afterChange()
            case (.createStep(let t, let stepId), .update(let p)):
                outbox[i].kind = .createStep(p.applied(to: t), stepId: stepId)
                return afterChange()
            case (.createStep, .delete), (.createStep, .deleteStep):
                outbox.remove(at: i) // never reached the server: the step was never taken there
                return afterChange()
            case (.update(let a), .update(let b)):
                outbox[i].kind = .update(a.merged(with: b))
                return afterChange()
            case (.create, .delete), (.create, .deleteStep):
                outbox.remove(at: i) // never reached the server
                return afterChange()
            case (.update, .delete):
                outbox[i].kind = .delete
                return afterChange()
            case (.update, .deleteStep):
                outbox[i].kind = .deleteStep
                return afterChange()
            default:
                break
            }
        }
        outbox.append(PendingOperation(taskID: taskID, kind: kind, title: title))
        afterChange()
    }

    private func afterChange() {
        saveSoon(atOnce: true)
        sync()
    }

    /// Starts sending queued changes, unless that's already happening.
    func sync() {
        guard syncTask == nil, !paused, !held, !outbox.isEmpty else { return }
        syncTask = Task { [weak self, epoch] in
            await self?.drain(started: epoch)
            guard let self, self.epoch == epoch else { return }
            self.syncTask = nil
            self.sync()
        }
    }

    /// Whether changes are going out now.
    var isSending: Bool { syncTask != nil }

    /// The first waiting change of each task with nothing on its way, as many as may still go out.
    private func nextUp() -> [PendingOperation] {
        guard !paused, !held else { return [] }
        var seen = inFlight
        var next: [PendingOperation] = []
        for op in outbox where seen.insert(op.taskID).inserted {
            guard inFlight.count + next.count < Self.atOnce else { break }
            next.append(op)
        }
        return next
    }

    /// Sends what's waiting, oldest first: a task's own changes one after another, several tasks' side by side.
    private func drain(started: Int) async {
        await withTaskGroup(of: (PendingOperation, Result<TaskItem?, Error>).self) { group in
            while started == epoch {
                for op in nextUp() {
                    inFlight.insert(op.taskID)
                    tried.insert(op.id)
                    group.addTask { [backend] in
                        do { return (op, .success(try await Self.send(op, to: backend))) } catch { return (op, .failure(error)) }
                    }
                }
                guard let (op, answer) = await group.next(), started == epoch else { return }
                inFlight.remove(op.taskID)
                settle(op, answer)
            }
        }
        // Everything went out: whatever the trouble was, it's over.
        if started == epoch, !paused, outbox.isEmpty, trouble != nil {
            trouble = nil
            retryDelay = .seconds(2)
        }
    }

    /// One change's request; the task as the server made it when that may differ from what is here (its parts and done).
    private nonisolated static func send(_ op: PendingOperation, to backend: Backend) async throws -> TaskItem? {
        switch op.kind {
        case .create(let t): try await backend.createTask(t, stepId: nil)
        case .createStep(let t, let stepId): try await backend.createTask(t, stepId: stepId)
        case .update(let p):
            let answer = try await backend.updateTaskAnswer(id: op.taskID, patch: p)
            return p.parts != nil || p.done != nil ? answer : nil
        case .delete: try await backend.deleteTask(id: op.taskID, stepBack: false)
        case .deleteStep: try await backend.deleteTask(id: op.taskID, stepBack: true)
        }
        return nil
    }

    /// What became of a change: only an answer from the server ends it.
    private func settle(_ op: PendingOperation, _ answer: Result<TaskItem?, Error>) {
        do {
            let task = try answer.get()
            finished(op)
            confirm(op.taskID)
            gotThrough()
            if let task { adopt(task) }
        } catch APIError.unauthorized {
            refused()
        } catch APIError.server(let status, _) {
            switch status {
            case 409 where op.isCreate, 404 where !op.isCreate:
                // Already done: the create got through before, or the task is gone (deleted elsewhere).
                finished(op)
                confirm(op.taskID)
                if status == 404, case .update = op.kind, !isBusy(op.taskID) { _ = drop(op.taskID) }
            case 500..., 408, 429:
                // The server can't take it just now: it waits, and goes out by itself a little later.
                fail(.error, saving: op.title ?? tasks[op.taskID]?.title ?? "")
            default:
                // The server won't take this change: let it go and show what the server has.
                finished(op)
                onError?(tr("Couldn’t save “{title}”.", ["title": Self.quoted(op.title ?? tasks[op.taskID]?.title ?? "")]), nil)
                Task { await refresh() }
            }
        } catch where error.isCancellation {
            tryAgainLater()
        } catch {
            fail(.offline)
        }
    }

    /// A change leaves the queue.
    private func finished(_ op: PendingOperation) {
        outbox.removeAll { $0.id == op.id }
        tried.remove(op.id)
        saveSoon()
    }

    /// The server no longer takes the token: the changes wait for the person to sign in again.
    private func refused() {
        paused = true
        onUnauthorized?()
    }

    /// The parts and done the server worked out for a change that went through (merged with what other devices did to the
    /// parts): shown here, unless a newer change to the task is waiting or being typed (`adopt` on the web).
    private func adopt(_ answer: TaskItem) {
        guard var mine = tasks[answer.id], !isBusy(answer.id), mine.done != answer.done || mine.parts != answer.parts else { return }
        mine.done = answer.done
        mine.parts = answer.parts
        put(mine)
        saveSoon()
    }

    /// A request got through: the connection is there (a server's trouble clears only once the queue is empty), and
    /// changes that waited for it go out now rather than at the next try.
    private func gotThrough() {
        guard trouble == .offline else { return }
        trouble = nil
        retryDelay = .seconds(2)
        if paused {
            retryTask?.cancel()
            retryTask = nil
            paused = false
            sync()
        }
    }

    /// Saving stops and is tried again by itself, a little later each time (2 s, doubling, at most every 30 s), at once
    /// when the connection comes back. One message per stretch of trouble (the web's `fail`).
    private func fail(_ kind: SyncTrouble, saving title: String = "") {
        if trouble != kind {
            trouble = kind
            switch kind {
            case .offline: onError?(tr("You’re offline. Your changes will save when you’re back."), nil)
            case .error: onError?(tr("Couldn’t save “{title}”.", ["title": Self.quoted(title)])) { [weak self] in self?.resume() }
            }
        }
        tryAgainLater()
    }

    private func tryAgainLater() {
        paused = true
        guard retryTask == nil else { return }
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, .seconds(30))
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.retryTask = nil
            self?.resume()
        }
    }

    /// Tries the waiting changes again now (Try again, or the pause is over); back online, catches up with the rest.
    func resume() {
        retryTask?.cancel()
        retryTask = nil
        let wasOffline = trouble == .offline
        paused = false
        sync()
        if wasOffline, !held { Task { await refresh() } }
    }

    /// Sends everything that is waiting now, the last typing too, whatever pause it was in (signing out, leaving the app).
    func sendNow() {
        putDraftsInLine()
        guard !outbox.isEmpty else { return }
        retryTask?.cancel()
        retryTask = nil
        paused = false
        sync()
    }

    /// The device's connection changed.
    func networkChanged(available: Bool) {
        if available {
            retryDelay = .seconds(2)
            resume()
        } else {
            fail(.offline)
        }
    }

    // MARK: Disk

    /// A change of the person's is written in this same turn of the run loop (a burst of them once); what only came from
    /// the server, a moment later.
    private func saveSoon(atOnce: Bool = false) {
        guard atOnce || saveTask == nil else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            if !atOnce { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        cache?.save(KeptTasks(tasks: Array(tasks.values), outbox: outbox, known: known, first: first))
    }
}

// MARK: - Sizes and goals

extension TaskStore {
    /// The person's pick of a task's size, from the tag at its end or its menu (it replaces Claude's guess for good).
    /// Undo puts back what was there: no size, the person's earlier pick, or Claude's guess (which the server then takes
    /// over the pick, `restore`).
    func setSize(_ id: String, _ size: TaskSize) {
        guard let task = tasks[id], task.size != size || task.sizeBy != .me else { return }
        edit(id, TaskPatch(size: .to(size, by: .me)))
        passOn(id, TaskPatch(size: .to(size, by: .me)))
        remember(tr("Size change undone")) { [weak self] in
            guard let self, self.tasks[id]?.size == size else { return false }
            let before = TaskPatch(size: task.size.map { .to($0, by: task.sizeBy ?? .me, restore: task.sizeBy == .ai) } ?? .cleared)
            self.edit(id, before)
            self.passOn(id, before)
            return true
        }
    }

    /// Sizes Claude guessed on the server (it keeps them there): shown at once on the tasks that still have none.
    /// Nothing is sent back.
    /// The parts Claude offers come with them, on a big task that is open and in one piece.
    func sized(_ sizes: [String: TaskSize], splits: [String: [SplitPart]] = [:]) {
        var changed = false
        for (id, size) in sizes {
            guard var task = tasks[id], task.size == nil else { continue }
            task.size = size
            task.sizeBy = .ai
            if let split = splits[id], !split.isEmpty, !task.done, task.parts == nil, task.split == nil { task.split = split }
            put(task)
            confirm(id)
            changed = true
        }
        if changed { saveSoon() }
    }

    /// The tasks with changes not yet on the server (it doesn't have them as they are here).
    var waitingIDs: Set<String> { Set(outbox.map(\.taskID)).union(drafts.keys) }

    /// Ties a task to a goal (a step towards it), or lets it go (nil). Undo ties it back as it was.
    @discardableResult
    func link(_ id: String, to goalId: String?) -> UndoStep? {
        guard let task = tasks[id], task.goalId != goalId else { return nil }
        edit(id, TaskPatch(goal: goalId.map(GoalLink.to) ?? .cleared))
        return remember(tr("Goal change undone")) { [weak self] in
            guard let self, self.tasks[id] != nil else { return false }
            self.edit(id, TaskPatch(goal: task.goalId.map(GoalLink.to) ?? .cleared))
            return true
        }
    }

    /// A step the AI suggested becomes a task at the top of its day (today, for a day gone by), tied to its goal. The
    /// returned notice's Undo takes the task back and offers the step again (`onBack` puts it back on the list here).
    /// Its size comes from the minutes the AI gave the step, as Claude's guess.
    func takeStep(_ step: GoalStep, today: DayKey, onBack: @escaping @MainActor () -> Void) -> Notice {
        let day = max(step.day, today)
        let task = createAtTop(title: step.title, date: day, goalId: step.goalId, size: TaskSize(minutes: step.minutes), sizeBy: .ai,
                               stepId: step.id)
        let undo = remember(tr("Step taken back")) { [weak self] in
            guard let self, self.tasks[task.id] != nil else { return false }
            self.removeStep(task.id)
            onBack()
            return true
        }
        return Notice(message: day == today ? tr("Added to today") : tr("Added for {day}", ["day": Self.dayLabel(day, today: today)]), undo: undo)
    }

    /// A step put into Tasks from the Roadmap: the way round an obstacle, or one of Claude's for where a goal's plan
    /// runs out (`MapStep` on the web). Its minutes, when Claude gave them, are its size as Claude's guess.
    struct MapStep: Sendable {
        var goalId: String
        var title: String
        var date: DayKey
        var minutes: Int?
    }

    /// The last of the tasks from the Roadmap that lead a day (`open`): the next one from there goes under it.
    private func lastFromMap(_ open: [TaskItem]) -> String? { open.prefix { fromMap.contains($0.id) }.last?.id }

    /// Steps from the Roadmap become tasks (`addFromMap` on the web): each on its day (today, if that day has passed), at
    /// the top of it, tied to its goal. One Undo takes them all back (`onUndo`: Claude's are on offer again).
    func addSteps(_ steps: [MapStep], today: DayKey, onUndo: @escaping @MainActor () -> Void = {}) -> Notice? {
        let added = steps.map { s -> TaskItem in
            let date = max(s.date, today)
            let task = createAtTop(title: s.title, date: date, after: lastFromMap(openInOrder(on: date)), goalId: s.goalId,
                                   size: s.minutes.map(TaskSize.init(minutes:)), sizeBy: s.minutes == nil ? .me : .ai)
            fromMap.insert(task.id)
            return task
        }
        guard let first = added.first else { return nil }
        let n = added.count
        let undo = rememberAdded(added.map(\.id), gone: trn(n, "Step removed", "{n} steps removed"), onUndo: onUndo)
        let said = n > 1 ? trn(n, "Added {n} step", "Added {n} steps")
            : first.date == today ? tr("Added to today") : tr("Added for {day}", ["day": Self.dayLabel(first.date, today: today)])
        return Notice(message: said, undo: undo, added: first.id)
    }

    /// Steps given another day on the Roadmap, one of them or all the ones left behind (`moveFromMap` on the web): they go
    /// to the top of that day, in the order they were planned. One Undo puts them all back.
    func moveSteps(_ ids: [String], to date: DayKey, today: DayKey) -> Notice? {
        let list = ids.compactMap { tasks[$0] }.filter { !$0.done && $0.date != date }.sorted {
            $0.date != $1.date ? $0.date < $1.date : TaskSorting.place(of: $0) < TaskSorting.place(of: $1)
        }
        guard let first = list.first else { return nil }
        for t in list {
            let open = openInOrder(on: date, excluding: t.id)
            edit(t.id, TaskPatch(date: date, position: top(of: open, after: lastFromMap(open))))
            fromMap.insert(t.id)
        }
        let n = list.count
        let undo = remember(n == 1 ? tr("Moved back to {day}", ["day": Self.dayLabel(first.date, today: today)])
            : trn(n, "Moved {n} step back", "Moved {n} steps back")) { [weak self] in
            guard let self else { return false }
            let back = list.filter { self.tasks[$0.id] != nil }
            for t in back {
                self.edit(t.id, TaskPatch(date: t.date, position: TaskSorting.place(of: t)))
                self.fromMap.remove(t.id)
            }
            return !back.isEmpty
        }
        return Notice(message: n > 1 && date == today ? trn(n, "Moved {n} step to today", "Moved {n} steps to today")
            : tr("Moved to {day}", ["day": Self.dayLabel(date, today: today)]), undo: undo)
    }

    /// Takes back a task made from a suggested step (the server offers the step again).
    func removeStep(_ id: String) {
        guard let task = drop(id) else { return }
        enqueue(id, .deleteStep, title: task.title)
    }

    /// How many changes the server has confirmed so far (for `absorb`).
    var mark: Int { confirmed }

    /// The tasks tied to goals from `from` on, as the server had them when it was asked at `mark` (`GET /api/goals`):
    /// merged in, except those that are newer here. A task here that the server no longer ties to a goal was untied
    /// elsewhere, so it lets go of its goal (`linked` on the web).
    func absorb(_ fetched: [TaskItem], from: DayKey, mark: Int) {
        let mine = newer(than: mark)
        let listed = Set(fetched.map(\.id))
        var next = tasks
        for (id, t) in tasks where t.goalId != nil && t.date >= from && !listed.contains(id) && !mine.contains(id) { next[id]?.goalId = nil }
        for t in fetched where !mine.contains(t.id) { next[t.id] = t }
        if next != tasks {
            replaceAll(next)
            saveSoon()
        }
    }

    /// A task the agent added or changed on the server.
    func absorb(_ task: TaskItem) {
        guard !isBusy(task.id) else { return }
        confirm(task.id)
        guard tasks[task.id] != task else { return }
        put(task)
        onTasksChanged?()
        saveSoon()
    }

    /// The suggested steps whose tasks still wait to be saved: until the server hears of the task it has the step on offer,
    /// and it mustn't be offered beside its own task (`stepsTaken` on the web).
    var stepsTaken: Set<String> {
        let gone = Set(outbox.filter { if case .deleteStep = $0.kind { true } else { false } }.map(\.taskID))
        return Set(outbox.compactMap { op in
            if case .createStep(_, let stepId) = op.kind, !gone.contains(op.taskID) { stepId } else { nil }
        })
    }

    /// A goal was deleted: its tasks stay, let go of it (the server has done the same).
    func letGo(of goalId: String) {
        var next = tasks
        for (id, t) in tasks where t.goalId == goalId { next[id]?.goalId = nil }
        if next != tasks {
            replaceAll(next)
            saveSoon()
        }
    }

    /// Every task tied to `goalId` that the app knows about.
    func tasks(ofGoal goalId: String) -> [TaskItem] {
        tasks.values.filter { $0.goalId == goalId }
    }
}
