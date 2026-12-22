import Foundation
import os

/// Who is signed in (as the web's `AppUser`).
struct AppUser: Codable, Hashable, Sendable {
    var name: String
    var email: String
    var image: String?
}

enum SignInProvider: String, Codable, Sendable {
    case google, apple
}

enum APIError: Error, Equatable, LocalizedError {
    /// The session expired or was revoked: back to the sign-in screen.
    case unauthorized
    /// No connection; the request can be retried later.
    case offline
    case server(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: "Your session has ended. Please sign in again."
        case .offline: "You’re offline."
        case .server(_, let message): message
        }
    }

    var status: Int? { if case .server(let s, _) = self { s } else { nil } }
}

/// Everything the app asks of the server (the web app's API).
protocol Backend: Sendable {
    func fetchTasks(from: DayKey, to: DayKey) async throws -> [TaskItem]
    /// `stepId`: the step the AI suggested for a goal that this task takes up (the server marks it added).
    func createTask(_ task: TaskItem, stepId: String?) async throws
    func updateTask(id: String, patch: TaskPatch) async throws
    /// `PATCH /api/tasks/:id`, answered with the task as the server made it: parts and done worked out against what it
    /// had (another device may have changed the parts), which the app takes on. Nil where a backend doesn't say.
    func updateTaskAnswer(id: String, patch: TaskPatch) async throws -> TaskItem?
    /// `stepBack`: the task took up a suggested step and is being taken back (Undo): the step is on offer again.
    func deleteTask(id: String, stepBack: Bool) async throws
    /// `POST /api/auth/mobile`
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser)
    /// `DELETE /api/account`
    func deleteAccount(appleAuthorizationCode: String?) async throws
    /// `DELETE /api/account/data`: every task, goal and summary, for good; the account and the sign-in stay.
    func eraseData() async throws
    /// `PATCH /api/account`: the name the person gives themselves, shown from now on instead of the one from Google or Apple.
    func rename(to name: String) async throws
    func setToken(_ token: String?)

    /// `GET /api/tasks/open?before=`: every task left open before `before` (today), most recent first.
    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem]
    /// `GET /api/tasks/search`: tasks whose title or notes contain `query`; today and the days ahead first.
    func searchTasks(_ query: String, today: DayKey) async throws -> [TaskItem]
    /// `GET /api/export`: every task as CSV (UTF-8 with a byte-order mark).
    func exportCSV() async throws -> Data
    /// `GET /api/usage`: today's AI allowance and what the server offers.
    func usage() async throws -> Usage
    /// `GET /api/usage?history=N`: the same, with what was used on each of the last N days (UTC, today last).
    func usage(history days: Int) async throws -> Usage
    /// `POST /api/voice/transcribe`: a recording → what was said. No language is named: the speech model hears it, and a
    /// mix of them stays a mix. `context` is the person's latest task titles, the words that came before. Throws
    /// `AIFailure`.
    func transcribe(audio: Data, mimeType: String, seconds: Double, context: String) async throws -> (text: String, left: Int)
    /// `POST /api/tasks/parse`: text → task drafts. Throws `AIFailure`.
    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int)
    /// `POST /api/voice/speak`: a phrase, recorded (`audio`) or in words → what it changes in the list, event by event as it
    /// is worked out (SpeakBackend.swift). Throws `AIFailure`.
    func speak(_ ask: SpeakAsk, audio: Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error>
    /// `GET /api/voice/speak`: today's tokens left. Asked as Speak opens: it also wakes the server, so the first phrase
    /// needn't.
    func speakLeft() async throws -> Int
    /// `POST /api/summary`: Analytics' numbers for a period → a short summary, kept on the server for that period.
    /// Throws `SummaryLocked` while the period hasn't enough done for one, otherwise `AIFailure`.
    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer
    /// `GET /api/summaries?period=&start=`: a period's summary as kept, and what the next one waits for.
    func summaryState(period: SummaryInput.Period, start: DayKey) async throws -> SummaryState
    /// `GET /api/summaries?keys=`: several periods' states at once (up to eight), by key ("week:2026-11-30").
    func summaryStates(_ keys: [String]) async throws -> [String: SummaryState]
    /// `GET /api/summaries`: every summary kept, newest first (the history).
    func summaries() async throws -> [SavedSummary]
    /// `DELETE /api/summaries/{id}`: erases a summary's words; the period's next one still waits its turn.
    func deleteSummary(id: String) async throws

    /// `POST /api/tasks/size` with `{ title }`: Claude's guess of the size of a task being written (nothing is saved).
    /// Throws `AIFailure`.
    func guessSize(title: String) async throws -> SizeGuess
    /// `POST /api/tasks/size` with `{ ids }` (at most `TaskSize.batch`): sizes the person's tasks that have none yet and
    /// keeps them as Claude's guesses. Throws `AIFailure` when none could be sized.
    func guessSizes(ids: [String]) async throws -> SizeBatch

    /// `GET /api/tasks/habits?day=&today=`: what the person's own history offers for a day (src/lib/suggest.ts; no AI).
    func habits(for day: DayKey, today: DayKey) async throws -> DayHabits

    /// `GET /api/goals?from=&week=`: the goals, their tasks from `from` on, the steps on offer for `week`.
    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot
    /// `POST /api/goals`. As many as a person needs; only past a thousand in all (a guard against runaway scripts) it
    /// throws `APIError.server(422, "too_many")`.
    func createGoal(_ goal: Goal) async throws -> Goal
    /// `PATCH /api/goals/:id`.
    func updateGoal(id: String, patch: GoalPatch) async throws -> Goal
    /// `DELETE /api/goals/:id`: the goal and its suggested steps; its tasks stay, let go of it.
    func deleteGoal(id: String) async throws
    /// `POST /api/goals/steps`: this week's steps for the goals that ask for them. Throws `AIFailure`.
    func planSteps(today: DayKey, weekStart: Int) async throws -> StepPlan
    /// `PATCH /api/goals/steps/:id`: a suggested step waved away, or brought back.
    func setStepState(id: String, state: GoalStep.State) async throws
    /// `GET /api/goals/obstacles`: what Claude saw coming on the way to the open goals (reads only; nothing is asked).
    func fetchObstacles() async throws -> [Obstacle]
    /// `POST /api/goals/obstacles`: Claude looks again at the goals that are new or changed, one a call; `more` says
    /// others still wait. Throws `AIFailure`.
    func lookForObstacles(today: DayKey) async throws -> (obstacles: [Obstacle], more: Bool)
    /// `PATCH /api/goals/obstacles/:id`: an obstacle taken off the Roadmap ("Not an obstacle"), or put back.
    func setObstacleRemoved(id: String, removed: Bool) async throws
    /// `POST /api/goals/:id/plan`: a few steps for the stretch of a goal with nothing planned, `from` its first day `to`
    /// its last (the Roadmap's "Plan next steps"). Nothing is kept. Throws `AIFailure`.
    func planStretch(goalId: String, today: DayKey, from: DayKey, to: DayKey) async throws -> [PlanIdea]
    /// `GET /api/connections`: the apps connected through the connector (Claude, for one).
    func connections() async throws -> [ConnectedApp]
    /// `DELETE /api/connections/:id`: disconnects one; what it was given stops working at once.
    func disconnect(id: String) async throws

    // MARK: The agent (AgentBackend.swift). Each throws `AgentProblem` (the server's word), or `APIError.unauthorized`.

    /// `GET /api/agent?day=`: the Agent page for the person's own date.
    func agentDay(_ day: DayKey) async throws -> AgentDay
    /// `PATCH /api/agent`: every morning, and what the agent should know.
    func agentSettings(auto: Bool?, notes: String?) async throws -> AgentSettings
    /// `POST /api/agent/run`: the agent goes through the day; its answer streams in, event by event.
    func agentRun(day: DayKey, lang: String) async throws -> AsyncThrowingStream<AgentEvent, Error>
    /// `POST /api/agent/answer`: the person's answer to the agent's question.
    func agentAnswer(taskId: String, answer: String, lang: String) async throws -> AgentAnswer
    /// `POST /api/agent/change`: a change, in the person's own words (`text`: the letter as they edited it).
    func agentChange(taskId: String, words: String, text: String?, lang: String) async throws -> AgentChange
    /// `POST /api/agent/give`: a task given to the agent (added to the day, `id` its new id) and gone through at once.
    func agentGive(day: DayKey, title: String, id: String, lang: String) async throws -> AgentGiven
    /// `PATCH /api/agent/items/:taskId`: what the person did with a result.
    func agentEdit(taskId: String, change: AgentEdit) async throws -> AgentItem
}

