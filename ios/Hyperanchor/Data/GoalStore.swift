import Foundation
import Observation

/// A goal change waiting to reach the server. Kept on disk, like tasks' changes: nothing is lost offline.
struct GoalOperation: Codable, Sendable, Identifiable {
    enum Kind: Codable, Sendable {
        case create(Goal)
        case update(GoalPatchRecord)
        case delete
        case step(GoalStep.State)
    }

    var id = UUID()
    /// The goal's id, or the step's for `.step`.
    let target: String
    /// What the change is about, for a message if the server won't take it.
    var title: String
    var kind: Kind
    /// The step itself, for one brought back: until the server has heard, it is put back on the list from here.
    var step: GoalStep?
}

/// A `GoalPatch` as it is kept on disk.
struct GoalPatchRecord: Codable, Hashable, Sendable {
    var title: String?
    var notes: String?
    var due: DayKey?
    var dueKind: DueKind?
    var noRush = false
    var ai: Bool?
    var reached: Bool?

    init(_ p: GoalPatch) {
        title = p.title
        notes = p.notes
        switch p.due {
        case .on(let day, let kind)?: due = day; dueKind = kind
        case .noRush?: noRush = true
        case nil: break
        }
        ai = p.ai
        reached = p.reached
    }

    var patch: GoalPatch {
        GoalPatch(title: title, notes: notes, due: noRush ? .noRush : due.map { .on($0, dueKind ?? .day) }, ai: ai, reached: reached)
    }
}

/// The person's goals and the steps the AI suggests for them this week (`useGoals` on the web). Local state leads: a
/// change shows at once and joins a queue that goes out in order, waits without a network and outlives the app. Once a
/// week, for goals with "Plan with AI" on, it asks the server for steps: one request for all of them, only when one is due.
@MainActor
@Observable
final class GoalStore {
    enum LoadError: Equatable { case offline, failed }
    /// The week's steps: nothing going on, being asked for now, or today's allowance is used up.
    enum Planning: Equatable { case idle, busy, limit }

    /// Every goal, oldest first (reached ones too).
    private(set) var goals: [Goal] = []
    /// The steps the AI suggests this week, still on offer, soonest first.
    private(set) var steps: [GoalStep] = []
    /// The goals have been read from the server at least once (or came from the disk).
    private(set) var ready = false
    /// Why the goals couldn't be read the first time.
    private(set) var loadError: LoadError?
    private(set) var planning: Planning = .idle
    /// Changes not yet on the server.
    private(set) var pendingCount = 0
    /// Why saving has stopped, while it has (as for tasks).
    private(set) var trouble: SyncTrouble?

    /// Shown to the person (as a toast), with a way to try again when there is one.
    @ObservationIgnored var onError: ((String, (@MainActor () -> Void)?) -> Void)?
    @ObservationIgnored var onUnauthorized: (() -> Void)?
    /// The tasks tied to goals from a day on, as the server had them when it was asked (at the task store's `mark`): the
    /// task store takes them in.
    @ObservationIgnored var onLinked: ((_ tasks: [TaskItem], _ from: DayKey, _ mark: Int) -> Void)?
    /// How many changes to tasks the server has confirmed so far.
    @ObservationIgnored var tasksMark: () -> Int = { 0 }
    /// The steps whose tasks still wait to be saved (`TaskStore.stepsTaken`).
    @ObservationIgnored var stepsTaken: () -> Set<String> = { [] }
    /// A goal was deleted here: its tasks let go of it.
    @ObservationIgnored var onGone: ((String) -> Void)?
    /// A goal was reached here, or (false) opened again.
    @ObservationIgnored var onReached: ((String, Bool) -> Void)?
    /// "Day 13 of 30", for a task that is one of many days (the task store knows).
    @ObservationIgnored var runDay: ((TaskItem) -> String?)?
    /// Whether the weekly steps may be asked for: the server plans and the person allowed the AI (`AppModel.plansSteps`).
    @ObservationIgnored var mayPlan: () -> Bool = { true }

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let cache: GoalCache?
    @ObservationIgnored private var outbox: [GoalOperation] = [] {
        didSet { if pendingCount != outbox.count { pendingCount = outbox.count } }
    }
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retryDelay: Duration = .seconds(2)
    /// Saving has stopped until the next try.
    @ObservationIgnored private var paused = false
    /// Nothing goes out and nothing is tried again while everything is being erased.
    @ObservationIgnored private var held = false
    /// The read on its way (true: it got through). It is the store's own: a page that goes away doesn't stop it, and
    /// whoever asks meanwhile waits for it.
    @ObservationIgnored private var reading: Task<Bool, Never>?
    /// How many changes the server has confirmed: a read that was on its way meanwhile may miss them.
    @ObservationIgnored private var confirmed = 0
    /// What was under way before everything was forgotten (`stop`) has no say any more.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var planningNow = false
    /// Planning waits until then after a try that didn't work out (a used-up allowance waits longer).
    @ObservationIgnored private var heldUntil = Date.distantPast
    /// Steps taken up as tasks here: off the list at once, whatever the server still says.
    @ObservationIgnored private var taken: Set<String> = []
    /// Steps given back (Undo) that the server doesn't list again yet.
    @ObservationIgnored private var returned: [String: GoalStep] = [:]
    @ObservationIgnored private var today: DayKey = .today()
    @ObservationIgnored private var weekStart = 1

