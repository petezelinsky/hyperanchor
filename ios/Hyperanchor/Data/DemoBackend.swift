import Foundation

/// An in-memory server with sample tasks around today, for `-demo` / `-uitest` launches (no network,
/// no account). Behaves like the real API, including validation, so the app's sync path runs unchanged.
/// Seeded, it also has goals (in progress with each kind of deadline and none, two reached), their steps done over the
/// past weeks and planned ahead, steps the AI suggests this week, obstacles on the way, sizes on most tasks (some
/// guessed by Claude), one task in parts, one with Claude's offer of parts, and two summaries kept.
actor DemoBackend: Backend {
    private var tasks: [String: TaskItem] = [:]
    private var goals: [String: Goal] = [:]
    /// Steps done before the tasks here begin, per goal (the server counts them from older tasks).
    private var doneEarlier: [String: Int] = [:]
    private var steps: [String: GoalStep] = [:]
    /// The step each task was made from (`stepId`), so taking the task back puts the step on offer again.
    private var stepOfTask: [String: String] = [:]
    private var obstacles: [String: Obstacle] = [:]
    /// Obstacles taken off the Roadmap: kept, as the server keeps them, so they can be put back.
    private var removedObstacles: Set<String> = []
    /// What each goal said when Claude last looked for obstacles, so only new or changed goals are looked at.
    private var lookedAt: [String: String] = [:]
    /// Every summary kept, newest first.
    private var summaries: [SavedSummary] = []
    /// Tasks done in a period when its last summary was written, by `SummaryState.key`.
    private var summarySince: [String: Int] = [:]
    private var userName = DemoBackend.user.name
    /// When the last goal was written down: each one later than the one before, as the database's clock keeps them.
    private var lastGoalMade = Date.distantPast
    private let today: DayKey
    private let latency: Duration
    /// Simulates losing the connection (`-offline`).
    private var offline: Bool

    init(today: DayKey, seed: Bool = true, latency: Duration = .milliseconds(120), offline: Bool = false) {
        self.today = today
        self.latency = latency
        self.offline = offline
        guard seed else { return }
        for t in Self.dressed(Self.sample(today: today)) { tasks[t.id] = t }
        let s = Self.goalSample(today: today)
        for g in s.goals {
            goals[g.id] = g
            lookedAt[g.id] = Self.fingerprint(g)
        }
        doneEarlier = s.doneEarlier
        for t in s.tasks { tasks[t.id] = t }
        for step in s.steps { steps[step.id] = step }
        for o in s.obstacles { obstacles[o.id] = o }
        summaries = Self.summarySample(today: today, tasks: Array(tasks.values))
        for saved in summaries { summarySince[SummaryState.key(saved.period, start: saved.start)] = saved.done }
    }

    func setOffline(_ value: Bool) { offline = value }

    nonisolated func setToken(_ token: String?) {}

    private func roundTrip() async throws {
        try? await Task.sleep(for: latency)
        if offline { throw APIError.offline }
    }

    /// An AI call's way there: offline is the AI's own failure.
    private func aiTrip(thinking: Duration) async throws {
        do { try await roundTrip() } catch { throw AIFailure.offline }
        try? await Task.sleep(for: thinking)
    }

    // MARK: Tasks

    func fetchTasks(from: DayKey, to: DayKey) async throws -> [TaskItem] {
        try await roundTrip()
        return tasks.values.filter { $0.date >= from && $0.date <= to }.sorted { $0.createdAt < $1.createdAt }
    }

    func createTask(_ task: TaskItem) async throws {
        try await createTask(task, stepID: nil)
    }

    func createTask(_ task: TaskItem, stepID: String?) async throws {
        try await roundTrip()
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= TaskItem.titleMax else { throw APIError.server(status: 400, message: "Invalid title") }
        // Already there: an earlier attempt got through (the real server answers 409, which the app takes as done).
        guard tasks[task.id] == nil else { return }
        var kept = task
        // A task in parts is done when its last part is.
        if let parts = kept.parts, !parts.isEmpty { kept.done = parts.allSatisfy(\.done) }
        tasks[kept.id] = kept
        if let stepID, var step = steps[stepID] {
            step.state = .added
            steps[stepID] = step
            stepOfTask[kept.id] = stepID
        }
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        _ = try await patchTask(id: id, patch: patch)
    }

    func patchTask(id: String, patch: TaskPatch) async throws -> TaskItem? {
        try await roundTrip()
        guard let t = tasks[id] else { throw APIError.server(status: 404, message: "Not found") }
        if let title = patch.title {
            let words = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty, words.count <= TaskItem.titleMax else { throw APIError.server(status: 400, message: "Invalid title") }
        }
        if let s = patch.size.value, !Sizes.isSize(s.value) { throw APIError.server(status: 400, message: "Invalid size") }
        var updated = patch.applied(to: t)
        updated.updatedAt = TaskItem.timestamp()
        tasks[id] = updated
        return updated
    }

    func deleteTask(id: String) async throws {
        try await deleteTask(id: id, stepBack: false)
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        try await roundTrip()
        guard tasks.removeValue(forKey: id) != nil else { return }
        let stepID = stepOfTask.removeValue(forKey: id)
        if stepBack, let stepID, var step = steps[stepID], step.state == .added {
            step.state = .new
            steps[stepID] = step
        }
    }

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        try await roundTrip()
        return ("demo", AppUser(name: userName, email: Self.user.email, image: nil))
    }

    func deleteAccount(appleAuthorizationCode: String?) async throws {
        try await roundTrip()
        tasks.removeAll()
        goals.removeAll()
        steps.removeAll()
        obstacles.removeAll()
        summaries.removeAll()
        summarySince.removeAll()
    }

    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem] {
        try await roundTrip()
        return tasks.values.filter { !$0.done && $0.date < before }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
    }

    func searchTasks(_ query: String, today: DayKey) async throws -> [TaskItem] {
        try await roundTrip()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { throw APIError.server(status: 400, message: "Invalid query") }
        let found = tasks.values.filter { TaskSorting.matches($0, query: q) }
        // Today and the days ahead first (soonest first), then the past (most recent first), as the server orders them.
        return found.sorted { a, b in
            let fa = a.date >= today, fb = b.date >= today
            if fa != fb { return fa }
            if a.date != b.date { return fa ? a.date < b.date : a.date > b.date }
            return a.createdAt > b.createdAt
        }.prefix(50).map { $0 }
    }

    func exportCSV() async throws -> Data {
        try await roundTrip()
        let cell = { (v: String) in v.contains(where: { ",\"\n\r".contains($0) }) ? "\"\(v.replacingOccurrences(of: "\"", with: "\"\""))\"" : v }
        let rows = tasks.values.sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
            .map { [$0.date.description, cell($0.title), cell($0.notes), $0.done ? "yes" : "no", $0.createdAt, $0.updatedAt].joined(separator: ",") }
        return Data(("\u{FEFF}" + (["date,title,notes,done,created,updated"] + rows).joined(separator: "\r\n") + "\r\n").utf8)
    }

    // MARK: The AI allowance

    private var tokensUsed = 1840
    private let tokenLimit = 15_000

    func usage() async throws -> Usage {
        try await roundTrip()
        return Usage(today: .init(used: tokensUsed, left: max(0, tokenLimit - tokensUsed), limit: tokenLimit),
                     features: .init(voice: true, transcribe: true, summary: true, goals: true))
    }

    func usage(history days: Int) async throws -> Usage {
        var answer = try await usage()
        let count = max(1, min(60, days))
        // A believable spread: some days with none, a few heavy ones; today as it is.
        let spread = [2400, 0, 5200, 1800, 3100, 0, 900, 4300, 2600, 1500, 0, 3700]
        var history: [Usage.Day] = []
        for i in 0..<count {
            let day = today.adding(days: i - count + 1)
            let tokens = i == count - 1 ? tokensUsed : spread[((day.ordinal % spread.count) + spread.count) % spread.count]
            history.append(Usage.Day(day: day, tokens: tokens, requests: tokens == 0 ? 0 : max(1, tokens / 1100)))
        }
        answer.history = history
        return answer
    }

    private func spend(_ tokens: Int) throws -> Int {
        guard tokenLimit - tokensUsed >= tokens else { throw AIFailure.limit }
        tokensUsed += tokens
        return tokenLimit - tokensUsed
    }

    func transcribe(audio: Data, mimeType: String, seconds: Double, language: String?) async throws -> (text: String, left: Int) {
        try await aiTrip(thinking: .milliseconds(700))
        let left = try spend(Int(seconds * 17) + 150)
        return ("Tomorrow call the dentist about the crown and buy oat milk. On Friday book the flights for March, window seat.", left)
    }

    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) {
        try await aiTrip(thinking: .milliseconds(900))
        let left = try spend(1900 + text.count / 2)
        // The demo has no model: what was said is split into sentences, with "tomorrow" and weekdays understood.
        var day = today
        var drafts: [TaskDraft] = []
        let sentences = text.split(whereSeparator: { ".!?\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for sentence in sentences {
            var words = sentence
            let lower = words.lowercased()
            if lower.hasPrefix("tomorrow") { day = today.adding(days: 1); words = String(words.dropFirst("tomorrow".count)) }
            for (i, name) in ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"].enumerated() where lower.hasPrefix("on \(name)") {
                day = (0..<7).map { today.adding(days: $0) }.first { $0.dayOfWeek == i } ?? today
                words = String(words.dropFirst("on \(name)".count))
            }
            var note = ""
            if let comma = words.lastIndex(of: ",") {
                note = words[words.index(after: comma)...].trimmingCharacters(in: .whitespaces)
                words = String(words[..<comma])
            }
            for part in words.components(separatedBy: " and ") {
                let t = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard t.count > 2 else { continue }
                drafts.append(TaskDraft(title: t.prefix(1).uppercased() + t.dropFirst(), notes: note.prefix(1).uppercased() + note.dropFirst(), date: day))
            }
        }
        return (drafts, left)
    }

    // MARK: Summaries

    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer {
        do { try await roundTrip() } catch { throw AIFailure.offline }
        var done = input.done
        var key: String?
        if let start = input.start, let end = input.end {
            // The server counts what was done itself, and a period's summary waits until enough is done.
            done = tasks.values.filter { $0.done && $0.date >= start && $0.date <= end }.count
            let periodKey = SummaryState.key(input.period, start: start)
            let since = summarySince[periodKey]
            if input.period.toUnlock(done: done, since: since) > 0 {
                throw SummaryLocked(done: done, need: (since ?? 0) + input.period.unlock)
            }
            key = periodKey
        }
        try? await Task.sleep(for: .milliseconds(1200))
        let left = try spend(2800)
        let best = input.series.max { $0.done < $1.done }
        let summary = AISummary(
            headline: "\(done) of \(input.planned) done \(input.current ? "so far" : "in all"), most of it early in the \(input.period.rawValue).",
            points: [
                best.map { "\($0.label) carried the most, with \($0.done) of \($0.planned) done." } ?? "Most days had something done.",
                input.openTitles.first.map { "“\($0.title)” is still open." } ?? "Nothing was left open.",
                "Days with something done: \(input.activeDays) of \(input.elapsedDays).",
            ],
            next: "Put the one thing you keep moving first on the first day of the next \(input.period.rawValue)."
        )
        var saved: SavedSummary?
        if let key, let start = input.start, let end = input.end {
            let kept = SavedSummary(id: TaskItem.newID(), period: input.period, start: start, end: end, label: input.label, done: done,
                                    summary: summary, tokens: 2800, createdAt: TaskItem.timestamp())
            summaries.insert(kept, at: 0)
            summarySince[key] = done
            saved = kept
        }
        return SummaryAnswer(summary: summary, saved: saved, tokens: 2800, left: left)
    }

    func summaryState(_ period: SummaryPeriod, start: DayKey) async throws -> SummaryState {
        try await roundTrip()
        return state(period, start: start)
    }

    func summaryStates(_ periods: [(period: SummaryPeriod, start: DayKey)]) async throws -> [String: SummaryState] {
        try await roundTrip()
        var out: [String: SummaryState] = [:]
        for p in periods.prefix(8) { out[SummaryState.key(p.period, start: p.start)] = state(p.period, start: p.start) }
        return out
    }

    private func state(_ period: SummaryPeriod, start: DayKey) -> SummaryState {
        SummaryState(current: summaries.first { $0.period == period && $0.start == start },
                     since: summarySince[SummaryState.key(period, start: start)], total: summaries.count)
    }

    func savedSummaries() async throws -> [SavedSummary] {
        try await roundTrip()
        return summaries
    }

    func deleteSummary(id: String) async throws {
        try await roundTrip()
        summaries.removeAll { $0.id == id }
    }

    // MARK: The account

    func renameAccount(_ name: String) async throws -> String {
        try await roundTrip()
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !clean.isEmpty, clean.count <= 100 else { throw APIError.server(status: 400, message: "Invalid name") }
        userName = clean
        return clean
    }

    // MARK: Goals

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        try await roundTrip()
        var list: [Goal] = []
        for g in goals.values.sorted(by: Self.oldestFirst) {
            var counted = g
            counted.doneBefore = (doneEarlier[g.id] ?? 0) + tasks.values.filter { $0.goalID == g.id && $0.done && $0.date < from }.count
            list.append(counted)
        }
        let tied = tasks.values.filter { $0.goalID != nil && $0.date >= from }.sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
        return GoalsSnapshot(goals: list, tasks: tied, steps: onOffer(week))
    }

    /// The steps on offer in the week starting on `week`, by day.
    private func onOffer(_ week: DayKey) -> [GoalStep] {
        let last = week.adding(days: 6)
        return steps.values.filter { $0.state == .new && $0.day >= week && $0.day <= last }
            .sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
    }

    private static func oldestFirst(_ a: Goal, _ b: Goal) -> Bool {
        a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id < b.id
    }

    func createGoal(_ goal: Goal) async throws -> Goal? {
        try await roundTrip()
        let title = goal.title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !title.isEmpty, title.count <= Goal.titleMax else { throw APIError.server(status: 400, message: "Invalid title") }
        let notes = goal.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard notes.count <= Goal.notesMax else { throw APIError.server(status: 400, message: "Description is too long") }
        guard goals[goal.id] == nil else { return nil }
        guard goals.count < 1000 else { throw GoalFailure.tooMany }
        let instant = max(Date.now, lastGoalMade.addingTimeInterval(0.001))
        lastGoalMade = instant
        let now = TaskItem.timestamp(instant)
        let kept = Goal(id: goal.id, title: title, notes: notes, due: goal.due, ai: goal.ai, createdAt: now, updatedAt: now)
        goals[kept.id] = kept
        return kept
    }

    func updateGoal(id: String, change: GoalChange) async throws -> Goal? {
        try await roundTrip()
        guard let g = goals[id] else { throw APIError.server(status: 404, message: "Not found") }
        var clean = change
        if let title = change.title {
            let words = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !words.isEmpty, words.count <= Goal.titleMax else { throw APIError.server(status: 400, message: "Invalid title") }
            clean.title = words
        }
        if let notes = change.notes {
            let words = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            guard words.count <= Goal.notesMax else { throw APIError.server(status: 400, message: "Description is too long") }
            clean.notes = words
        }
        guard !clean.isEmpty else { throw APIError.server(status: 400, message: "Nothing to update") }
        var kept = clean.applied(to: g)
        kept.updatedAt = TaskItem.timestamp()
        goals[id] = kept
        // (The server's answer doesn't count the steps done before: the app keeps its own count.)
        kept.doneBefore = 0
        return kept
    }

    func deleteGoal(id: String) async throws {
        try await roundTrip()
        guard goals.removeValue(forKey: id) != nil else { return }
        for (taskID, t) in tasks where t.goalID == id {
            var untied = t
            untied.goalID = nil
            tasks[taskID] = untied
        }
        steps = steps.filter { $0.value.goalID != id }
        obstacles = obstacles.filter { $0.value.goalID != id }
    }

    func planWeek(today: DayKey, weekStart: Int) async throws -> WeekPlan {
        do { try await roundTrip() } catch { throw AIFailure.offline }
        let week = Goals.week(of: today, weekStart: weekStart)
        let due = goals.values.filter { $0.ai && !$0.isReached && Goals.needsPlan($0.plannedWeek, week: week) }.sorted(by: Self.soonestDue)
        let batch = Array(due.prefix(4))
        guard !batch.isEmpty else { return WeekPlan(week: week, planned: [], steps: onOffer(week)) }
        // Marked first, as the server does, so a second request for the same week finds nothing left to plan.
        for g in batch { goals[g.id]?.plannedWeek = week }
        try? await Task.sleep(for: .milliseconds(900))
        let left: Int
        do {
            left = try spend(1500 * batch.count)
        } catch {
            for g in batch { goals[g.id]?.plannedWeek = g.plannedWeek }
            throw error
        }
        let last = week.adding(days: 6)
        let free = (0...6).map { week.adding(days: $0) }.filter { $0 >= today }
        let ideas = [("Write down what done looks like", 15), ("Ask someone who has done it for one tip", 20), ("Take the first 30-minute step", 30)]
        var planned: [String] = []
        for g in batch where goals[g.id] != nil {
            planned.append(g.id)
            let had = tasks.values.filter { $0.goalID == g.id && $0.date >= week && $0.date <= last }.count
                + steps.values.filter { $0.goalID == g.id && $0.state == .new && $0.day >= week && $0.day <= last }.count
            let count = max(0, Goals.weekSteps - had)
            guard count > 0, !free.isEmpty else { continue }
            for (i, idea) in ideas.prefix(count).enumerated() {
                let id = TaskItem.newID()
                let day = free[min(i * 2, free.count - 1)]
                steps[id] = GoalStep(id: id, goalID: g.id, title: idea.0, day: day, minutes: idea.1)
            }
        }
        let more = goals.values.contains { $0.ai && !$0.isReached && Goals.needsPlan($0.plannedWeek, week: week) }
        return WeekPlan(week: week, planned: planned, steps: onOffer(week), more: more, left: left)
    }

    /// The soonest deadline first, goals with none last; then the order they were written down.
    private static func soonestDue(_ a: Goal, _ b: Goal) -> Bool {
        switch (a.due, b.due) {
        case let (x?, y?) where x.date != y.date: return x.date < y.date
        case (.some, .none): return true
        case (.none, .some): return false
        default: return oldestFirst(a, b)
        }
    }

    func setStep(id: String, state: GoalStep.State) async throws {
        try await roundTrip()
        guard var step = steps[id] else { throw APIError.server(status: 404, message: "Not found") }
        step.state = state
        steps[id] = step
    }

    // MARK: The Roadmap

    func fetchObstacles() async throws -> [Obstacle] {
        try await roundTrip()
        return shownObstacles()
    }

    /// The obstacles of the goals still open, soonest first, without those taken off.
    private func shownObstacles() -> [Obstacle] {
        obstacles.values.filter { o in !removedObstacles.contains(o.id) && goals[o.goalID].map { !$0.isReached } == true }
            .sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
    }

    /// What a look is about: a goal's words and deadline.
    private static func fingerprint(_ g: Goal) -> String {
        [g.title, g.notes, g.due?.date.description ?? "", g.due?.kind.rawValue ?? ""].joined(separator: "\u{1f}")
    }

    func lookForObstacles(today: DayKey) async throws -> ObstacleLook {
        do { try await roundTrip() } catch { throw AIFailure.offline }
        let waiting = goals.values.filter { !$0.isReached && lookedAt[$0.id] != Self.fingerprint($0) }.sorted(by: Self.oldestFirst)
        guard let g = waiting.first else { return ObstacleLook(obstacles: shownObstacles()) }
        try? await Task.sleep(for: .milliseconds(800))
        _ = try spend(900)
        lookedAt[g.id] = Self.fingerprint(g)
        // A new look replaces what was seen before for this goal.
        obstacles = obstacles.filter { $0.value.goalID != g.id }
        let ahead = g.due.map { max(7, $0.date.days(since: today) / 2) } ?? 21
        let id = TaskItem.newID()
        obstacles[id] = Obstacle(id: id, goalID: g.id, day: today.adding(days: ahead), title: "Losing steam midway",
                                 why: "Around the middle, progress feels slow and the goal slips down the list.",
                                 step: "Put one small step on the calendar each week")
        return ObstacleLook(obstacles: shownObstacles(), looked: [g.id], more: waiting.count > 1)
    }

    func setObstacle(id: String, removed: Bool) async throws {
        try await roundTrip()
        guard obstacles[id] != nil else { throw APIError.server(status: 404, message: "Not found") }
        if removed { removedObstacles.insert(id) } else { removedObstacles.remove(id) }
    }

    func planStretch(goalID: String, today: DayKey, from: DayKey, to: DayKey) async throws -> (steps: [PlannedStep], left: Int) {
        try await aiTrip(thinking: .milliseconds(1100))
        guard let g = goals[goalID], !g.isReached, from <= to else { throw AIFailure.failed }
        let left = try spend(1200)
        let start = from < today ? today : from
        let span = max(0, to.days(since: start))
        return ([
            PlannedStep(title: "Look back at how far you’ve come", day: start, minutes: 20),
            PlannedStep(title: "Take the next small step", day: start.adding(days: span / 2), minutes: 45),
            PlannedStep(title: "Plan the stretch after this one", day: start.adding(days: span), minutes: 30),
        ], left)
    }

    // MARK: Sizes

    func guessSize(title: String) async throws -> SizeGuess {
        try await aiTrip(thinking: .milliseconds(500))
        let words = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { throw AIFailure.failed }
        _ = try spend(120)
        let size = Self.guess(words)
        let key = Sizes.sameTitle(words)
        let like = tasks.values.filter { $0.size == size && $0.date <= today && Sizes.sameTitle($0.title) != key }
            .max { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
        return SizeGuess(size: size, like: like.map { SizeGuess.Like(title: $0.title, date: $0.date) },
                         split: size >= Parts.splitFrom ? Self.offer : nil)
    }

    func guessSizes(ids: [String]) async throws -> SizeGuesses {
        try await aiTrip(thinking: .milliseconds(600))
        let todo = ids.prefix(Sizes.batch).filter { tasks[$0].map { $0.size == nil } == true }
        guard !todo.isEmpty else { return SizeGuesses(sizes: [:], splits: [:], failure: nil) }
        _ = try spend(200 + 40 * todo.count)
        var sizes: [String: Int] = [:]
        var splits: [String: [SplitPart]] = [:]
        for id in todo {
            guard var t = tasks[id] else { continue }
            let guessed = Self.guess(t.title)
            t.size = guessed
            t.sizeBy = .ai
            sizes[id] = guessed
            if guessed >= Parts.splitFrom, !t.done, t.parts == nil, t.split == nil {
                t.split = Self.offer
                splits[id] = Self.offer
            }
            tasks[id] = t
        }
        return SizeGuesses(sizes: sizes, splits: splits, failure: nil)
    }

    /// The demo's "Claude": a size from the words in a title.
    static func guess(_ title: String) -> Int {
        let words = Sizes.sameTitle(title).split(separator: " ").map(String.init)
        let big: Set = ["move", "renovate", "launch", "redesign", "build", "organize", "planning", "rebuild"]
        let real: Set = ["write", "prepare", "draft", "review", "plan", "study", "clean", "fix", "research"]
        let quick: Set = ["call", "text", "reply", "email", "pay", "send", "buy", "book", "water", "pick", "check"]
        if words.contains(where: { big.contains($0) }) { return 4 }
        if words.contains(where: { real.contains($0) }) { return words.count > 4 ? 3 : 2 }
        if let first = words.first, quick.contains(first) { return words.count <= 3 ? 0 : 1 }
        return words.count <= 2 ? 1 : 2
    }

    /// The parts the demo offers for a big task.
    static let offer = [
        SplitPart(title: "List what it takes", size: 1),
        SplitPart(title: "Do the first half", size: 3),
        SplitPart(title: "Do the rest", size: 3),
        SplitPart(title: "Check it over and wrap up", size: 1),
    ]

    // MARK: Sample data

    static let user = AppUser(name: "Alex Morgan", email: "alex@example.com", image: nil)

    /// A believable few weeks: mostly-finished past days, a couple of loose ends, a planned future.
    static func sample(today: DayKey) -> [TaskItem] {
        var out: [TaskItem] = []
        var n = 0
        func add(_ offset: Int, _ title: String, _ notes: String = "", done: Bool) {
            n += 1
            let day = today.adding(days: offset)
            let created = day.date().addingTimeInterval(Double(8 * 3600 + n * 97))
            let stamp = TaskItem.timestamp(created)
            out.append(TaskItem(id: String(format: "00000000-0000-4000-8000-%012d", n), date: day, title: title, notes: notes, done: done, createdAt: stamp, updatedAt: stamp))
        }
        let past: [[(String, String)]] = [
            [("Plan the week", "Three things that matter most"), ("Gym — upper body", ""), ("Reply to Sam about the offsite", "")],
            [("Send the invoice to Northwind", ""), ("Grocery run", "Oat milk, lemons, rice"), ("Read 20 pages", "")],
            [("Review Q4 roadmap draft", "Leave comments by Friday"), ("Call the dentist", ""), ("Water the plants", "")],
            [("Write the project update", ""), ("Pay the electricity bill", ""), ("Book flights for March", "Window seat"), ("Stretch for 10 minutes", "")],
            [("Clean up the downloads folder", ""), ("Prepare slides for Monday", "")],
        ]
        // The past four weeks: a handful of tasks most days, nearly all done.
        for offset in stride(from: -27, through: -1, by: 1) {
            let set = past[(offset + 27) % past.count]
            let count = offset % 7 == 0 ? 1 : set.count
            for (i, item) in set.prefix(count).enumerated() {
                let done = !(offset == -2 && i == 2) && !(offset == -4 && i == 1) && (offset * 7 + i * 3) % 11 != 0
                add(offset, item.0, item.1, done: done)
            }
        }
        add(0, "Plan the week", "Three things that matter most", done: true)
        add(0, "Send the proposal to Dana", "Attach the updated budget", done: true)
        add(0, "Review the design feedback", "", done: false)
        add(0, "Call Mom", "", done: false)
        add(0, "30-minute walk", "", done: false)
        add(1, "Dentist at 10:00", "Bring the insurance card", done: false)
        add(1, "Draft the newsletter", "", done: false)
        add(2, "Team retro", "", done: false)
        add(4, "Pick up the dry cleaning", "", done: false)
        add(8, "Quarterly planning", "Book a room", done: false)
        return out
    }

    /// Sizes for the sample tasks, by title: most picked by the person, some guessed by Claude; a few have none yet.
    private static let sampleSizes: [String: TaskSize] = [
        "Plan the week": TaskSize(1),
        "Gym — upper body": TaskSize(2),
        "Reply to Sam about the offsite": TaskSize(0),
        "Send the invoice to Northwind": TaskSize(1, by: .ai),
        "Grocery run": TaskSize(1),
        "Read 20 pages": TaskSize(1, by: .ai),
        "Review Q4 roadmap draft": TaskSize(3, by: .ai),
        "Call the dentist": TaskSize(0),
        "Write the project update": TaskSize(2),
        "Pay the electricity bill": TaskSize(0, by: .ai),
        "Book flights for March": TaskSize(1),
        "Clean up the downloads folder": TaskSize(1, by: .ai),
        "Prepare slides for Monday": TaskSize(3),
        "Send the proposal to Dana": TaskSize(2),
        "Review the design feedback": TaskSize(3),
        "Call Mom": TaskSize(1),
        "Dentist at 10:00": TaskSize(2, by: .ai),
        "Draft the newsletter": TaskSize(3, by: .ai),
        "Team retro": TaskSize(2),
        "Quarterly planning": TaskSize(4, by: .ai),
    ]

    /// The sample tasks with their sizes, today's design review in parts (half of them done) and Claude's offer of parts
    /// for the big planning session ahead. Titles, days and what is done stay as `sample` has them.
    static func dressed(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.map { (t: TaskItem) -> TaskItem in
            var out = t
            if let size = sampleSizes[t.title] {
                out.size = size.value
                out.sizeBy = size.by
            }
            if t.title == "Review the design feedback" && !t.done {
                out.parts = [
                    TaskPart(id: "fb-read", title: "Read through the comments", size: 1, done: true),
                    TaskPart(id: "fb-group", title: "Group them by screen", size: 1, done: true),
                    TaskPart(id: "fb-answer", title: "Answer the open questions", size: 2),
                    TaskPart(id: "fb-mockups", title: "Update the mockups", size: 2),
                ]
            }
            if t.title == "Quarterly planning" {
                out.split = [
                    SplitPart(title: "Collect last quarter’s numbers", size: 2),
                    SplitPart(title: "Draft three goals for the next one", size: 3),
                    SplitPart(title: "Book a room and send the invite", size: 1),
                    SplitPart(title: "Share the plan for comments", size: 1),
                ]
            }
            return out
        }
    }

    /// Goals and what goes with them, for the seed.
    struct GoalSeed {
        var goals: [Goal] = []
        var tasks: [TaskItem] = []
        var steps: [GoalStep] = []
        var obstacles: [Obstacle] = []
        var doneEarlier: [String: Int] = [:]
    }

    /// Four goals in progress (a day, a month, a year and no deadline; two planned by the AI), two reached, their steps
    /// done over the past weeks (never on today) and planned ahead, steps on offer this week, obstacles ahead.
    static func goalSample(today: DayKey) -> GoalSeed {
        var seed = GoalSeed()
        var taskCount = 0
        var stepCount = 0
        let week = today.startOfWeek
        let lastOfWeek = week.adding(days: 6)

        func stamp(_ offset: Int, hour: Int) -> String {
            TaskItem.timestamp(today.adding(days: offset).date().addingTimeInterval(Double(hour * 3600)))
        }
        func addGoal(_ n: Int, _ title: String, _ notes: String, due: Due?, ai: Bool, made: Int, reached: Int? = nil, earlier: Int = 0) -> String {
            let id = String(format: "00000000-0000-4000-9000-%012d", n)
            seed.goals.append(Goal(id: id, title: title, notes: notes, due: due, ai: ai, plannedWeek: ai ? week : nil,
                                   reachedAt: reached.map { stamp($0, hour: 18) }, createdAt: stamp(made, hour: 9),
                                   updatedAt: stamp(reached ?? made, hour: 18)))
            seed.doneEarlier[id] = earlier
            return id
        }
        func addSteps(_ goalID: String, _ list: [(Int, String, Int)], done: Bool, by: SizeBy) {
            for (offset, title, size) in list {
                taskCount += 1
                seed.tasks.append(TaskItem(id: String(format: "00000000-0000-4000-8000-%012d", 500 + taskCount), date: today.adding(days: offset),
                                           title: title, notes: "", done: done, createdAt: stamp(offset, hour: 7),
                                           updatedAt: stamp(offset, hour: done ? 19 : 7), goalID: goalID, size: size, sizeBy: by))
            }
        }
        func offerStep(_ goalID: String, _ day: DayKey, _ title: String, minutes: Int) {
            stepCount += 1
            seed.steps.append(GoalStep(id: String(format: "00000000-0000-4000-a000-%012d", stepCount), goalID: goalID, title: title,
                                       day: min(max(day, week), lastOfWeek), minutes: minutes))
        }
        func addObstacle(_ goalID: String, _ offset: Int, _ title: String, why: String, step: String) {
            let id = String(format: "00000000-0000-4000-b000-%012d", seed.obstacles.count + 1)
            seed.obstacles.append(Obstacle(id: id, goalID: goalID, day: today.adding(days: offset), title: title, why: why, step: step))
        }

        let marathon = addGoal(1, "Run a half marathon", "Finish under 2:15, without walking.",
                               due: Due(date: today.adding(days: 74), kind: .day), ai: true, made: -52)
        addSteps(marathon, [
            (-49, "Easy run, 4 km", 1), (-45, "Intervals, 6 × 400 m", 2), (-42, "Long run, 8 km", 2),
            (-38, "Easy run, 5 km", 1), (-35, "Long run, 9 km", 2), (-31, "Intervals, 8 × 400 m", 2),
            (-28, "Long run, 10 km", 3), (-24, "Easy run, 6 km", 1), (-21, "Tempo run, 5 km", 2),
            (-17, "Long run, 11 km", 3), (-14, "Easy run, 6 km", 1), (-10, "Intervals, 5 × 800 m", 2),
            (-7, "Long run, 11 km", 3), (-3, "Easy run, 5 km", 1),
        ], done: true, by: .ai)
        addSteps(marathon, [(2, "Long run, 12 km", 3), (6, "Tempo run, 6 km", 2)], done: false, by: .ai)
        offerStep(marathon, week, "Strength: squats and lunges", minutes: 30)
        offerStep(marathon, today, "Easy run, 5 km", minutes: 40)

        let spanish = addGoal(2, "Speak Spanish with confidence", "Talk with Lucia’s family without switching to English.",
                              due: Due(date: today.addingMonths(5).adding(days: -1), kind: .month), ai: true, made: -120, earlier: 9)
        addSteps(spanish, [
            (-75, "Spanish lesson, unit 5", 2), (-61, "Spanish lesson, unit 6", 2), (-54, "Flashcards, 15 minutes", 1),
            (-47, "Spanish lesson, unit 7", 2), (-40, "Spanish lesson, unit 8", 2), (-33, "Flashcards, 15 minutes", 1),
            (-26, "Spanish lesson, unit 9", 2), (-19, "Coffee chat with Lucia in Spanish", 2), (-12, "Spanish lesson, unit 10", 2),
            (-5, "Flashcards, 15 minutes", 1), (-2, "Spanish lesson, unit 11", 2),
        ], done: true, by: .ai)
        addSteps(spanish, [(4, "Spanish lesson, unit 12", 2)], done: false, by: .ai)
        offerStep(spanish, today.adding(days: 1), "Practice the past tense", minutes: 20)
        offerStep(spanish, today.adding(days: 2), "Watch an episode with Spanish subtitles", minutes: 45)

        let story = addGoal(3, "Write a short story", "Ten pages, finished and shared with the writing group.",
                            due: Due(date: DayKey(year: today.year + 1, month: 12, day: 31), kind: .year), ai: false, made: -20)
        addSteps(story, [(-18, "Write the opening scene", 3), (-11, "Sketch the two main characters", 2), (-4, "Write 500 words", 2)],
                 done: true, by: .me)
        addSteps(story, [(5, "Outline the second half", 2)], done: false, by: .me)

        let balcony = addGoal(4, "Bring the balcony garden back", "", due: nil, ai: false, made: -9)
        addSteps(balcony, [(-6, "Buy soil and two planters", 1)], done: true, by: .me)
        addSteps(balcony, [(3, "Repot the herbs", 1)], done: false, by: .me)

        let books = addGoal(5, "Read 12 books this year", "", due: Due(date: DayKey(year: today.year, month: 12, day: 31), kind: .year),
                            ai: false, made: -200, reached: -10, earlier: 10)
        addSteps(books, [(-25, "Read 50 pages", 1), (-10, "Finish the twelfth book", 2)], done: true, by: .me)

        let flat = addGoal(6, "Move to the new flat", "", due: Due(date: today.adding(days: -38), kind: .day), ai: false, made: -110,
                           reached: -40, earlier: 14)
        addSteps(flat, [(-44, "Pack the kitchen", 3), (-40, "Hand back the old keys", 1)], done: true, by: .me)

        addObstacle(marathon, 24, "The long runs get long", why: "Past 15 km, tired legs and busy weekends make most plans slip.",
                    step: "Book a rest day after each long run")
        addObstacle(marathon, 66, "Race week nerves", why: "The last week is when people train too hard or sleep too little.",
                    step: "Plan an easy final week")
        addObstacle(spanish, 35, "The plateau after unit 12", why: "Grammar gets harder while new words come slower, and many stop here.",
                    step: "Book a weekly call with a tutor")
        addObstacle(story, 45, "The middle sags", why: "Halfway through, a story loses its pull when the second half isn’t planned.",
                    step: "Outline the second half in five lines")
        return seed
    }

    /// Summaries kept for last week and last month, as if written when each ended.
    static func summarySample(today: DayKey, tasks: [TaskItem]) -> [SavedSummary] {
        func done(_ start: DayKey, _ end: DayKey) -> Int {
            tasks.filter { $0.done && $0.date >= start && $0.date <= end }.count
        }
        let weekStart = today.startOfWeek.adding(days: -7)
        let weekEnd = weekStart.adding(days: 6)
        let monthStart = today.startOfMonth.addingMonths(-1)
        let monthEnd = today.startOfMonth.adding(days: -1)
        let weekDone = done(weekStart, weekEnd)
        let monthDone = done(monthStart, monthEnd)
        return [
            SavedSummary(id: "00000000-0000-4000-c000-000000000002", period: .week, start: weekStart, end: weekEnd,
                         label: Dates.shortRange(weekStart, weekEnd, thisYear: today.year), done: weekDone,
                         summary: AISummary(headline: "\(weekDone) tasks done, with the runs kept up all week.",
                                            points: ["Mornings carried most of it.", "Two small tasks moved from day to day.",
                                                     "Every day had something done."],
                                            next: "Put the task you keep moving first on Monday."),
                         tokens: 2650, createdAt: TaskItem.timestamp(weekEnd.adding(days: 1).date().addingTimeInterval(9 * 3600))),
            SavedSummary(id: "00000000-0000-4000-c000-000000000001", period: .month, start: monthStart, end: monthEnd,
                         label: "\(Dates.months[monthStart.month - 1]) \(monthStart.year)", done: monthDone,
                         summary: AISummary(headline: "\(monthDone) tasks done in \(Dates.months[monthStart.month - 1]), steady from start to end.",
                                            points: ["The second week was the busiest.", "Spanish lessons went on every week.",
                                                     "Few tasks were left open."],
                                            next: "Keep one evening a week free for the story."),
                         tokens: 3120, createdAt: TaskItem.timestamp(monthEnd.adding(days: 1).date().addingTimeInterval(10 * 3600))),
        ]
    }
}
