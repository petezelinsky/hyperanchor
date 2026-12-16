import Foundation
import Observation

/// The person's goals and the steps the AI suggests for them: the iOS counterpart of the web's `useGoals`, with the data
/// side of the Roadmap (`useObstacles`, `usePlans`) and the goal actions of the web's TaskApp (adding a suggested step,
/// waving it away, a step of one's own, steps from the Roadmap).
///
/// Local state leads, as with tasks: a change shows at once and joins a queue that goes out in order, one at a time
/// (a goal's changes depend on each other), waits without a network and outlives the app. Once a week, for goals with
/// AI planning on, it asks the server for steps: one request for all of them, and only when a goal really is due.
/// A goal's own steps are tasks (`TaskItem.goalID`), kept by the `TaskStore` it is given.
@MainActor
@Observable
final class GoalStore {
    /// The week's steps: nothing going on, the AI is being asked now, or today's allowance is used up.
    enum Planning: Sendable {
        case idle, busy, limit
    }

    /// Why the goals couldn't be read the first time: no network, or the server said no.
    enum LoadError: Sendable {
        case offline, error
    }

    /// Claude's steps for where a goal's plan runs out (the Roadmap's "Plan next steps"): being asked, on offer, or why
    /// there are none (a sentence to show). Only offered: nothing is kept until the person adds them.
    enum Plan: Hashable, Sendable {
        case thinking
        case offer([PlannedStep])
        case failed(String)
    }

    /// A step put into Tasks from the Roadmap: the way round an obstacle, or one of Claude's for where a plan runs out.
    struct MapStep: Hashable, Sendable {
        var goalID: String
        var title: String
        var day: DayKey
        /// About how long it takes (it is sized from this); nil: not said.
        var minutes: Int?
    }

    /// Every goal, in the order they were written down (oldest first), reached ones too.
    private(set) var goals: [Goal] = []
    /// The steps the AI suggests for this week that are still on offer, by day.
    private(set) var steps: [GoalStep] = []
    /// The goals have come back from the server at least once. Until then `goals` holds what this device had (or
    /// nothing), and nothing is known to be due a plan.
    private(set) var ready = false
    /// Why the goals couldn't be read, while they never have been.
    private(set) var loadError: LoadError?
    private(set) var planning: Planning = .idle
    /// Changes not yet on the server.
    private(set) var pendingCount = 0
    /// Whether the last request reached the server.
    private(set) var isOnline = true
    /// Claude's steps for each goal's open stretch on the Roadmap, by goal id.
    private(set) var plans: [String: Plan] = [:]

    private var obstacleList: [Obstacle] = []
    private var obstaclesOff: Set<String> = []
    private var restState = RestState(day: nil, goals: [])

    /// Shown to the person (as a toast).
    @ObservationIgnored var onError: ((String) -> Void)?
    /// The server rejected the token.
    @ObservationIgnored var onUnauthorized: (() -> Void)?

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let cache: GoalCache?
    @ObservationIgnored private let taskStore: TaskStore
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let today: @MainActor () -> DayKey
    @ObservationIgnored private let weekStart: @MainActor () -> Int
    @ObservationIgnored private let ai: @MainActor () -> Bool

    @ObservationIgnored private var outbox: [PendingGoalChange] = [] {
        didSet { if pendingCount != outbox.count { pendingCount = outbox.count } }
    }
    @ObservationIgnored private var inFlight: UUID?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var retryDelay: Duration = .seconds(5)
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var loadedAt = Date.distantPast
    /// Today and the first day of the week when the goals were last read: either changing calls for a new read.
    @ObservationIgnored private var seenDays = ""
    @ObservationIgnored private var planningNow = false
    @ObservationIgnored private var holdUntil: Date?
    @ObservationIgnored private var holdLimit = false
    /// How many changes the server has confirmed: a read that was on its way meanwhile is followed by another.
    @ObservationIgnored private var confirmed = 0
    /// Steps taken up as tasks here: off the list at once, whatever the server still says (the task's save tells it).
    @ObservationIgnored private var taken: Set<String> = []
    /// …and steps whose task was taken back (Undo): on offer again, until the server says so itself.
    @ObservationIgnored private var returned: [String: GoalStep] = [:]
    @ObservationIgnored private var lastCreated = Date.distantPast

