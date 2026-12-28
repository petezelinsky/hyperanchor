import Foundation

/// An in-memory server with sample tasks around today, for `-demo` / `-uitest` launches (no network,
/// no account). Behaves like the real API, including validation, so the app's sync path runs unchanged.
actor DemoBackend: Backend {
    /// Internal, not private: the agent's demo (DemoAgent.swift) reads the tasks.
    var tasks: [String: TaskItem] = [:]
    private var goals: [String: Goal] = [:]
    private var steps: [String: GoalStep] = [:]
    /// What Claude saw coming on the way to the goals, and the ones taken off the Roadmap.
    private var obstacles: [String: Obstacle] = [:]
    private var obstaclesOff: Set<String> = []
    /// Which task took up which suggested step (for taking it back).
    private var stepOfTask: [String: String] = [:]
    let latency: Duration
    private let today: DayKey
    /// Simulates losing the connection (`-offline`).
    private var offline: Bool

    /// `rich`: the demo someone looks around in (`-demo`, not the UI tests): a whole year behind, more goals, and
    /// summaries already written.
    init(today: DayKey, seed: Bool = true, rich: Bool = false, latency: Duration = .milliseconds(120), offline: Bool = false) {
        self.latency = latency
        self.today = today
        self.offline = offline
        if seed {
            for t in Self.sample(today: today) + Self.history(today: today, from: rich ? -730 : -182) { tasks[t.id] = t }
            let (goals, steps, linked) = Self.sampleGoals(today: today)
            for g in goals { self.goals[g.id] = g }
            for s in steps { self.steps[s.id] = s }
            for t in linked { tasks[t.id] = t }
            for o in Self.sampleObstacles(today: today) { obstacles[o.id] = o }
        }
        if seed && rich {
            let (goals, linked) = Self.moreGoals(today: today)
            for g in goals { self.goals[g.id] = g }
            for t in linked { tasks[t.id] = t }
            summaries = Self.writtenSummaries(today: today, tasks: Array(tasks.values)).map { ($0, false) }
            tokensUsed = 6240
        }
        tasks = tasks.mapValues(DemoWords.here)
        goals = goals.mapValues(DemoWords.here)
        steps = steps.mapValues(DemoWords.here)
        obstacles = obstacles.mapValues(DemoWords.here)
        summaries = summaries.map { (DemoWords.here($0.0), $0.1) }
        // (Someone new has used nothing yet, and said nothing.)
        if !seed { (tokensUsed, agentNotes) = (0, "") }
    }

    func setOffline(_ value: Bool) { offline = value }

    nonisolated func setToken(_ token: String?) {}

    func roundTrip() async throws {
        try await Task.sleep(for: latency)
        if offline { throw APIError.offline }
    }

    /// The same for the calls to the AI, which name their failures themselves.
    private func aiTrip() async throws {
        do { try await roundTrip() } catch APIError.offline { throw AIFailure.offline }
    }

    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) {
        try await roundTrip()
        let asked = tasks.values.filter { $0.date >= from && $0.date <= to }.sorted { $0.createdAt < $1.createdAt }
        return (asked, tasks.values.map(\.date).min())
    }

    func createTask(_ task: TaskItem, stepId: String?) async throws {
        try await roundTrip()
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !title.isLonger(than: TaskItem.titleMax) else { throw APIError.server(status: 400, message: "Invalid title") }
        if tasks[task.id] == nil {
            tasks[task.id] = task
            if let stepId, var step = steps[stepId] {
                step.state = .added
                steps[stepId] = step
                stepOfTask[task.id] = stepId
            }
        }
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        try await roundTrip()
        guard let t = tasks[id] else { throw APIError.server(status: 404, message: "Not found") }
        if let title = patch.title, title.allSatisfy(\.isWhitespace) { throw APIError.server(status: 400, message: "Invalid title") }
        var updated = patch.applied(to: t)
        updated.updatedAt = TaskItem.timestamp()
        tasks[id] = updated
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        try await roundTrip()
        tasks[id] = nil
        if stepBack, let stepId = stepOfTask.removeValue(forKey: id), var step = steps[stepId], step.state == .added {
            step.state = .new
            steps[stepId] = step
        }
    }

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        try await roundTrip()
        return ("demo", Self.user)
    }

    func deleteAccount(appleAuthorizationCode: String?) async throws {
        try await eraseData()
    }

    func eraseData() async throws {
        try await roundTrip()
        tasks.removeAll()
        goals.removeAll()
        steps.removeAll()
        stepOfTask.removeAll()
        obstacles.removeAll()
        obstaclesOff.removeAll()
        summaries.removeAll()
    }

    /// Settings → Account → Name: the server keeps nothing else of it here.
    func rename(to name: String) async throws {
        try await roundTrip()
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
            .map { [$0.date.description, cell($0.title), cell($0.notes), $0.done ? "yes" : "no", $0.createdAt, $0.updatedAt, cell($0.goalId.flatMap { goals[$0]?.title } ?? ""),
                    $0.size?.tag ?? ""].joined(separator: ",") }
        return Data(("\u{FEFF}" + (["date,title,notes,done,created,updated,goal,size"] + rows).joined(separator: "\r\n") + "\r\n").utf8)
    }

    var tokensUsed = 1840
    let tokenLimit = UsageSummary.allowance
    /// What the agent was told to remember, and what it has used of its own tokens today (DemoAgent.swift).
    var agentNotes = tr("No calls before ten") + "."
    var agentSpent = 0
    /// Claude doesn't answer (`-aiSilent`).
    var agentSilent = false
    var openGoals: [Goal] { goals.values.filter { !$0.reached }.sorted { $0.createdAt < $1.createdAt } }

    func usage() async throws -> Usage {
        try await roundTrip()
        return Usage(today: .init(used: tokensUsed, left: max(0, tokenLimit - tokensUsed), limit: tokenLimit),
                     features: .init(voice: true, transcribe: true, summary: true, goals: true))
    }

    /// The last days as a person who speaks a few tasks most days would have used them, today last.
    func usage(history days: Int) async throws -> Usage {
        var usage = try await usage()
        let past = [3120, 0, 5400, 2210, 8960, 0, 0, 4300, 1250, 6800, tokenLimit, 2900, 0, 3650, 4980, 0, 7120, 2240, 980, 0]
        usage.history = (0..<days).reversed().map { back in
            let tokens = back == 0 ? tokensUsed : past[back % past.count]
            return Usage.Day(day: today.adding(days: -back).rawValue, tokens: tokens, requests: tokens == 0 ? 0 : max(1, tokens / 1400))
        }
        return usage
    }

    func spend(_ tokens: Int) throws -> Int {
        guard tokenLimit - tokensUsed >= tokens else { throw AIFailure.limit }
        tokensUsed += tokens
        return tokenLimit - tokensUsed
    }

    /// The summaries written, oldest first (`ai_summaries`); a deleted one keeps its line, emptied, with the count of
    /// tasks done when it was written (`deleted`).
    private var summaries: [(saved: SavedSummary, deleted: Bool)] = []

    /// As the server: a period's summary waits for its tasks done (counted here), and as many again after each one.
    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer {
        try await aiTrip()
        let done = tasks.values.count { $0.done && $0.date >= input.start && $0.date <= input.end }
        let since = summaries.last { $0.saved.period == input.period.rawValue && $0.saved.start == input.start }?.saved.done
        if input.period.toUnlock(done: done, since: since) > 0 {
            throw SummaryLocked(done: done, need: (since ?? 0) + input.period.unlock)
        }
        // Long enough to see Claude reading (the unit tests ask with no delay at all).
        if latency > .zero { try? await Task.sleep(for: .milliseconds(1200)) }
        let left = try spend(2800)
        let best = input.series.max { $0.done < $1.done }
        let summary = AISummary(
            headline: "\(input.done) of \(input.planned) done \(input.current ? "so far" : "in all"), most of it early in the \(input.period.rawValue).",
            points: [
                best.map { "\($0.label) carried the most, with \($0.done) of \($0.planned) done." } ?? "Most days had something done.",
                input.openTitles.first.map { "“\($0.title)” is still open." } ?? "Nothing was left open.",
                "Days with something done: \(input.activeDays) of \(input.elapsedDays).",
            ],
            next: "Put the one thing you keep moving first on the first day of the next \(input.period.rawValue)."
        )
        let saved = SavedSummary(id: TaskItem.newID(), period: input.period.rawValue, start: input.start, end: input.end, label: input.label,
                                 done: done, summary: summary, tokens: 2800, createdAt: TaskItem.timestamp())
        summaries.append((saved, false))
        return SummaryAnswer(summary: summary, saved: saved, tokens: 2800, left: left)
    }

    func summaryState(period: Stats.Period, start: DayKey) async throws -> SummaryState {
        try await roundTrip()
        return summaryState(period.rawValue, start)
    }

    func summaryStates(_ keys: [String]) async throws -> [String: SummaryState] {
        try await roundTrip()
        var states: [String: SummaryState] = [:]
        for key in keys.prefix(8) {
            let parts = key.split(separator: ":")
            guard parts.count == 2, let start = DayKey(String(parts[1])) else { continue }
            states[key] = summaryState(String(parts[0]), start)
        }
        return states
    }

    func summaries() async throws -> [SavedSummary] {
        try await roundTrip()
        return summaries.filter { !$0.deleted }.map(\.saved).reversed()
    }

    /// The apps connected through the connector: none, unless the launch names some (`-connected claude,cursor`).
    private var connected: [ConnectedApp] = []

    func setConnected(_ apps: [String]) {
        connected = apps.enumerated().map { i, app in
            let name = switch app { case "claude": "Claude"; case "code": "Claude Code"; default: app.capitalized }
            let at = { (hours: Double) in TaskItem.timestamp(Date.now.addingTimeInterval(-hours * 3600)) }
            return ConnectedApp(id: app, name: name, connectedAt: at(Double(i + 3) * 100), usedAt: at(Double(i) * 48 + 0.2), claude: app == "claude")
        }
    }

    func connections() async throws -> [ConnectedApp] {
        try await roundTrip()
        return connected
    }

    func disconnect(id: String) async throws {
        try await roundTrip()
        connected.removeAll { $0.id == id }
    }

    func deleteSummary(id: String) async throws {
        try await roundTrip()
        // Already gone: as the server's 404, nothing to do.
        guard let i = summaries.firstIndex(where: { $0.saved.id == id && !$0.deleted }) else { return }
        summaries[i].deleted = true
    }

    private func summaryState(_ period: String, _ start: DayKey) -> SummaryState {
        let lines = summaries.filter { $0.saved.period == period && $0.saved.start == start }
        return SummaryState(current: lines.last { !$0.deleted }?.saved, since: lines.last?.saved.done,
                            total: summaries.count { !$0.deleted })
    }

    // MARK: Sizes and goals

    /// As the server does (`knownSize`, `likeOf` in src/lib/sizeGuess.ts): a title the person sized before is answered
    /// from that; otherwise the demo's own sense of size, likened to the latest task of that size sharing a word with it.
    /// Guesses have their own budget on the server, so the day's allowance isn't touched.
    func guessSize(title: String) async throws -> SizeGuess {
        try await aiTrip()
        try? await Task.sleep(for: .milliseconds(250))
        let key = Self.sameTitle(title)
        let same = tasks.values.filter { $0.size != nil && Self.sameTitle($0.title) == key }.sorted { $0.updatedAt > $1.updatedAt }
        if let known = same.first(where: { $0.sizeBy == .me }) ?? same.first, let size = known.size {
            return SizeGuess(size: size, like: .init(title: known.title, date: known.date))
        }
        let size = Self.sizeOf(title) ?? .m
        let words = Self.words(title)
        let like = tasks.values
            .filter { $0.size == size && Self.sameTitle($0.title) != key && !Self.words($0.title).isDisjoint(with: words) }
            .max { $0.date < $1.date }
            .map { SizeGuess.Like(title: $0.title, date: $0.date) }
        return SizeGuess(size: size, like: like, split: size.rawValue >= Parts.splitFrom.rawValue ? Self.splitOf(title) : nil)
    }

    /// Sizes the tasks that have none yet and keeps each as Claude's guess (a size the person picked is never touched).
    func guessSizes(ids: [String]) async throws -> SizeBatch {
        try await aiTrip()
        try? await Task.sleep(for: .milliseconds(300))
        var sizes: [String: TaskSize] = [:]
        var splits: [String: [SplitPart]] = [:]
        for id in Set(ids) {
            guard var t = tasks[id], t.size == nil else { continue }
            t.size = Self.sizeOf(t.title) ?? .m
            t.sizeBy = .ai
            // A big task that is several jobs comes with the parts Claude offers, kept on it as the server keeps them.
            if let size = t.size, size.rawValue >= Parts.splitFrom.rawValue, !t.done, t.parts == nil, let split = Self.splitOf(t.title) {
                t.split = split
                splits[id] = split
            }
            tasks[id] = t
            sizes[id] = t.size
        }
        return SizeBatch(sizes: sizes, splits: splits)
    }

    /// As the server: found in the person's own tasks each time it is asked for.
    func habits(for day: DayKey, today: DayKey) async throws -> DayHabits {
        try await roundTrip()
        let from = day.adding(days: -Suggest.habitDays), to = day.adding(days: Suggest.habitAhead)
        let past = tasks.values.filter { $0.date >= from && $0.date <= to }
            .sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
            .map { Suggest.Past(title: $0.title, date: $0.date, done: $0.done, goalId: $0.goalId) }
        return DayHabits(habits: Suggest.habitsFor(day, today: today, past: past), usual: Suggest.usualDay(today, past: past))
    }

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        try await roundTrip()
        let list = goals.values.sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id < $1.id }.map { g -> Goal in
            var g = g
            g.doneBefore = tasks.values.count { $0.goalId == g.id && $0.done && $0.date < from }
            return g
        }
        let linked = tasks.values.filter { $0.goalId != nil && $0.date >= from }.sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
        let end = week.adding(days: 6)
        let offered = steps.values.filter { $0.state == .new && $0.day >= week && $0.day <= end }.sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
        return GoalsSnapshot(goals: list, tasks: linked, steps: offered)
    }

    func createGoal(_ goal: Goal) async throws -> Goal {
        try await roundTrip()
        if let had = goals[goal.id] { return had }
        guard goals.count < Goal.max else { throw APIError.server(status: 422, message: "too_many") }
        var g = goal
        g.doneBefore = 0
        goals[g.id] = g
        return g
    }

    func updateGoal(id: String, patch: GoalPatch) async throws -> Goal {
        try await roundTrip()
        guard let g = goals[id] else { throw APIError.server(status: 404, message: "Not found") }
        var updated = patch.applied(to: g)
        updated.updatedAt = TaskItem.timestamp()
        goals[id] = updated
        return updated
    }

    func deleteGoal(id: String) async throws {
        try await roundTrip()
        goals[id] = nil
        for (k, t) in tasks where t.goalId == id { tasks[k]?.goalId = nil }
        for (k, s) in steps where s.goalId == id { steps[k] = nil }
    }

    func planSteps(today: DayKey, weekStart: Int) async throws -> StepPlan {
        try await aiTrip()
        let week = today.startOfWeek
        // Four at a time, the soonest first (`PLAN_BATCH` on the server); `more` asks for another call.
        let waiting = goals.values.filter { $0.ai && !$0.reached && GoalMath.needsPlan($0.plannedWeek, week: week) }
            .sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?) where x != y: x < y
                case (.some, nil): true
                case (nil, .some): false
                default: a.createdAt < b.createdAt
                }
            }
        let due = waiting.prefix(4)
        var planned: [String] = []
        if !due.isEmpty {
            try? await Task.sleep(for: .milliseconds(900))
            let left = try spend(260 * due.count)
            _ = left
            let days = (0..<7).map { today.adding(days: $0) }.filter { $0.startOfWeek == week }
            for g in due {
                goals[g.id]?.plannedWeek = week
                planned.append(g.id)
                for (i, (title, minutes)) in Self.ideas(for: g.title).prefix(2).enumerated() {
                    let s = GoalStep(id: TaskItem.newID(), goalId: g.id, title: title, day: days[min(i * 2, days.count - 1)], minutes: minutes, state: .new)
                    steps[s.id] = s
                }
            }
        }
        let end = week.adding(days: 6)
        let offered = steps.values.filter { $0.state == .new && $0.day >= week && $0.day <= end }.sorted { $0.day < $1.day }
        return StepPlan(week: week, planned: planned, steps: offered, more: waiting.count > due.count, left: tokenLimit - tokensUsed)
    }

    func setStepState(id: String, state: GoalStep.State) async throws {
        try await roundTrip()
        steps[id]?.state = state
    }

    /// The obstacles of the goals still open, soonest first (without the ones taken off).
    private func openObstacles() -> [Obstacle] {
        obstacles.values.filter { !obstaclesOff.contains($0.id) && goals[$0.goalId].map { !$0.reached } == true }
            .sorted { $0.day != $1.day ? $0.day < $1.day : $0.id < $1.id }
    }

    func fetchObstacles() async throws -> [Obstacle] {
        try await roundTrip()
        return openObstacles()
    }

    func lookForObstacles(today: DayKey) async throws -> (obstacles: [Obstacle], more: Bool) {
        try await aiTrip()
        // The demo's Claude has looked already: what it saw is what there is.
        return (openObstacles(), false)
    }

    func setObstacleRemoved(id: String, removed: Bool) async throws {
        try await roundTrip()
        guard obstacles[id] != nil else { throw APIError.server(status: 404, message: "Not found") }
        if removed { obstaclesOff.insert(id) } else { obstaclesOff.remove(id) }
    }

    func planStretch(goalId: String, today: DayKey, from: DayKey, to: DayKey) async throws -> [PlanIdea] {
        try await aiTrip()
        guard let goal = goals[goalId], !goal.reached else { throw AIFailure.failed }
        try? await Task.sleep(for: .milliseconds(900))
        _ = try spend(320)
        // About a step a week, three at most, in the stretch's last four weeks for a goal with a date (its next four for
        // one without), as the server picks them.
        let length = to.days(since: from) + 1
        let first = goal.due != nil && length > 28 ? to.adding(days: -27) : from
        let days = min(28, to.days(since: first) + 1)
        let want = max(1, min(3, Int((Double(length) / 7).rounded())))
        let ideas = Self.ideas(for: goal.title) + [(DemoWords.here("Look back at the last month and pick the next step"), 25)]
        return (0..<want).map { i in
            let idea = ideas[i % ideas.count]
            return PlanIdea(title: idea.0, day: first.adding(days: min(days - 1, (days * (2 * i + 1)) / (2 * want))), minutes: idea.1)
        }
    }

    // MARK: Sample data

    static let user = AppUser(name: "Alex Morgan", email: "alex@example.com", image: nil)

    private static let stopWords: Set<String> = ["the", "and", "for", "with", "from", "into", "your", "our", "this", "that", "about", "before", "after"]

    /// A title as two writings of it are told to be the same (`sameTitle` in src/lib/sizes.ts).
    private static func sameTitle(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 2 && !stopWords.contains($0) })
    }

    /// The demo's own sense of size: by the words a task starts with.
    static func sizeOf(_ title: String) -> TaskSize? {
        let t = DemoWords.english(title).lowercased()
        let rules: [(TaskSize, [String])] = [
            (.xs, ["water the plants", "back up", "pick up", "order", "stretch", "tidy"]),
            (.s, ["call", "reply", "pay", "send", "book", "buy", "grocery", "read 20"]),
            (.xl, ["write the about", "refactor", "quarterly", "two case studies", "long run"]),
            (.xxl, ["race day", "launch", "move house"]),
            (.l, ["slides", "draft", "write", "prepare", "review q4", "project update", "team retro", "hill"]),
            (.m, ["plan", "review", "walk", "gym", "laundry", "clean", "dentist", "easy", "tempo", "intervals", "newsletter", "update"]),
        ]
        for (size, keys) in rules where keys.contains(where: { t.contains($0) }) { return size }
        return nil
    }

    /// The parts the demo's Claude offers for a big task that is several different jobs (3 to 5, L at most); nil for one
    /// that is one job, however big.
    static func splitOf(_ title: String) -> [SplitPart]? {
        split(DemoWords.english(title).lowercased())?.map { SplitPart(title: DemoWords.here($0.title), size: $0.size) }
    }

    private static func split(_ t: String) -> [SplitPart]? {
        if t.contains("about page") || t.contains("website") || t.contains("site") {
            return [SplitPart(title: "Gather what to say", size: .m), SplitPart(title: "Write the first draft", size: .l),
                    SplitPart(title: "Pick a photo", size: .s), SplitPart(title: "Read it aloud and trim", size: .s)]
        }
        if t.contains("move house") {
            return [SplitPart(title: "Book the movers", size: .s), SplitPart(title: "Pack the books", size: .m),
                    SplitPart(title: "Change the address", size: .s), SplitPart(title: "Pack the kitchen", size: .l)]
        }
        if t.contains("quarterly") || t.contains("refactor") {
            return [SplitPart(title: "List what changed", size: .m), SplitPart(title: "Sketch the plan", size: .l),
                    SplitPart(title: "Ask for feedback", size: .s)]
        }
        return nil
    }

    private static func ideas(for goal: String) -> [(String, Int)] {
        english(for: DemoWords.english(goal).lowercased()).map { (DemoWords.here($0.0), $0.1) }
    }

    private static func english(for g: String) -> [(String, Int)] {
        if g.contains("marathon") || g.contains("run") { return [("Easy 5 km before breakfast", 35), ("Stretch and foam roll", 20)] }
        if g.contains("portfolio") || g.contains("site") { return [("Pick the six best projects", 45), ("Write the first case study outline", 60)] }
        if g.contains("polish") { return [("Ten minutes of flashcards", 10), ("Order coffee in Polish", 15)] }
        return [("Write down the very next step", 15), ("Spend 30 minutes on it", 30)]
    }

    /// A believable few weeks: mostly-finished past days, a couple of loose ends, a planned future.
    static func sample(today: DayKey) -> [TaskItem] {
        var out: [TaskItem] = []
        var n = 0
        func add(_ offset: Int, _ title: String, _ notes: String = "", done: Bool) {
            n += 1
            let day = today.adding(days: offset)
            let created = day.date().addingTimeInterval(Double(8 * 3600 + n * 97))
            let stamp = TaskItem.timestamp(created)
            out.append(TaskItem(id: String(format: "00000000-0000-4000-8000-%012d", n), date: day, title: title, notes: notes, done: done,
                                size: sizeOf(title), createdAt: stamp, updatedAt: stamp))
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
        // (A week that goes well.)
        for (offset, title) in [(-4, "Answer the landlord"), (-3, "Run 5 km"), (-3, "Back up the photos"), (-2, "Book the train"), (-1, "Fix the bike light"),
                                (-1, "Order a water filter"), (-1, "Call the bank")] {
            add(offset, title, done: true)
        }
        add(0, "Plan the week", "Three things that matter most", done: true)
        add(0, "Send the proposal to Dana", "Attach the updated budget", done: true)
        add(0, "Review the design feedback", "", done: false)
        add(0, "Call Mom", "", done: false)
        add(0, "30-minute walk", "", done: false)
        // A big task under way in parts, and one Claude offers to split.
        add(0, "Launch the new website", "", done: false)
        out[out.count - 1].parts = [
            TaskPart(id: "p1a2b3c4", title: "Write the home page copy", size: .l, done: true),
            TaskPart(id: "p2b3c4d5", title: "Pick the photos", size: .m),
            TaskPart(id: "p3c4d5e6", title: "Set up the domain", size: .s),
            TaskPart(id: "p4d5e6f7", title: "Test on a phone", size: .s),
        ]
        add(0, "Write the about page", "", done: false)
        out[out.count - 1].sizeBy = .ai
        out[out.count - 1].split = splitOf("Write the about page")
        add(1, "Dentist at 10:00", "Bring the insurance card", done: false)
        add(1, "Draft the newsletter", "", done: false)
        add(2, "Team retro", "", done: false)
        add(4, "Pick up the dry cleaning", "", done: false)
        add(8, "Quarterly planning", "Book a room", done: false)
        return out
    }

    /// Five months (a year in the rich demo) before the sample's four weeks, every task done: the road behind you on the Roadmap, the rhythm in
    /// Analytics. Deterministic, so every launch draws the same.
    static func history(today: DayKey, from start: Int = -182) -> [TaskItem] {
        let pool: [String] = [
            "Plan the week", "Reply to Sam", "Gym", "Grocery run", "Write the project update", "Call the bank", "Review the pull request",
            "Water the plants", "Prepare slides for the sync", "Pay the rent", "Back up the laptop", "Read 20 pages", "Draft the newsletter",
            "Clean the kitchen", "Book the dentist", "Update the budget sheet", "Laundry", "Tidy the inbox", "Order printer paper", "Walk 8,000 steps",
        ]
        var out: [TaskItem] = []
        var seed: UInt64 = 20261207
        func next() -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % 1000)
        }
        for offset in stride(from: start, through: -28, by: 1) {
            let day = today.adding(days: offset)
            // Quieter weekends, a lighter stretch in the summer and a busy one before it, a week off in between.
            let base = day.isWeekend ? 1 : 3
            let swing = offset > -110 && offset < -96 ? -2 : offset > -150 && offset < -130 ? 2 : 0
            let count = max(0, base + swing + next() % 3 - 1)
            for i in 0..<count {
                let title = pool[next() % pool.count]
                let created = day.date().addingTimeInterval(Double(8 * 3600 + i * 1800))
                let stamp = TaskItem.timestamp(created)
                // Sizes the person picked where the demo knows the words; Claude's guesses for the rest.
                let known = sizeOf(title)
                out.append(TaskItem(id: String(format: "00000000-0000-4000-9000-%012d", -offset * 10 + i), date: day, title: title, notes: "", done: true,
                                    size: known ?? TaskSize(rawValue: next() % 4), sizeBy: known == nil ? .ai : .me, createdAt: stamp, updatedAt: stamp))
            }
        }
        return out
    }

    /// Three goals in the works and one reached, their steps over the last weeks, and what the AI suggests this week.
    static func sampleGoals(today: DayKey) -> (goals: [Goal], steps: [GoalStep], tasks: [TaskItem]) {
        func iso(_ day: DayKey) -> String { TaskItem.timestamp(day.date().addingTimeInterval(9 * 3600)) }
        func monthEnd(_ ahead: Int) -> DayKey {
            let first = DayKey(year: today.year, month: today.month, day: 1).addingMonths(ahead)
            return DayKey(year: first.year, month: first.month, day: DayKey.daysIn(year: first.year, month: first.month))
        }
        let run = Goal(id: "10000000-0000-4000-8000-000000000001", title: "Half-marathon in April",
                       notes: "Run 21 km with Dana, without walking breaks. I want to feel strong again.",
                       due: monthEnd(4), dueKind: .month, ai: true, plannedWeek: today.startOfWeek, createdAt: iso(today.adding(days: -84)))
        let site = Goal(id: "10000000-0000-4000-8000-000000000002", title: "Portfolio site",
                        notes: "So studios can see my work: six best projects, two case studies and an About page.",
                        due: monthEnd(2), dueKind: .month, createdAt: iso(today.adding(days: -45)))
        let polish = Goal(id: "10000000-0000-4000-8000-000000000003", title: "Speak Polish at the market",
                          notes: "Order, ask and joke at the corner shop without switching to English.",
                          due: monthEnd(5), dueKind: .month, createdAt: iso(today.adding(days: -20)))
        let books = Goal(id: "10000000-0000-4000-8000-000000000004", title: "Read 12 books this year", notes: "One a month. Fiction counts.",
                         reachedAt: iso(today.adding(days: -9)), createdAt: iso(today.adding(days: -170)))
        var tasks: [TaskItem] = []
        var n = 0
        func step(_ goal: Goal, _ offset: Int, _ title: String, _ size: TaskSize, done: Bool) {
            n += 1
            let day = today.adding(days: offset)
            let stamp = TaskItem.timestamp(day.date().addingTimeInterval(Double(7 * 3600 + n * 60)))
            tasks.append(TaskItem(id: String(format: "00000000-0000-4000-a000-%012d", n), date: day, title: title, notes: "", done: done,
                                  goalId: goal.id, size: size, createdAt: stamp, updatedAt: stamp))
        }
        let runs: [(String, TaskSize)] = [("Easy 5 km", .m), ("Intervals, 6 × 400 m", .l), ("Long run, 8 km", .l), ("Stretching and core", .s),
                                          ("Easy 6 km", .m), ("Tempo run, 4 km", .m), ("Long run, 10 km", .xl), ("Hill repeats", .l)]
        for (i, offset) in [-80, -76, -72, -66, -62, -58, -52, -48, -44, -38, -34, -30, -24, -20, -16, -12, -8, -5, -3].enumerated() {
            let r = runs[i % runs.count]
            step(run, offset, r.0, r.1, done: true)
        }
        step(run, 3, "Long run, 12 km", .xl, done: false)
        step(run, 6, "Sign up for the April race", .s, done: false)
        for (i, offset) in [-40, -33, -26, -19, -12, -6].enumerated() {
            step(site, offset, ["Pick a domain", "Hero section copy", "Two case studies: outline", "Photograph the prints", "Write the About page draft", "Choose a template"][i],
                 [.s, .m, .xl, .l, .l, .m][i], done: true)
        }
        step(site, 5, "Write the About page", .xl, done: false)
        for (i, offset) in [-15, -11, -7, -2].enumerated() {
            step(polish, offset, ["Learn the numbers to 100", "Flashcards: fruit and vegetables", "Listen to a podcast episode", "Ask for bread at the bakery"][i],
                 [.s, .s, .m, .s][i], done: true)
        }
        for (i, offset) in [-160, -140, -120, -100, -85, -70, -55, -42, -30, -18, -12, -9].enumerated() {
            step(books, offset, "Finish book \(i + 1)", .l, done: true)
        }
        let week = today.startOfWeek
        let days = (0..<7).map { week.adding(days: $0) }.filter { $0 >= today }
        let offered = [
            GoalStep(id: "20000000-0000-4000-8000-000000000001", goalId: run.id, title: "Easy 4 km before breakfast", day: days.first ?? today, minutes: 30, state: .new),
            GoalStep(id: "20000000-0000-4000-8000-000000000002", goalId: run.id, title: "Foam roll for 15 minutes", day: days.dropFirst().first ?? today, minutes: 15, state: .new),
        ]
        return ([run, site, polish, books], offered, tasks)
    }

    /// What the demo's Claude saw coming on the way to the sample goals.
    static func sampleObstacles(today: DayKey) -> [Obstacle] {
        let run = "10000000-0000-4000-8000-000000000001", site = "10000000-0000-4000-8000-000000000002"
        let polish = "10000000-0000-4000-8000-000000000003"
        return [
            Obstacle(id: "30000000-0000-4000-8000-000000000001", goalId: run, day: today.adding(days: 40), title: "Shin splints from a jump in distance",
                     why: "The long runs grow fast in January.", step: "Buy trail shoes"),
            Obstacle(id: "30000000-0000-4000-8000-000000000002", goalId: run, day: today.adding(days: 100), title: "Race-week nerves",
                     why: "Your first half: the last week feels long.", step: "Run the course once in March"),
            Obstacle(id: "30000000-0000-4000-8000-000000000003", goalId: site, day: today.adding(days: 24), title: "Choosing what to show",
                     why: "Picking the projects is where portfolios stall.", step: "List five projects to show"),
            Obstacle(id: "30000000-0000-4000-8000-000000000004", goalId: polish, day: today.adding(days: 16), title: "The holidays",
                     why: "Lessons stop over the holidays.", step: ""),
        ]
    }

    // MARK: The rich demo

    /// Two more goals under way and one reached long ago, with their steps done over the past months.
    static func moreGoals(today: DayKey) -> (goals: [Goal], tasks: [TaskItem]) {
        func iso(_ day: DayKey) -> String { TaskItem.timestamp(day.date().addingTimeInterval(9 * 3600)) }
        func monthEnd(_ ahead: Int) -> DayKey {
            let first = DayKey(year: today.year, month: today.month, day: 1).addingMonths(ahead)
            return DayKey(year: first.year, month: first.month, day: DayKey.daysIn(year: first.year, month: first.month))
        }
        let save = Goal(id: "10000000-0000-4000-8000-000000000005", title: "Save $5,000 for Japan",
                        notes: "Two weeks in October: Tokyo, Kyoto and the Alps. $500 a month.",
                        due: monthEnd(8), dueKind: .month, ai: true, plannedWeek: today.startOfWeek, createdAt: iso(today.adding(days: -120)))
        let draw = Goal(id: "10000000-0000-4000-8000-000000000006", title: "Draw a portrait a week",
                        notes: "Pencil first, then ink. Faces of friends from photos.",
                        due: monthEnd(3), dueKind: .month, createdAt: iso(today.adding(days: -60)))
        let tenK = Goal(id: "10000000-0000-4000-8000-000000000007", title: "Run 10 km without stopping", notes: "The first step to the half.",
                        reachedAt: iso(today.adding(days: -60)), createdAt: iso(today.adding(days: -150)))
        var tasks: [TaskItem] = []
        var n = 500
        func step(_ goal: Goal, _ offset: Int, _ title: String, _ size: TaskSize, done: Bool) {
            n += 1
            let day = today.adding(days: offset)
            let stamp = TaskItem.timestamp(day.date().addingTimeInterval(Double(7 * 3600 + n * 60)))
            tasks.append(TaskItem(id: String(format: "00000000-0000-4000-a000-%012d", n), date: day, title: title, notes: "", done: done,
                                  goalId: goal.id, size: size, createdAt: stamp, updatedAt: stamp))
        }
        for (i, offset) in [-118, -88, -58, -28].enumerated() {
            step(save, offset, "Move $500 to the trip account", .s, done: true)
            step(save, offset + 3, ["Compare flights to Tokyo", "Cancel the unused subscriptions", "Sell the old camera", "Price the rail pass"][i], .m, done: true)
        }
        step(save, 2, "Move $500 to the trip account", .s, done: false)
        step(save, 9, "Book the Kyoto ryokan", .m, done: false)
        for (i, offset) in [-56, -49, -42, -35, -28, -21, -14, -7].enumerated() {
            step(draw, offset, "Portrait \(i + 1): " + ["Dana", "Sam", "Mom", "Alex", "Lena", "Tom", "Grandpa", "Mia"][i], i % 3 == 0 ? .l : .m, done: i != 5)
        }
        step(draw, 1, "Portrait 9: Ola", .m, done: false)
        for (i, offset) in [-140, -125, -112, -100, -90, -80, -70, -62].enumerated() {
            step(tenK, offset, ["Run 3 km", "Run 4 km", "Run 5 km", "Run 6 km", "Run 7 km", "Run 8 km", "Run 9 km", "Run 10 km"][i], i < 3 ? .m : .l, done: true)
        }
        // A tick a day: thirty days of yoga, eleven of them done, and yesterday missed (it goes to the end by itself).
        let yoga = Goal(id: "10000000-0000-4000-8000-000000000008", title: "30 days of yoga", notes: "Twenty minutes before breakfast.",
                        due: today.adding(days: 17), dueKind: .day, createdAt: iso(today.adding(days: -200)))
        for (i, offset) in (Array(-13 ... -9) + Array(-7...17)).enumerated() {
            let day = today.adding(days: offset), stamp = TaskItem.timestamp(day.date().addingTimeInterval(Double(6 * 3600 + i)))
            tasks.append(TaskItem(id: Run.Mark.id(run: "50000000-0000" + "0000001", index: i, days: .every), date: day, title: "30 days of yoga", notes: "",
                                  done: offset < -1, goalId: yoga.id, size: .s, createdAt: stamp, updatedAt: stamp))
        }
        // And something with no end: the plants, every Friday.
        let friday = today.adding(days: (5 - today.dayOfWeek + 7) % 7)
        for week in -3..<Run.ahead(on: .day(5)) {
            let day = friday.adding(days: week * 7), stamp = TaskItem.timestamp(day.date().addingTimeInterval(8 * 3600))
            tasks.append(TaskItem(id: Run.Mark.id(run: "60000000-0000" + "0000001", index: week + 3, days: .day(5), endless: true), date: day, title: "Water the plants", notes: "",
                                  done: week < 0, size: .xs, createdAt: stamp, updatedAt: stamp))
        }
        // A number that grows from one time to the next, for the agent to notice.
        let push = Goal(id: "10000000-0000-4000-8000-000000000009", title: "50 push-ups in a row", notes: "One more each time.",
                        due: today.adding(days: 34), dueKind: .day, createdAt: iso(today.adding(days: -30)))
        for (i, offset) in [-25, -23, -21, -20, -18, -16, -14, -13, -11, -9, -7, -5, -3, -1].enumerated() {
            step(push, offset, "Push-ups: \(28 + i)", .xs, done: true)
        }
        // And something they did every Sunday, and then no more.
        let sunday = today.adding(days: -today.dayOfWeek)
        for (i, week) in [6, 5, 4, 3, 2].enumerated() {
            let day = sunday.adding(days: -week * 7), stamp = TaskItem.timestamp(day.date().addingTimeInterval(Double(11 * 3600 + i)))
            tasks.append(TaskItem(id: String(format: "00000000-0000-4000-b000-%012d", i + 1), date: day, title: "Call Grandma", notes: "", done: true, size: .s, createdAt: stamp, updatedAt: stamp))
        }
        // A few things left behind.
        for (i, title) in ["Return the library books", "Fix the kitchen tap", "Print the photos", "Look for the warranty card"].enumerated() {
            let day = today.adding(days: -2 - i * 2), stamp = TaskItem.timestamp(day.date().addingTimeInterval(Double(10 * 3600 + i)))
            tasks.append(TaskItem(id: String(format: "00000000-0000-4000-c000-%012d", i + 1), date: day, title: title, notes: "", done: false, size: i == 1 ? .m : .s, createdAt: stamp, updatedAt: stamp))
        }
        return ([save, draw, tenK, yoga, push], tasks)
    }

    /// The summaries a person would have written: last week, last month and the year so far.
    static func writtenSummaries(today: DayKey, tasks: [TaskItem]) -> [SavedSummary] {
        func done(_ from: DayKey, _ to: DayKey) -> Int { tasks.count { $0.done && $0.date >= from && $0.date <= to } }
        func short(_ d: DayKey) -> String { String(Dates.months[d.month - 1].prefix(3)) + " \(d.day)" }
        func at(_ d: DayKey) -> String { TaskItem.timestamp(d.date().addingTimeInterval(19 * 3600)) }
        let weekStart = today.startOfWeek.adding(days: -7), weekEnd = weekStart.adding(days: 6)
        let monthStart = today.startOfMonth.addingMonths(-1)
        let monthEnd = today.startOfMonth.adding(days: -1)
        let yearStart = DayKey(year: today.year, month: 1, day: 1)
        let week = SavedSummary(
            id: "40000000-0000-4000-8000-000000000001", period: "week", start: weekStart, end: weekEnd,
            label: weekEnd.month == weekStart.month ? "\(short(weekStart)) – \(weekEnd.day)" : "\(short(weekStart)) – \(short(weekEnd))",
            done: done(weekStart, weekEnd),
            summary: AISummary(headline: "A steady week: most of what you planned got done, and the long run happened.",
                               points: ["Tuesday carried the most, with four tasks done before noon.",
                                        "“Write the about page” moved twice. It may be too big for one sitting.",
                                        "Three of the half-marathon steps are done; the plan is on track for April."],
                               next: "Split the about page into parts and put the first one on Monday morning."),
            tokens: 2800, createdAt: at(weekEnd.adding(days: 1)))
        let month = SavedSummary(
            id: "40000000-0000-4000-8000-000000000002", period: "month", start: monthStart, end: monthEnd,
            label: "\(Dates.months[monthStart.month - 1]) \(monthStart.year)", done: done(monthStart, monthEnd),
            summary: AISummary(headline: "Your busiest month since summer, and almost nothing left open.",
                               points: ["Weekdays did the work; weekends stayed light, as you planned.",
                                        "The portfolio moved from a domain to a template and two case studies.",
                                        "Savings for Japan are on schedule: four transfers out of ten."],
                               next: "Keep Mondays for planning: the weeks that started with it finished best."),
            tokens: 3100, createdAt: at(monthEnd.adding(days: 1)))
        let year = SavedSummary(
            id: "40000000-0000-4000-8000-000000000003", period: "year", start: yearStart, end: DayKey(year: today.year, month: 12, day: 31),
            label: "\(today.year)", done: done(yearStart, today.adding(days: -14)),
            summary: AISummary(headline: "A year of small, steady days: a goal reached every few months.",
                               points: ["You ran your first 10 km in October and kept going.",
                                        "Twelve books read. The reading goal is done.",
                                        "July was quiet: a week off, then a strong August."],
                               next: "Pick the one goal for January and give it the first hour of each Monday."),
            tokens: 3600, createdAt: at(today.adding(days: -14)))
        return [year, month, week]
    }
}