    init(backend: Backend, cache: GoalCache?) {
        self.backend = backend
        self.cache = cache
        if let saved = cache?.load() {
            goals = saved.goals
            outbox = saved.outbox
            ready = saved.ready ?? !saved.goals.isEmpty
        }
    }

    // MARK: Reading

    func goal(_ id: String?) -> Goal? { id.flatMap { id in goals.first { $0.id == id } } }
    /// What stands under a task's title: the goal it is a step towards (where that says more than the title does), and for one of
    /// many days, which of them it is.
    func leadsTo(_ task: TaskItem) -> String? {
        let title = goal(task.goalId)?.title, goal = title == task.title ? nil : title
        guard let day = runDay?(task) else { return goal }
        return Phrase.of(goal, day)
    }
    /// The goals still being worked on, oldest first.
    var active: [Goal] { goals.filter { !$0.reached } }
    /// The goals reached, the latest last.
    var reached: [Goal] { goals.filter(\.reached).sorted { ($0.reachedAt ?? "") < ($1.reachedAt ?? "") } }
    /// The steps suggested for `goalId` this week.
    func steps(for goalId: String) -> [GoalStep] { steps.filter { $0.goalId == goalId } }

    // MARK: Loading

    /// Reads the goals, their tasks of the last twelve weeks and this week's steps; then, if a goal is due its weekly
    /// plan, asks for it.
    func load(today: DayKey, weekStart: Int, aiOffered: Bool) async {
        self.today = today
        self.weekStart = weekStart
        let asked = epoch
        let read = reading ?? Task { [weak self] in await self?.read() ?? false }
        reading = read
        guard await read.value, asked == epoch, aiOffered else { return }
        await planIfDue()
    }

    /// Asks the server until the answer holds: a change saved while it was on its way may be missing from it (and no
    /// longer waits, to be put on top), so it is asked again a moment later rather than shown.
    private func read() async -> Bool {
        let started = epoch
        defer { if started == epoch { reading = nil } }
        do {
            while true {
                let mark = confirmed, tasks = tasksMark(), day = today
                let from = GoalMath.from(today: day)
                let snapshot = try await backend.fetchGoals(from: from, week: day.startOfWeek)
                guard started == epoch else { return false }
                guard confirmed == mark, today == day else {
                    try await Task.sleep(for: .milliseconds(250))
                    continue
                }
                goals = settle(snapshot.goals)
                steps = settleSteps(snapshot.steps)
                onLinked?(snapshot.tasks, from, tasks)
                loadError = nil
                ready = true
                gotThrough()
                saveSoon()
                // (Changes from an earlier run may still wait for their first try.)
                sync()
                return true
            }
        } catch {
            guard started == epoch else { return false }
            switch error {
            case APIError.unauthorized: refused()
            case APIError.offline:
                if !ready { loadError = .offline }
                fail(.offline)
            case _ where error.isCancellation: break
            default: if !ready { loadError = .failed }
            }
            return false
        }
    }