    // The Roadmap's obstacles (`useObstacles`).
    @ObservationIgnored private var obstaclesRead = false
    @ObservationIgnored private var lookBusy = false
    @ObservationIgnored private var lookAgain = false
    @ObservationIgnored private var wantLook = false
    @ObservationIgnored private var lookedKey = ""
    @ObservationIgnored private var lookPausedUntil = Date.distantPast
    /// Changes when everything is forgotten (signing out): an answer for before that is let go.
    @ObservationIgnored private var generation = 0
    /// What was said about each obstacle, in order: the last request for it.
    @ObservationIgnored private var told: [String: Task<Void, Never>] = [:]

    /// `today` and `weekStart` say what today and the week are now; `ai` whether the server plans steps (it has the AI).
    /// `defaults` keeps the goals resting today (nil: only while the app runs).
    init(backend: Backend, cache: GoalCache?, tasks: TaskStore, defaults: UserDefaults?, today: @escaping @MainActor () -> DayKey,
         weekStart: @escaping @MainActor () -> Int, ai: @escaping @MainActor () -> Bool) {
        self.backend = backend
        self.cache = cache
        self.taskStore = tasks
        self.defaults = defaults
        self.today = today
        self.weekStart = weekStart
        self.ai = ai
        if let saved = cache?.load() {
            goals = saved.goals
            steps = saved.steps
            outbox = saved.outbox
            pendingCount = outbox.count
            holdUntil = saved.planHold
            holdLimit = saved.planHoldLimit
        }
        if let data = defaults?.data(forKey: Self.restKey), let state = try? JSONDecoder().decode(RestState.self, from: data) {
            restState = state
        }
    }

    // MARK: Reading

    func goal(_ id: String) -> Goal? { goals.first { $0.id == id } }

    /// The goals still being worked towards, in the order they were written down.
    var inProgress: [Goal] { goals.filter { !$0.isReached } }

    /// The goals reached, the latest first.
    var reached: [Goal] { Goals.stableSorted(goals.filter(\.isReached), by: Goals.latestReached) }

    /// A goal's steps: the tasks tied to it that the task store has.
    func tasks(of goalID: String) -> [TaskItem] {
        taskStore.tasks.values.filter { $0.goalID == goalID }
    }

    /// How a goal is going: its weeks, what was done and what is still to do (`Goals.progress`).
    func progress(of goal: Goal) -> Goals.Progress {
        Goals.progress(of: goal, steps: tasks(of: goal.id), today: today())
    }

    /// This week, day by day, for a goal: its steps, and the ones the AI suggests while it plans the goal.
    func weekMarks(of goal: Goal) -> [Goals.DayMark] {
        let suggested = goal.ai && !goal.isReached && ai() ? steps.filter { $0.goalID == goal.id } : []
        return Goals.weekMarks(steps: tasks(of: goal.id), suggested: suggested, today: today())
    }

    /// What a day's page offers from the goals: one step for each open goal with AI planning on (`Goals.stepsToOffer`).
    func stepsToOffer(on day: DayKey) -> [GoalStep] {
        guard ai() else { return [] }
        let planned = Set(goals.filter { $0.ai && !$0.isReached }.map(\.id))
        return Goals.stepsToOffer(steps.filter { planned.contains($0.goalID) }, selected: day, today: today(), rested: rested)
    }

    /// The goals whose step for today was already added or waved away: Tasks offers one step a day for each goal.
    var rested: Set<String> {
        restState.day == today() ? Set(restState.goals) : []
    }

    // MARK: Loading