/// An app connected to Hyperanchor through its connector (`/mcp`), as Settings lists it.
struct ConnectedApp: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// ISO 8601 timestamps.
    let connectedAt: String
    let usedAt: String?
}

/// The real server, over HTTPS with a bearer token.
final class HTTPBackend: Backend {
    let baseURL: URL
    let token = OSAllocatedUnfairLock<String?>(initialState: nil)
    let session: URLSession

    init(baseURL: URL, configuration config: URLSessionConfiguration = .default) {
        self.baseURL = baseURL
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["Accept": "application/json"]
        session = URLSession(configuration: config)
    }

    func setToken(_ token: String?) { self.token.withLock { $0 = token } }

    private struct TasksResponse: Decodable { let tasks: [TaskItem] }
    private struct ErrorResponse: Decodable { let error: String }
    private struct SignInResponse: Decodable { let token: String; let user: AppUser }

    func fetchTasks(from: DayKey, to: DayKey) async throws -> [TaskItem] {
        var c = URLComponents(url: baseURL.appending(path: "api/tasks"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "from", value: from.description), URLQueryItem(name: "to", value: to.description)]
        let data = try await send(URLRequest(url: c.url!))
        return try JSONDecoder().decode(TasksResponse.self, from: data).tasks
    }

    func createTask(_ task: TaskItem, stepId: String?) async throws {
        struct Body: Encodable {
            let id: String, title: String, description: String, date: DayKey, done: Bool, position: Double?
            let goalId: String?, size: Int?, sizeBy: SizeBy?, stepId: String?
            let parts: [TaskPart]?, split: [SplitPart]?
        }
        do {
            _ = try await send(request("api/tasks", method: "POST", body: Body(id: task.id, title: task.title, description: task.notes, date: task.date, done: task.done, position: task.position,
                                                                             goalId: task.goalId, size: task.size?.rawValue,
                                                                             sizeBy: task.size == nil ? nil : task.sizeBy ?? .me, stepId: stepId,
                                                                             parts: task.parts, split: task.split)))
        } catch APIError.server(409, _) {
            // Already there: an earlier attempt reached the server before the connection dropped.
        }
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        _ = try await updateTaskAnswer(id: id, patch: patch)
    }