    /// What the server sent, with the changes still waiting on top (they're newer).
    private func settle(_ list: [Goal]) -> [Goal] {
        var next = list
        for op in outbox {
            switch op.kind {
            case .create(let g): if !next.contains(where: { $0.id == g.id }) { next.append(g) }
            case .update(let p): if let i = next.firstIndex(where: { $0.id == op.target }) { next[i] = p.patch.applied(to: next[i]) }
            case .delete: next.removeAll { $0.id == op.target }
            case .step: break
            }
        }
        return next
    }

    private func settleSteps(_ list: [GoalStep]) -> [GoalStep] {
        let saving = stepsTaken()
        var next = list.filter { !taken.contains($0.id) && !saving.contains($0.id) }
        for (id, step) in returned {
            if list.contains(where: { $0.id == id }) { returned[id] = nil } else { next.append(step) }
        }
        for op in outbox {
            switch op.kind {
            case .delete: next.removeAll { $0.goalId == op.target }
            case .step(.dismissed): next.removeAll { $0.id == op.target }
            case .step(.new): if let step = op.step, !next.contains(where: { $0.id == step.id }) { next.append(step) }
            default: break
            }
        }
        let gone = Set(goals.filter(\.reached).map(\.id))
        return next.filter { !gone.contains($0.goalId) }.sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
    }

    // MARK: Changing

    /// A new goal (as many as a person needs).
    @discardableResult
    func create(title: String, notes: String = "", due: GoalPatch.Due = .noRush, ai: Bool = false) -> Goal {
        var goal = Goal(title: title, notes: notes, ai: ai)
        if case .on(let day, let kind) = due { goal.due = day; goal.dueKind = kind }
        goals.append(goal)
        push(GoalOperation(target: goal.id, title: title, kind: .create(goal)))
        FirstSteps.shared.did(.goal)
        return goal
    }

    func update(_ id: String, _ patch: GoalPatch) {
        guard let i = goals.firstIndex(where: { $0.id == id }), !patch.isEmpty else { return }
        goals[i] = patch.applied(to: goals[i])
        if patch.reached == true { steps.removeAll { $0.goalId == id } }
        if let reached = patch.reached { onReached?(id, reached) }
        push(GoalOperation(target: id, title: patch.title ?? goals[i].title, kind: .update(GoalPatchRecord(patch))))
    }

    /// Deletes a goal; its tasks stay in the list, let go of it.
    func remove(_ id: String) {
        guard let goal = goal(id) else { return }
        goals.removeAll { $0.id == id }
        steps.removeAll { $0.goalId == id }
        onGone?(id)
        push(GoalOperation(target: id, title: goal.title, kind: .delete))
    }

    /// A suggested step waved away ("Not now").
    func dismiss(_ step: GoalStep) {
        returned[step.id] = nil
        steps.removeAll { $0.id == step.id }
        push(GoalOperation(target: step.id, title: step.title, kind: .step(.dismissed)))
    }

    /// …and brought back (Undo).
    func offer(_ step: GoalStep) {
        if !steps.contains(where: { $0.id == step.id }) { steps = (steps + [step]).sorted { $0.day < $1.day } }
        push(GoalOperation(target: step.id, title: step.title, kind: .step(.new), step: step))
    }

    /// A suggested step became a task: off the list here (the task's own save tells the server).
    func take(_ step: GoalStep) {
        returned[step.id] = nil
        taken.insert(step.id)
        steps.removeAll { $0.id == step.id }
    }

    /// …and the task was taken back (Undo): the step is on offer again (deleting the task tells the server).
    func giveBack(_ step: GoalStep) {
        taken.remove(step.id)
        returned[step.id] = step
        if !steps.contains(where: { $0.id == step.id }) { steps = (steps + [step]).sorted { $0.day < $1.day } }
    }

    /// Forgets everything, here and on disk (as `TaskStore.reset`). `keepingUnsent`: the changes still waiting stay on
    /// disk with their goals, for this account's next visit.
    func reset(keepingUnsent: Bool = false) {
        if keepingUnsent, !outbox.isEmpty {
            let waiting = Set(outbox.map(\.target))
            cache?.save(KeptGoals(goals: goals.filter { waiting.contains($0.id) }, outbox: outbox, ready: false))
        } else {
            cache?.clear()
        }
        stop()
        goals = []
        steps = []
        outbox = []
        taken = []
        returned = [:]
        trouble = nil
        paused = false
        held = false
        planning = .idle
        heldUntil = .distantPast
        cache?.finish()
    }