    /// Reads the goals, the steps on offer this week and the tasks tied to goals (they go to the task store), with the
    /// changes still waiting on top; then plans the week when a goal is due. Call it when the goals are first needed,
    /// and on a new day (see `wake`).
    func load() async {
        guard !loading else { return }
        loading = true
        let from = Goals.from(today: today())
        let mark = confirmed
        let tasksMark = taskStore.mark
        let days = daysKey()
        do {
            let data = try await backend.fetchGoals(from: from, week: thisWeek())
            loading = false
            var stale = confirmed != mark
            seenDays = days
            loadedAt = .now
            setOnline(true)
            goals = settleGoals(data.goals)
            steps = settleSteps(data.steps)
            // (A task saved while this was on its way isn't in it: asked for again, like a goal saved meanwhile.)
            if !taskStore.linked(from: from, list: data.tasks, mark: tasksMark) { stale = true }
            loadError = nil
            ready = true
            saveSoon()
            // The network is there: what waited goes out now.
            sync()
            if stale { reloadSoon() }
            await plan()
        } catch {
            loading = false
            if (error as? APIError) == .unauthorized {
                onUnauthorized?()
                return
            }
            let offline = (error as? APIError) == .offline
            if !ready { loadError = offline ? .offline : .error }
            if offline {
                setOnline(false)
                scheduleRetry()
            }
        }
    }

