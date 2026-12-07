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
    /// The tasks tied to goals, as the server has them: the task store takes them in.
    @ObservationIgnored var onLinked: (([TaskItem]) -> Void)?
    /// A goal was deleted here: its tasks let go of it.
    @ObservationIgnored var onGone: ((String) -> Void)?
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
    @ObservationIgnored private var loading = false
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
            ready = !saved.goals.isEmpty
        }
    }

    // MARK: Reading

    func goal(_ id: String?) -> Goal? { id.flatMap { id in goals.first { $0.id == id } } }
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
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let snapshot = try await backend.fetchGoals(from: GoalMath.from(today: today), week: today.startOfWeek)
            goals = settle(snapshot.goals)
            steps = settleSteps(snapshot.steps)
            onLinked?(snapshot.tasks)
            loadError = nil
            ready = true
            gotThrough()
            saveSoon()
            if aiOffered { await planIfDue() }
        } catch APIError.unauthorized {
            onUnauthorized?()
        } catch APIError.offline {
            if !ready { loadError = .offline }
            fail(.offline)
        } catch {
            if !ready { loadError = .failed }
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
        var next = list.filter { !taken.contains($0.id) }
        for (id, step) in returned {
            if list.contains(where: { $0.id == id }) { returned[id] = nil } else { next.append(step) }
        }
        for op in outbox {
            switch op.kind {
            case .delete: next.removeAll { $0.goalId == op.target }
            case .step(.dismissed): next.removeAll { $0.id == op.target }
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
        return goal
    }

    func update(_ id: String, _ patch: GoalPatch) {
        guard let i = goals.firstIndex(where: { $0.id == id }), !patch.isEmpty else { return }
        goals[i] = patch.applied(to: goals[i])
        if patch.reached == true { steps.removeAll { $0.goalId == id } }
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
        push(GoalOperation(target: step.id, title: step.title, kind: .step(.new)))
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

    /// Forgets everything (signing out).
    func reset() {
        syncTask?.cancel()
        retryTask?.cancel()
        syncTask = nil
        retryTask = nil
        goals = []
        steps = []
        outbox = []
        ready = false
        trouble = nil
        paused = false
        retryDelay = .seconds(2)
        cache?.clear()
    }

    // MARK: Planning

    /// This week's steps for the goals that are due them: asked only when the AI may plan (`mayPlan`), a goal with
    /// "Plan with AI" on hasn't been planned this week, nothing is waiting to be saved, and the last try isn't too recent.
    func planIfDue() async {
        let week = today.startOfWeek
        guard !planningNow, outbox.isEmpty, ready else { return }
        guard mayPlan(), goals.contains(where: { $0.ai && !$0.reached && GoalMath.needsPlan($0.plannedWeek, week: week) }) else {
            if planning != .idle { planning = .idle }
            return
        }
        guard Date.now >= heldUntil else { return }
        planningNow = true
        planning = .busy
        defer { planningNow = false }
        do {
            let plan = try await backend.planSteps(today: today, weekStart: weekStart)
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

    /// Reads the goals again once what's running now is over (a load that's still going would turn it away).
    private func readAgain() {
        Task { [weak self] in
            guard let self else { return }
            await self.load(today: self.today, weekStart: self.weekStart, aiOffered: true)
        }
    }

    // MARK: Sync

    private func push(_ op: GoalOperation) {
        outbox.append(op)
        saveSoon()
        sync()
    }

    func sync() {
        guard syncTask == nil, !paused, !outbox.isEmpty else { return }
        syncTask = Task { [weak self] in
            await self?.drain()
            self?.syncTask = nil
        }
    }

    private func drain() async {
        while !paused, let op = outbox.first, !Task.isCancelled {
            do {
                switch op.kind {
                case .create(let g):
                    let saved = try await backend.createGoal(g)
                    replace(saved)
                case .update(let p):
                    let saved = try await backend.updateGoal(id: op.target, patch: p.patch)
                    replace(saved)
                case .delete:
                    try await backend.deleteGoal(id: op.target)
                case .step(let state):
                    try await backend.setStepState(id: op.target, state: state)
                }
                outbox.removeAll { $0.id == op.id }
                gotThrough()
                saveSoon()
            } catch APIError.offline {
                fail(.offline)
                return
            } catch APIError.unauthorized {
                onUnauthorized?()
                return
            } catch APIError.server(let status, _) {
                if status == 409, case .create = op.kind {
                    outbox.removeAll { $0.id == op.id } // already there
                } else if status == 404, !isCreate(op) {
                    outbox.removeAll { $0.id == op.id } // already gone
                } else if status >= 500 || status == 408 || status == 429 {
                    // The server can't take it just now: it waits, and goes out by itself a little later.
                    fail(.error, saving: op.title)
                    return
                } else {
                    // The server won't take this change: let it go and show what it has.
                    outbox.removeAll { $0.id == op.id }
                    onError?("Couldn’t save “\(op.title)”.", nil)
                    saveSoon()
                    Task { await load(today: today, weekStart: weekStart, aiOffered: false) }
                }
            } catch {
                outbox.removeAll { $0.id == op.id }
                saveSoon()
            }
        }
        // Everything went out: whatever the trouble was, it's over.
        if !paused, outbox.isEmpty, trouble != nil {
            trouble = nil
            retryDelay = .seconds(2)
        }
        if outbox.isEmpty { await planIfDue() }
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
        paused = true
        if trouble != kind {
            trouble = kind
            switch kind {
            case .offline: onError?("You’re offline. Your changes will save when you’re back.", nil)
            case .error: onError?("Couldn’t save “\(title)”.") { [weak self] in self?.resume() }
            }
        }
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

    /// Tries the waiting changes again now.
    func resume() {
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

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.cache?.save(GoalCache.Snapshot(goals: self.goals, outbox: self.outbox))
        }
    }
}

/// The goals and their waiting changes on disk, one file per account.
final class GoalCache: Sendable {
    struct Snapshot: Codable, Sendable {
        var version = 1
        var goals: [Goal]
        var outbox: [GoalOperation]
    }

    let url: URL
    private let queue = DispatchQueue(label: "app.hyperanchor.goals-cache", qos: .utility)

    init(directory: URL, account: String) {
        let safe = account.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "default"
        url = directory.appending(path: "goals-\(safe).json")
    }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func save(_ snapshot: Snapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let url = url
        queue.async {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    func clear() {
        let url = url
        queue.async { try? FileManager.default.removeItem(at: url) }
    }
}