    /// The session is over: everything is written to disk and nothing goes out any more (as `TaskStore.close`).
    func close() {
        paused = true
        saveAll()
        stop()
    }

    /// Holds saving back while everything is being erased, and waits for the requests on their way.
    func hold() async {
        held = true
        await syncTask?.value
    }

    /// …and lets it go on, when the erasing didn't work out, with everything read again (as `TaskStore.release`).
    func release() {
        held = false
        resume()
        readAgain()
    }

    /// Cancels what is under way.
    private func stop() {
        epoch += 1
        syncTask?.cancel()
        retryTask?.cancel()
        saveTask?.cancel()
        reading?.cancel()
        syncTask = nil
        retryTask = nil
        saveTask = nil
        reading = nil
        planningNow = false
        retryDelay = .seconds(2)
    }

    // MARK: Planning

    /// This week's steps for the goals that are due them: asked only when the AI may plan (`mayPlan`), a goal with
    /// "Plan with AI" on hasn't been planned this week, nothing is waiting to be saved, and the last try isn't too recent.
    func planIfDue() async {
        let week = today.startOfWeek
        let started = epoch
        guard !planningNow, !held, outbox.isEmpty, ready else { return }
        guard mayPlan(), goals.contains(where: { $0.ai && !$0.reached && GoalMath.needsPlan($0.plannedWeek, week: week) }) else {
            if planning != .idle { planning = .idle }
            return
        }
        guard Date.now >= heldUntil else { return }
        planningNow = true
        planning = .busy
        defer { if started == epoch { planningNow = false } }
        do {
            let plan = try await backend.planSteps(today: today, weekStart: weekStart)
            guard started == epoch else { return }
            // (A read on its way may not have the plan yet.)
            confirmed += 1
            for id in plan.planned { if let i = goals.firstIndex(where: { $0.id == id }) { goals[i].plannedWeek = plan.week } }
            steps = settleSteps(plan.steps)
            planning = .idle
            if let left = plan.left { AIOffer.shared.left(left) }
            saveSoon()
            // The server plans a few goals at a time, the soonest first: the others wait for the next call.
            if plan.more == true, !plan.planned.isEmpty {
                planningNow = false
                try? await Task.sleep(for: .milliseconds(400))
                await planIfDue()
            } else if plan.planned.isEmpty {
                // Nothing was planned though a goal looked due: it was planned elsewhere in the meantime. The server's
                // goals say so.
                heldUntil = .now.addingTimeInterval(60)
                readAgain()
            }
        } catch where started != epoch || error.isCancellation {
            if started == epoch { planning = .idle }
        } catch AIFailure.limit {
            heldUntil = .now.addingTimeInterval(3600)
            planning = .limit
        } catch {
            heldUntil = .now.addingTimeInterval(20 * 60)
            planning = .idle
            // Refused or failed: the server keeps the week as planned (asking again would only cost more), and reading
            // the goals again shows it.
            if case AIFailure.refused = error { readAgain() } else if case AIFailure.failed = error { readAgain() }
        }
    }

    private func readAgain() {
        Task { [weak self] in
            guard let self else { return }
            await self.load(today: self.today, weekStart: self.weekStart, aiOffered: self.mayPlan())
        }
    }

    // MARK: Sync

    private func push(_ op: GoalOperation) {
        outbox.append(op)
        saveSoon(atOnce: true)
        sync()
    }

    func sync() {
        guard syncTask == nil, !paused, !held, !outbox.isEmpty else { return }
        syncTask = Task { [weak self, epoch] in
            await self?.drain(started: epoch)
            guard let self, self.epoch == epoch else { return }
            self.syncTask = nil
            self.sync()
            if self.outbox.isEmpty { await self.planIfDue() }
        }
    }

    /// Whether changes are going out now.
    var isSending: Bool { syncTask != nil }