    /// A moment later, so a run of saves is followed by a few reads rather than one each.
    private func reloadSoon() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            await self?.load()
        }
    }

    /// The app came back to the foreground: catch up with what changed elsewhere (not more than every two minutes), and
    /// with a new day or week (other steps are on offer, a goal may be due its plan).
    func wake() {
        if !isOnline || !ready {
            resume()
        } else if daysKey() != seenDays || Date.now.timeIntervalSince(loadedAt) > 120 {
            Task { await load() }
        }
    }

    /// The device's connection changed.
    func networkChanged(available: Bool) {
        if available {
            retryDelay = .seconds(5)
            resume()
        } else {
            setOnline(false)
        }
    }

    /// Tries again now: what waits goes out, and the goals are read if they never were (or the network was away).
    func resume() {
        retryTask?.cancel()
        retryTask = nil
        let wasOffline = !isOnline
        sync()
        if wasOffline || !ready { Task { await load() } }
    }

    private func thisWeek() -> DayKey { Goals.week(of: today(), weekStart: weekStart()) }

    private func daysKey() -> String { "\(today())/\(weekStart())" }

    // MARK: Planning the week

    /// This week's steps for the goals that are due them. Asked only when a goal with AI planning on hasn't been planned
    /// this week, the goals have been read, nothing waits to be saved (the server must know a goal first) and the last try
    /// isn't too recent. The server plans each goal once a week whoever asks, so another device costs nothing.
    func plan() async {
        guard ai(), ready, isOnline, !planningNow, outbox.isEmpty else { return }
        let week = thisWeek()
        guard goals.contains(where: { $0.ai && !$0.isReached && Goals.needsPlan($0.plannedWeek, week: week) }) else {
            // Nothing is due any more (the goal was reached, or AI planning turned off): no allowance is waited for.
            hold(0)
            setPlanning(.idle)
            return
        }
        if let until = holdUntil, Date.now < until {
            setPlanning(holdLimit ? .limit : .idle)
            return
        }
        planningNow = true
        setPlanning(.busy)
        do {
            let answer = try await backend.planWeek(today: today(), weekStart: weekStart())
            planningNow = false
            hold(0)
            goals = goals.map { (g: Goal) -> Goal in
                guard answer.planned.contains(g.id) else { return g }
                var planned = g
                planned.plannedWeek = answer.week
                return planned
            }
            steps = settleSteps(answer.steps)
            if let left = answer.left { AIOffer.shared.left(left) }
            setPlanning(.idle)
            saveSoon()
            if answer.more && !answer.planned.isEmpty {
                // More goals wait for this week's plan: the server plans a few at a time, the soonest first.
                try? await Task.sleep(for: .milliseconds(400))
                await plan()
            } else if answer.planned.isEmpty {
                // Nothing was planned though a goal looked due: it was planned elsewhere meanwhile. The goals say so.
                hold(60)
                await load()
            }
        } catch {
            planningNow = false
            if (error as? APIError) == .unauthorized {
                setPlanning(.idle)
                onUnauthorized?()
                return
            }
            let failure = error as? AIFailure
            if failure == .offline {
                setPlanning(.idle)
                setOnline(false)
                return
            }
            // Today's allowance used up: an hour. Anything else: twenty minutes.
            hold(failure == .limit ? 3600 : 1200, limit: failure == .limit)
            setPlanning(failure == .limit ? .limit : .idle)
            // After these the server keeps the week as planned (asking again would only cost more): reading shows it.
            if failure == .refused || failure == .failed { await load() }
        }
    }

    private func hold(_ seconds: TimeInterval, limit: Bool = false) {
        if seconds > 0 {
            holdUntil = Date.now.addingTimeInterval(seconds)
            holdLimit = limit
        } else {
            holdUntil = nil
            holdLimit = false
        }
        saveSoon()
    }

    private func setPlanning(_ value: Planning) {
        if planning != value { planning = value }
    }

    // MARK: Changing

    /// A new goal; returns it. With AI planning on, its steps for this week are asked for once it is saved.
    @discardableResult
    func create(_ draft: GoalDraft) -> Goal {
        // Strictly increasing, so goals written in quick succession keep their order.
        let instant = max(Date.now, lastCreated.addingTimeInterval(0.001))
        lastCreated = instant
        let now = TaskItem.timestamp(instant)
        let goal = Goal(id: TaskItem.newID(), title: draft.title, notes: draft.notes, due: draft.due, ai: draft.ai, createdAt: now, updatedAt: now)
        goals.append(goal)
        enqueue(goal.id, .create(goal), title: goal.title)
        return goal
    }

    /// Changes a goal: its words, its deadline, AI planning, reached or open again.
    func update(_ id: String, _ change: GoalChange) {
        guard let i = goals.firstIndex(where: { $0.id == id }), !change.isEmpty else { return }
        let old = goals[i]
        goals[i] = change.applied(to: old)
        enqueue(id, .update(change), title: change.title ?? old.title)
    }

    /// Deletes a goal, with what the AI suggested for it; its tasks stay, no longer tied to it.
    func remove(_ id: String) {
        guard let g = goal(id) else { return }
        goals.removeAll { $0.id == id }
        steps.removeAll { $0.goalID == id }
        taskStore.untie(goalID: id)
        enqueue(id, .delete, title: g.title)
    }

    /// A suggested step waved away (see `dismissStep` for the action with its Undo).
    func dismiss(_ step: GoalStep) {
        returned[step.id] = nil
        steps.removeAll { $0.id == step.id }
        enqueue(step.id, .step(step, .dismissed), title: step.title)
    }

    /// …and brought back (Undo).
    func offer(_ step: GoalStep) {
        if !steps.contains(where: { $0.id == step.id }) { steps = Self.byDay(steps + [step]) }
        enqueue(step.id, .step(step, .new), title: step.title)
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
        if !steps.contains(where: { $0.id == step.id }) { steps = Self.byDay(steps + [step]) }
    }

    /// Marks a goal's step for today as added or waved away (`on`), or not any more: it rests until tomorrow.
    func rest(_ goalID: String, _ on: Bool) {
        let day = today()
        var list = restState.day == day ? restState.goals : []
        if list.contains(goalID) == on { return }
        if on { list.append(goalID) } else { list.removeAll { $0 == goalID } }
        restState = RestState(day: day, goals: list)
        if let data = try? JSONEncoder().encode(restState) { defaults?.set(data, forKey: Self.restKey) }
    }

    private static let restKey = "goalsRested"

    /// The goals resting today, as kept on the device.
    private struct RestState: Codable, Hashable {
        var day: DayKey?
        var goals: [String]
    }

    // MARK: Actions (each one can be taken back)

    /// A step the AI suggested becomes a task on its day (today, if that day has passed), at the top of the day, tied to
    /// its goal and sized from its minutes; the goal rests until tomorrow. Undo takes the task back and the step is on
    /// offer again.
    @discardableResult
    func addStep(_ step: GoalStep) -> TaskStore.Notice {
        let now = today()
        let date = step.day < now ? now : step.day
        let size = TaskSize(Sizes.size(forMinutes: Double(step.minutes)), by: .ai)
        let task = taskStore.create(title: step.title, date: date, position: taskStore.topPosition(on: date), goalID: step.goalID,
                                    size: size, stepID: step.id)
        take(step)
        rest(step.goalID, true)
        let undo = taskStore.remember("Step taken back") { [weak self] in
            guard let self, self.taskStore.task(task.id) != nil else { return false }
            self.taskStore.takeBack(task.id)
            self.giveBack(step)
            self.rest(step.goalID, false)
            return true
        }
        let message = date == now ? "Added to today" : "Added for \(TaskStore.dayLabel(date, today: now))"
        return TaskStore.Notice(message: message, undo: undo)
    }

    /// A suggested step waved away; the goal rests until tomorrow. Undo brings the step back.
    @discardableResult
    func dismissStep(_ step: GoalStep) -> TaskStore.Notice {
        dismiss(step)
        rest(step.goalID, true)
        let undo = taskStore.remember("Step brought back") { [weak self] in
            guard let self else { return false }
            self.offer(step)
            self.rest(step.goalID, false)
            return true
        }
        return TaskStore.Notice(message: "Step dismissed", undo: undo)
    }

    /// A step of the person's own, written on a goal's page: a task for today, at the top, tied to the goal. Undo (⌘Z)
    /// removes it.
    @discardableResult
    func newStep(for goalID: String, title: String) -> TaskItem {
        let day = today()
        let task = taskStore.create(title: title, date: day, position: taskStore.topPosition(on: day), goalID: goalID)
        taskStore.remember("Task removed") { [weak self] in
            guard let self, self.taskStore.task(task.id) != nil else { return false }
            self.taskStore.remove(task.id)
            return true
        }
        return task
    }

    /// Steps put into Tasks from the Roadmap: each a task on its day (today, if that day has passed), tied to its goal,
    /// at the top of its day in the order given. One Undo takes them all back.
    @discardableResult
    func addFromMap(_ list: [MapStep]) -> TaskStore.Notice? {
        let now = today()
        // Each day's top is worked out once, and that day's steps stack under it in the order given.
        var last: [DayKey: Double] = [:]
        var added: [TaskItem] = []
        for s in list {
            let date = s.day < now ? now : s.day
            let position = last[date].map { $0 + 1 } ?? taskStore.topPosition(on: date)
            last[date] = position
            let size = s.minutes.flatMap { $0 > 0 ? TaskSize(Sizes.size(forMinutes: Double($0)), by: .ai) : nil }
            added.append(taskStore.create(title: s.title, date: date, position: position, goalID: s.goalID, size: size))
        }
        guard let first = added.first else { return nil }
        let ids = added.map(\.id)
        let n = ids.count
        let undo = taskStore.remember(n == 1 ? "Task removed" : "\(n) tasks removed") { [weak self] in
            guard let self else { return false }
            let left = ids.filter { self.taskStore.task($0) != nil }
            for id in left { self.taskStore.remove(id) }
            return !left.isEmpty
        }
        let message: String
        if n > 1 {
            message = "Added \(n) tasks"
        } else if first.date == now {
            message = "Added to today"
        } else {
            message = "Added for \(TaskStore.dayLabel(first.date, today: now))"
        }
        return TaskStore.Notice(message: message, undo: undo)
    }

    // MARK: The Roadmap: obstacles

    /// The obstacles Claude sees on the way to the goals still open, soonest first (those taken off left out).
    var obstacles: [Obstacle] {
        obstaclesOff.isEmpty ? obstacleList : obstacleList.filter { !obstaclesOff.contains($0.id) }
    }

    /// What a look is about: the open goals' words and dates, and today. When it changes Claude may need to look again:
    /// give it to `.task(id:)` with a short pause first, so a goal being typed is looked at once it settles.
    var obstacleKey: String {
        let words = goals.filter { !$0.isReached }
            .map { [$0.id, $0.title, $0.notes, $0.due?.date.description ?? "", $0.due?.kind.rawValue ?? ""].joined(separator: "\u{1f}") }
            .sorted()
            .joined(separator: "\u{1e}")
        return "\(words)|\(today())"
    }

    /// Reads the obstacles (once; cheap), and with `look` (the Roadmap is open and the goals are saved) asks Claude to
    /// look again at goals that are new or changed: the server decides which need it and pays from its own small budget,
    /// one goal a request, up to twelve in a row. Call it only once the goals are read and the server has the AI.
    /// Problems stay quiet: no network, the service away or the day's looks used up wait five minutes; anything else
    /// waits until the goals change.
    func lookAtObstacles(look: Bool) async {
        wantLook = look
        if lookBusy {
            lookAgain = true
            return
        }
        let key = obstacleKey
        if obstaclesRead && (!look || lookedKey == key) { return }
        lookBusy = true
        let run = generation
        await looking(key: key, run: run)
        lookBusy = false
        if lookAgain && run == generation {
            lookAgain = false
            await lookAtObstacles(look: wantLook)
        }
    }

    private func looking(key: String, run: Int) async {
        do {
            if !obstaclesRead {
                let list = try await backend.fetchObstacles()
                guard run == generation else { return }
                obstacleList = list
                obstaclesRead = true
            }
            guard wantLook, Date.now >= lookPausedUntil else { return }
            for _ in 0..<12 {
                let answer: ObstacleLook
                do {
                    answer = try await backend.lookForObstacles(today: today())
                } catch AIFailure.refused {
                    // Claude wouldn't look at this goal (it waits until its words change): the others still get theirs.
                    guard run == generation else { return }
                    continue
                }
                guard run == generation else { return }
                obstacleList = answer.obstacles
                if !answer.more { break }
                // The Roadmap was left with goals still waiting: they are looked at when it opens again.
                if !wantLook { return }
            }
            lookedKey = key
        } catch {
            let failure = error as? AIFailure
            if (error as? APIError) == .offline || failure == .offline || failure == .limit || failure == .busy || failure == .notConfigured {
                lookPausedUntil = Date.now.addingTimeInterval(300)
            } else {
                lookedKey = key
            }
        }
    }

    /// An obstacle that isn't the person's, taken off the Roadmap; Undo puts it back. A failure to tell the server is
    /// said in a toast (and it is back on the line).
    @discardableResult
    func removeObstacle(_ obstacle: Obstacle) -> TaskStore.Notice {
        // Off the line at once (so it can go with an animation); the server is told next.
        obstaclesOff.insert(obstacle.id)
        Task { [weak self] in
            guard let self else { return }
            if !(await self.takeOff(obstacle)) { self.onError?("Couldn’t remove it just now. Try again in a moment.") }
        }
        let undo = taskStore.remember("Obstacle put back") { [weak self] in
            guard let self else { return false }
            Task { await self.putBack(obstacle) }
            return true
        }
        return TaskStore.Notice(message: "Obstacle removed", undo: undo)
    }

    /// Takes an obstacle off the Roadmap: gone at once here, then on the server. False when the server couldn't be told
    /// (it is back on the line then).
    func takeOff(_ obstacle: Obstacle) async -> Bool {
        let run = generation
        obstaclesOff.insert(obstacle.id)
        do {
            try await tell(obstacle.id, removed: true)
            return true
        } catch {
            // Gone on the server already (a new look replaced it, or its goal went): nothing to put back.
            if (error as? APIError)?.status == 404 { return true }
            if run == generation { obstaclesOff.remove(obstacle.id) }
            return false
        }
    }

    /// Puts back an obstacle that was taken off (Undo). When the server can't be told it stays off.
    func putBack(_ obstacle: Obstacle) async {
        let run = generation
        do {
            try await tell(obstacle.id, removed: false)
        } catch {
            return
        }
        guard run == generation else { return }
        // (A list read in between came without it.)
        if !obstacleList.contains(where: { $0.id == obstacle.id }) {
            obstacleList = Goals.stableSorted(obstacleList + [obstacle]) { a, b in a.day != b.day ? a.day < b.day : a.id < b.id }
        }
        obstaclesOff.remove(obstacle.id)
    }

    /// What is said about one obstacle reaches the server in the order it was said: an Undo right after taking it off
    /// waits for that to get there first.
    private func tell(_ id: String, removed: Bool) async throws {
        let before = told[id]
        let backend = self.backend
        let sent = Task<Void, Error> {
            await before?.value
            try await backend.setObstacle(id: id, removed: removed)
        }
        let last = Task<Void, Never> { _ = try? await sent.value }
        told[id] = last
        defer { if told[id] == last { told[id] = nil } }
        try await sent.value
    }

    // MARK: The Roadmap: plans for the stretch ahead

    /// Asks Claude for a few steps for the stretch of a goal with nothing planned (`from` … `to`); `plans[goalID]` says
    /// how it goes. The steps are only offered: `addFromMap` adds the ones taken, `dropPlan` lets the offer go.
    func askPlan(for goalID: String, from: DayKey, to: DayKey) async {
        plans[goalID] = Plan.thinking
        do {
            let answer = try await backend.planStretch(goalID: goalID, today: today(), from: from, to: to)
            AIOffer.shared.left(answer.left)
            plans[goalID] = answer.steps.isEmpty ? Plan.failed(Self.planProblem(.failed)) : Plan.offer(answer.steps)
        } catch {
            if (error as? APIError) == .unauthorized {
                plans[goalID] = nil
                onUnauthorized?()
                return
            }
            plans[goalID] = Plan.failed(Self.planProblem((error as? AIFailure) ?? .failed))
        }
    }

    /// The offer taken (its steps are tasks now) or waved away.
    func dropPlan(_ goalID: String) {
        plans[goalID] = nil
    }

    /// Why Claude has no steps to offer, in the Roadmap's words.
    static func planProblem(_ failure: AIFailure) -> String {
        switch failure {
        case .limit: "That’s all of today’s AI tokens. More tomorrow."
        case .busy: "Claude is busy right now. Try again in a moment."
        case .offline: "You’re offline. Try again when you’re back."
        default: "Claude couldn’t plan these weeks. Try again."
        }
    }

    // MARK: What the server sent, with the changes still waiting on top

    private func settleGoals(_ list: [Goal]) -> [Goal] {
        var next = list
        for op in outbox {
            switch op.kind {
            case .create(let g):
                if !next.contains(where: { $0.id == g.id }) { next.append(g) }
            case .update(let change):
                next = next.map { $0.id == op.targetID ? change.applied(to: $0) : $0 }
            case .delete:
                next.removeAll { $0.id == op.targetID }
            case .step:
                break
            }
        }
        return next
    }

    private func settleSteps(_ list: [GoalStep]) -> [GoalStep] {
        let saving = taskStore.stepsTaken()
        var next = list.filter { !taken.contains($0.id) && !saving.contains($0.id) }
        for (id, step) in returned {
            // The server has it on offer again: nothing left to remember.
            if list.contains(where: { $0.id == id }) {
                returned[id] = nil
            } else {
                next.append(step)
            }
        }
        for op in outbox {
            switch op.kind {
            case .delete:
                next.removeAll { $0.goalID == op.targetID }
            case .step(let step, let state):
                if state == .dismissed {
                    next.removeAll { $0.id == op.targetID }
                } else if !next.contains(where: { $0.id == op.targetID }) {
                    next.append(step)
                }
            case .create, .update:
                break
            }
        }
        return Self.byDay(next)
    }

    private static func byDay(_ list: [GoalStep]) -> [GoalStep] {
        list.sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
    }

    /// What the server keeps for a goal (its dates, its planned week), with the changes still waiting on top. The count of
    /// steps done before stays this store's own (the server's answer doesn't carry it).
    private func keep(_ saved: Goal) {
        goals = settleGoals(goals.map { (g: Goal) -> Goal in
            guard g.id == saved.id else { return g }
            var kept = saved
            kept.doneBefore = g.doneBefore
            return kept
        })
    }

    // MARK: Sync

    private func enqueue(_ targetID: String, _ kind: PendingGoalChange.Kind, title: String) {
        let waiting = outbox.filter { $0.targetID == targetID && $0.id != inFlight }
        switch kind {
        case .delete:
            // What waited for this goal is moot now; a goal the server never heard of needs no delete either.
            let unsent = waiting.contains { $0.kind.isCreate }
            outbox.removeAll { $0.targetID == targetID && $0.id != inFlight }
            if unsent { return afterChange() }
        case .update(let change):
            // Two changes waiting together go as one.
            if let last = waiting.last, case .update(let before) = last.kind, let i = outbox.firstIndex(where: { $0.id == last.id }) {
                outbox[i].kind = .update(before.merged(with: change))
                outbox[i].title = title
                return afterChange()
            }
        case .create, .step:
            break
        }
        outbox.append(PendingGoalChange(targetID: targetID, kind: kind, title: title))
        afterChange()
    }

    private func afterChange() {
        saveSoon()
        sync()
    }

    /// Starts sending what waits, one change at a time, unless that's already happening.
    func sync() {
        guard syncTask == nil, !outbox.isEmpty else { return }
        syncTask = Task { [weak self] in
            await self?.drain()
            self?.syncTask = nil
        }
    }

    private func drain() async {
        while let op = outbox.first, !Task.isCancelled {
            inFlight = op.id
            do {
                var saved: Goal?
                switch op.kind {
                case .create(let g): saved = try await backend.createGoal(g)
                case .update(let change): saved = try await backend.updateGoal(id: op.targetID, change: change)
                case .delete: try await backend.deleteGoal(id: op.targetID)
                case .step(_, let state): try await backend.setStep(id: op.targetID, state: state)
                }
                inFlight = nil
                confirmed += 1
                outbox.removeAll { $0.id == op.id }
                setOnline(true)
                if let saved { keep(saved) }
                saveSoon()
            } catch APIError.offline {
                inFlight = nil
                setOnline(false)
                scheduleRetry()
                return
            } catch APIError.unauthorized {
                inFlight = nil
                onUnauthorized?()
                return
            } catch {
                inFlight = nil
                let status = (error as? APIError)?.status ?? 0
                if status >= 500 || status == 408 || status == 429, op.attempts < 2, let i = outbox.firstIndex(where: { $0.id == op.id }) {
                    // A hiccup on the server: try again shortly before giving up.
                    outbox[i].attempts += 1
                    try? await Task.sleep(for: .seconds(2 * (op.attempts + 1)))
                    continue
                }
                outbox.removeAll { $0.id == op.id }
                saveSoon()
                // Already done: the goal (or the step) is gone.
                if status == 404 && !op.kind.isCreate { continue }
                // The server won't take this change: let it go and show what the server has.
                onError?("Couldn’t save “\(op.title)”.")
                await load()
            }
        }
        // Everything is saved: a goal that just asked for AI planning gets its steps.
        if outbox.isEmpty { await plan() }
    }

    private func setOnline(_ online: Bool) {
        if isOnline != online { isOnline = online }
        if online {
            retryDelay = .seconds(5)
            retryTask?.cancel()
            retryTask = nil
        }
    }

    /// Offline: try again after a growing pause (5 s … 1 min), or sooner when the network comes back.
    private func scheduleRetry() {
        guard retryTask == nil else { return }
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, .seconds(60))
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.retryTask = nil
            self?.resume()
        }
    }

    /// Forgets everything (signing out, deleting the account).
    func reset() {
        generation += 1
        syncTask?.cancel()
        retryTask?.cancel()
        saveTask?.cancel()
        syncTask = nil
        retryTask = nil
        outbox = []
        inFlight = nil
        goals = []
        steps = []
        ready = false
        loadError = nil
        planning = .idle
        plans = [:]
        obstacleList = []
        obstaclesOff = []
        obstaclesRead = false
        lookedKey = ""
        taken = []
        returned = [:]
        holdUntil = nil
        holdLimit = false
        restState = RestState(day: nil, goals: [])
        defaults?.removeObject(forKey: Self.restKey)
        cache?.clear()
    }

    // MARK: Disk

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        cache?.save(GoalCache.Snapshot(goals: goals, steps: steps, outbox: outbox, planHold: holdUntil, planHoldLimit: holdLimit))
    }
}