    func updateTaskAnswer(id: String, patch: TaskPatch) async throws -> TaskItem? {
        struct Answer: Decodable { let task: TaskItem }
        let data = try await send(request("api/tasks/\(id)", method: "PATCH", body: patch))
        return try? JSONDecoder().decode(Answer.self, from: data).task
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        do {
            var r = try request("api/tasks/\(id)", method: "DELETE")
            if stepBack, let url = r.url, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                c.queryItems = [URLQueryItem(name: "step", value: "back")]
                r.url = c.url
            }
            _ = try await send(r)
        } catch APIError.server(404, _) {
            // Already gone.
        }
    }

    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        struct Body: Encodable { let provider: SignInProvider, idToken: String, nonce: String?, name: String? }
        let data = try await send(request("api/auth/mobile", method: "POST", body: Body(provider: provider, idToken: idToken, nonce: nonce, name: name)), authorized: false)
        let r = try JSONDecoder().decode(SignInResponse.self, from: data)
        return (r.token, r.user)
    }

    func deleteAccount(appleAuthorizationCode: String?) async throws {
        struct Body: Encodable { let authorizationCode: String? }
        _ = try await send(request("api/account", method: "DELETE", body: Body(authorizationCode: appleAuthorizationCode)))
    }

    func eraseData() async throws {
        _ = try await send(request("api/account/data", method: "DELETE"))
    }

    func rename(to name: String) async throws {
        struct Body: Encodable { let name: String }
        _ = try await send(request("api/account", method: "PATCH", body: Body(name: name)))
    }

    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem] {
        var c = URLComponents(url: baseURL.appending(path: "api/tasks/open"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "before", value: before.description)]
        let data = try await send(URLRequest(url: c.url!))
        return try JSONDecoder().decode(TasksResponse.self, from: data).tasks
    }

    func searchTasks(_ query: String, today: DayKey) async throws -> [TaskItem] {
        var c = URLComponents(url: baseURL.appending(path: "api/tasks/search"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "today", value: today.description)]
        let data = try await send(URLRequest(url: c.url!))
        return try JSONDecoder().decode(TasksResponse.self, from: data).tasks
    }

    func exportCSV() async throws -> Data {
        var r = URLRequest(url: baseURL.appending(path: "api/export"))
        r.setValue("text/csv", forHTTPHeaderField: "Accept")
        return try await send(r)
    }

    func usage() async throws -> Usage {
        try JSONDecoder().decode(Usage.self, from: try await send(URLRequest(url: baseURL.appending(path: "api/usage"))))
    }

    func connections() async throws -> [ConnectedApp] {
        struct Answer: Decodable { let connections: [ConnectedApp] }
        return try JSONDecoder().decode(Answer.self, from: try await send(URLRequest(url: baseURL.appending(path: "api/connections")))).connections
    }

    func disconnect(id: String) async throws {
        do {
            _ = try await send(request("api/connections/\(id)", method: "DELETE"))
        } catch APIError.server(404, _) {
            // Already disconnected.
        }
    }

    func usage(history days: Int) async throws -> Usage {
        var c = URLComponents(url: baseURL.appending(path: "api/usage"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "history", value: String(days))]
        return try JSONDecoder().decode(Usage.self, from: try await send(URLRequest(url: c.url!)))
    }

    func transcribe(audio: Data, mimeType: String, seconds: Double, context: String) async throws -> (text: String, left: Int) {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Answer: Decodable { let text: String; let left: Int }
        var c = URLComponents(url: baseURL.appending(path: "api/voice/transcribe"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "seconds", value: String(Int(seconds.rounded(.up))))]
        var r = URLRequest(url: c.url!)
        r.httpMethod = "POST"
        r.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        // In a header, not the address: addresses end up in request logs.
        if !context.isEmpty, let coded = context.addingPercentEncoding(withAllowedCharacters: .uriComponent) {
            r.setValue(coded, forHTTPHeaderField: "X-Transcribe-Context")
        }
        r.httpBody = audio
        r.timeoutInterval = 60
        let a = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        return (a.text, a.left)
    }

    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Body: Encodable { let text: String; let today: DayKey; let weekStart: Int }
        struct Answer: Decodable { let tasks: [TaskDraft]; let left: Int }
        var r = try request("api/tasks/parse", method: "POST", body: Body(text: text, today: today, weekStart: weekStart))
        r.timeoutInterval = 60
        let a = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        return (a.tasks, a.left)
    }

    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        var r = try request("api/summary", method: "POST", body: input)
        r.timeoutInterval = 60
        if let token = token.withLock({ $0 }) { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let data: Data
        let status: Int
        do {
            (data, status) = try await exchange(r)
        } catch APIError.offline {
            throw AIFailure.offline
        }
        if status == 401 { throw APIError.unauthorized }
        if (200..<300).contains(status) { return try JSONDecoder().decode(SummaryAnswer.self, from: data) }
        // `locked` carries the server's own count of the period's done tasks, and what it takes.
        struct Problem: Decodable { let error: String; let done: Int?; let need: Int? }
        let problem = try? JSONDecoder().decode(Problem.self, from: data)
        if problem?.error == "locked", let done = problem?.done, let need = problem?.need { throw SummaryLocked(done: done, need: need) }
        if let failure = problem.flatMap({ AIFailure(rawValue: $0.error) }) { throw failure }
        throw status == 429 ? AIFailure.limit : status >= 500 ? AIFailure.busy : AIFailure.failed
    }

    func summaryState(period: SummaryInput.Period, start: DayKey) async throws -> SummaryState {
        var c = URLComponents(url: baseURL.appending(path: "api/summaries"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "period", value: period.rawValue), URLQueryItem(name: "start", value: start.description)]
        return try JSONDecoder().decode(SummaryState.self, from: try await send(URLRequest(url: c.url!)))
    }

    func summaryStates(_ keys: [String]) async throws -> [String: SummaryState] {
        struct Answer: Decodable { let states: [String: SummaryState] }
        var c = URLComponents(url: baseURL.appending(path: "api/summaries"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "keys", value: keys.prefix(8).joined(separator: ","))]
        return try JSONDecoder().decode(Answer.self, from: try await send(URLRequest(url: c.url!))).states
    }

    func summaries() async throws -> [SavedSummary] {
        struct Answer: Decodable { let items: [SavedSummary] }
        return try JSONDecoder().decode(Answer.self, from: try await send(URLRequest(url: baseURL.appending(path: "api/summaries")))).items
    }

    func deleteSummary(id: String) async throws {
        do {
            _ = try await send(request("api/summaries/\(id)", method: "DELETE"))
        } catch APIError.server(404, _) {
            // Already gone.
        }
    }

    func guessSize(title: String) async throws -> SizeGuess {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Body: Encodable { let title: String }
        var r = try request("api/tasks/size", method: "POST", body: Body(title: title))
        r.timeoutInterval = 15
        return try JSONDecoder().decode(SizeGuess.self, from: try await sendAI(r))
    }

    func guessSizes(ids: [String]) async throws -> SizeBatch {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Body: Encodable { let ids: [String] }
        var r = try request("api/tasks/size", method: "POST", body: Body(ids: ids))
        r.timeoutInterval = 30
        return try JSONDecoder().decode(SizeBatch.self, from: try await sendAI(r))
    }

    func habits(for day: DayKey, today: DayKey) async throws -> DayHabits {
        var c = URLComponents(url: baseURL.appending(path: "api/tasks/habits"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "day", value: day.description), URLQueryItem(name: "today", value: today.description)]
        return try JSONDecoder().decode(DayHabits.self, from: try await send(URLRequest(url: c.url!)))
    }

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        var c = URLComponents(url: baseURL.appending(path: "api/goals"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "from", value: from.description), URLQueryItem(name: "week", value: week.description)]
        return try JSONDecoder().decode(GoalsSnapshot.self, from: try await send(URLRequest(url: c.url!)))
    }

    private struct GoalAnswer: Decodable { let goal: Goal }

    func createGoal(_ goal: Goal) async throws -> Goal {
        struct Body: Encodable {
            let id: String, title: String, description: String, due: DayKey?, dueKind: DueKind?, ai: Bool
        }
        let body = Body(id: goal.id, title: goal.title, description: goal.notes, due: goal.due, dueKind: goal.due == nil ? nil : goal.dueKind, ai: goal.ai)
        return try JSONDecoder().decode(GoalAnswer.self, from: try await send(request("api/goals", method: "POST", body: body))).goal
    }

    func updateGoal(id: String, patch: GoalPatch) async throws -> Goal {
        try JSONDecoder().decode(GoalAnswer.self, from: try await send(request("api/goals/\(id)", method: "PATCH", body: patch))).goal
    }

    func deleteGoal(id: String) async throws {
        do {
            _ = try await send(request("api/goals/\(id)", method: "DELETE"))
        } catch APIError.server(404, _) {
            // Already gone.
        }
    }

    func planSteps(today: DayKey, weekStart: Int) async throws -> StepPlan {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Body: Encodable { let today: DayKey; let weekStart: Int }
        var r = try request("api/goals/steps", method: "POST", body: Body(today: today, weekStart: weekStart))
        r.timeoutInterval = 40
        return try JSONDecoder().decode(StepPlan.self, from: try await sendAI(r))
    }

    func setStepState(id: String, state: GoalStep.State) async throws {
        struct Body: Encodable { let state: GoalStep.State }
        do {
            _ = try await send(request("api/goals/steps/\(id)", method: "PATCH", body: Body(state: state)))
        } catch APIError.server(404, _) {
            // The step is gone (its goal was deleted): nothing to change.
        }
    }

    func fetchObstacles() async throws -> [Obstacle] {
        struct Answer: Decodable { let obstacles: [Obstacle] }
        return try JSONDecoder().decode(Answer.self, from: try await send(request("api/goals/obstacles", method: "GET"))).obstacles
    }

    func lookForObstacles(today: DayKey) async throws -> (obstacles: [Obstacle], more: Bool) {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Body: Encodable { let today: DayKey }
        struct Answer: Decodable { let obstacles: [Obstacle]; let more: Bool? }
        var r = try request("api/goals/obstacles", method: "POST", body: Body(today: today))
        r.timeoutInterval = 60
        let a = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        return (a.obstacles, a.more ?? false)
    }

    func setObstacleRemoved(id: String, removed: Bool) async throws {
        struct Body: Encodable { let removed: Bool }
        _ = try await send(request("api/goals/obstacles/\(id)", method: "PATCH", body: Body(removed: removed)))
    }

    func planStretch(goalId: String, today: DayKey, from: DayKey, to: DayKey) async throws -> [PlanIdea] {
        // Nothing goes to the AI before the person allows it (AIConsent).
        try AIGate.check()
        struct Body: Encodable { let today: DayKey; let from: DayKey; let to: DayKey }
        struct Answer: Decodable { let steps: [PlanIdea]? }
        var r = try request("api/goals/\(goalId)/plan", method: "POST", body: Body(today: today, from: from, to: to))
        r.timeoutInterval = 60
        return try JSONDecoder().decode(Answer.self, from: try await sendAI(r)).steps ?? []
    }

    /// An AI call: the server's error codes become `AIFailure` (offline too); the session ending stays `unauthorized`.
    private func sendAI(_ request: URLRequest) async throws -> Data {
        do {
            return try await send(request)
        } catch APIError.offline {
            throw AIFailure.offline
        } catch APIError.server(let status, let message) {
            if let failure = AIFailure(rawValue: message) { throw failure }
            throw status == 429 ? AIFailure.limit : status == 413 ? AIFailure.tooLong : status >= 500 ? AIFailure.busy : AIFailure.failed
        }
    }

    func request(_ path: String, method: String, body: (some Encodable)? = nil as String?) throws -> URLRequest {
        var r = URLRequest(url: baseURL.appending(path: path))
        r.httpMethod = method
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(body)
        }
        return r
    }

    func send(_ request: URLRequest, authorized: Bool = true) async throws -> Data {
        var r = request
        if authorized, let token = token.withLock({ $0 }) {
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, status) = try await exchange(r)
        if status == 401, authorized { throw APIError.unauthorized }
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error ?? "Request failed (\(status))"
            throw APIError.server(status: status, message: message)
        }
        return data
    }

    /// One request and the server's answer to it. Whatever else happens on the way is `offline`, to be tried again when
    /// there's a connection: any failure of the network (a certificate that isn't the server's too), and a Wi-Fi's
    /// sign-in page answering in the server's place (the API never answers with a web page).
    private func exchange(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let e where !e.isCancellation {
            throw APIError.offline
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(300..<400).contains(status), response.mimeType != "text/html" else {
            throw APIError.offline
        }
        return (data, status)
    }
}