    private func drain(started: Int) async {
        while started == epoch, !paused, !held, let op = outbox.first {
            do {
                var saved: Goal?
                switch op.kind {
                case .create(let g): saved = try await backend.createGoal(g)
                case .update(let p): saved = try await backend.updateGoal(id: op.target, patch: p.patch)
                case .delete: try await backend.deleteGoal(id: op.target)
                case .step(let state): try await backend.setStepState(id: op.target, state: state)
                }
                guard started == epoch else { return }
                if let saved { replace(saved) }
                finished(op)
                gotThrough()
            } catch {
                guard started == epoch else { return }
                settle(op, error)
            }
        }
        // Everything went out: whatever the trouble was, it's over.
        if started == epoch, !paused, outbox.isEmpty, trouble != nil {
            trouble = nil
            retryDelay = .seconds(2)
        }
    }

    /// What becomes of a change that didn't go through: only an answer from the server ends it.
    private func settle(_ op: GoalOperation, _ error: Error) {
        switch error {
        case APIError.unauthorized:
            refused()
        case APIError.server(409, _) where isCreate(op), APIError.server(404, _) where !isCreate(op):
            finished(op) // already there, or already gone
        case APIError.server(let status, _) where status >= 500 || status == 408 || status == 429:
            // The server can't take it just now: it waits, and goes out by itself a little later.
            fail(.error, saving: op.title)
        case APIError.server:
            // The server won't take this change: let it go and show what it has.
            finished(op)
            onError?(tr("Couldn’t save “{title}”.", ["title": op.title]), nil)
            readAgain()
        case is DecodingError:
            // The server took it and answered in words this app can't read: what it has says the rest.
            finished(op)
            readAgain()
        case _ where error.isCancellation:
            tryAgainLater()
        default:
            fail(.offline)
        }
    }

    /// A change leaves the queue.
    private func finished(_ op: GoalOperation) {
        outbox.removeAll { $0.id == op.id }
        confirmed += 1
        saveSoon()
    }

    /// The server no longer takes the token: the changes wait for the person to sign in again.
    private func refused() {
        paused = true
        onUnauthorized?()
    }

    /// A request got through: the connection is there, and changes that waited for it go out now.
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

    /// Saving stops and is tried again by itself, a little later each time (at most every 30 s), at once when the
    /// connection comes back; one message per stretch of trouble (the web's `fail`).
    private func fail(_ kind: SyncTrouble, saving title: String = "") {
        if trouble != kind {
            trouble = kind
            switch kind {
            case .offline: onError?(tr("You’re offline. Your changes will save when you’re back."), nil)
            case .error: onError?(tr("Couldn’t save “{title}”.", ["title": title])) { [weak self] in self?.resume() }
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

    /// Tries the waiting changes again now; back online (or when the goals couldn't be read at first), reads them again.
    func resume() {
        retryTask?.cancel()
        retryTask = nil
        let missed = trouble == .offline || loadError != nil
        paused = false
        sync()
        if missed, !held { readAgain() }
    }

    /// Sends everything that is waiting now, whatever pause it was in (signing out, leaving the app).
    func sendNow() {
        guard !outbox.isEmpty else { return }
        retryTask?.cancel()
        retryTask = nil
        paused = false
        sync()
    }

    private func isCreate(_ op: GoalOperation) -> Bool {
        if case .create = op.kind { true } else { false }
    }

    /// What the server keeps for a goal (its dates, its planned week), with the changes still waiting on top.
    private func replace(_ saved: Goal) {
        guard let i = goals.firstIndex(where: { $0.id == saved.id }) else { return }
        var g = saved
        g.doneBefore = goals[i].doneBefore
        for op in outbox.dropFirst() where op.target == saved.id {
            if case .update(let p) = op.kind { g = p.patch.applied(to: g) }
        }
        goals[i] = g
    }

    /// The device's connection is back.
    func networkChanged(available: Bool) {
        guard available else { return }
        retryDelay = .seconds(2)
        resume()
    }

    // MARK: Disk

    @ObservationIgnored private var saveTask: Task<Void, Never>?

    /// A change of the person's is written at once; what only came from the server, a moment later.
    private func saveSoon(atOnce: Bool = false) {
        guard atOnce || saveTask == nil else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            if !atOnce { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        cache?.save(KeptGoals(goals: goals, outbox: outbox, ready: ready))
    }

    /// Sees everything written to disk (the app is going to the background).
    func saveAll() {
        saveNow()
        cache?.finish()
    }
}