/// Stand-ins for backends that don't offer the newer calls (test doubles): nothing found, nothing offered.
extension Backend {
    func createTask(_ task: TaskItem) async throws { try await createTask(task, stepId: nil) }
    func updateTaskAnswer(id: String, patch: TaskPatch) async throws -> TaskItem? {
        try await updateTask(id: id, patch: patch)
        return nil
    }
    func deleteTask(id: String) async throws { try await deleteTask(id: id, stepBack: false) }
    func guessSize(title: String) async throws -> SizeGuess { throw AIFailure.notConfigured }
    func guessSizes(ids: [String]) async throws -> SizeBatch { throw AIFailure.notConfigured }
    func habits(for day: DayKey, today: DayKey) async throws -> DayHabits { DayHabits() }
    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot { GoalsSnapshot(goals: [], tasks: [], steps: []) }
    func createGoal(_ goal: Goal) async throws -> Goal { goal }
    func updateGoal(id: String, patch: GoalPatch) async throws -> Goal { throw APIError.server(status: 404, message: "Not found") }
    func deleteGoal(id: String) async throws {}
    func planSteps(today: DayKey, weekStart: Int) async throws -> StepPlan { throw AIFailure.notConfigured }
    func setStepState(id: String, state: GoalStep.State) async throws {}
    func fetchObstacles() async throws -> [Obstacle] { [] }
    func lookForObstacles(today: DayKey) async throws -> (obstacles: [Obstacle], more: Bool) { throw AIFailure.notConfigured }
    func setObstacleRemoved(id: String, removed: Bool) async throws {}
    func planStretch(goalId: String, today: DayKey, from: DayKey, to: DayKey) async throws -> [PlanIdea] { throw AIFailure.notConfigured }
    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem] { [] }
    func searchTasks(_ query: String, today: DayKey) async throws -> [TaskItem] { [] }
    func exportCSV() async throws -> Data { Data() }
    func usage() async throws -> Usage { Usage(today: .init(used: 0, left: 0, limit: 0), features: .init(voice: false, transcribe: false, summary: false)) }
    func usage(history days: Int) async throws -> Usage { try await usage() }
    func transcribe(audio: Data, mimeType: String, seconds: Double, context: String) async throws -> (text: String, left: Int) { throw AIFailure.notConfigured }
    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) { throw AIFailure.notConfigured }
    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer { throw AIFailure.notConfigured }
    func summaryState(period: SummaryInput.Period, start: DayKey) async throws -> SummaryState { SummaryState(current: nil, since: nil, total: 0) }
    func summaryStates(_ keys: [String]) async throws -> [String: SummaryState] { [:] }
    func summaries() async throws -> [SavedSummary] { [] }
    func deleteSummary(id: String) async throws {}
    func connections() async throws -> [ConnectedApp] { [] }
    func disconnect(id: String) async throws {}
    func eraseData() async throws {}
    func rename(to name: String) async throws {}
}

extension CharacterSet {
    /// What JavaScript's `encodeURIComponent` leaves as it is (ASCII letters, digits and `-_.!~*'()`): everything else,
    /// Cyrillic included, goes as UTF-8 `%XX`, which a header can carry and the server decodes.
    static let uriComponent = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
}
