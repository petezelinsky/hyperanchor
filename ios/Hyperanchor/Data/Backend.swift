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
    func createTask(_ task: TaskItem) async throws
    func updateTask(id: String, patch: TaskPatch) async throws
    func deleteTask(id: String) async throws
    /// `POST /api/auth/mobile`
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser)
    /// `DELETE /api/account`
    func deleteAccount(appleAuthorizationCode: String?) async throws
    func setToken(_ token: String?)

    /// `GET /api/tasks/open?before=`: every task left open before `before` (today), most recent first.
    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem]
    /// `GET /api/tasks/search`: tasks whose title or notes contain `query`; today and the days ahead first.
    func searchTasks(_ query: String, today: DayKey) async throws -> [TaskItem]
    /// `GET /api/export`: every task as CSV (UTF-8 with a byte-order mark).
    func exportCSV() async throws -> Data
    /// `GET /api/usage`: today's AI allowance and what the server offers.
    func usage() async throws -> Usage
    /// `POST /api/voice/transcribe`: a recording → what was said. Throws `AIFailure`.
    func transcribe(audio: Data, mimeType: String, seconds: Double, language: String?) async throws -> (text: String, left: Int)
    /// `POST /api/tasks/parse`: text → task drafts. Throws `AIFailure`.
    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int)
    /// `POST /api/summary`: Analytics' numbers → a short summary. With the period's days named (`SummaryInput.start`,
    /// `end`) the server counts what was done itself and keeps the summary (`SummaryAnswer.saved`). Throws
    /// `SummaryLocked` while the period has too little done, `AIFailure` otherwise.
    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer
    /// `GET /api/connections`: the apps connected through the connector (Claude, for one).
    func connections() async throws -> [ConnectedApp]
    /// `DELETE /api/connections/:id`: disconnects one; what it was given stops working at once.
    func disconnect(id: String) async throws

    // MARK: Tasks, with what came later

    /// `POST /api/tasks` with every field (goal, size, parts, offer) and, when the task takes up a step the AI suggested
    /// for a goal, `stepId` (the server marks the step as added). A task already there (an earlier attempt) is fine.
    func createTask(_ task: TaskItem, stepID: String?) async throws
    /// `PATCH /api/tasks/:id` → the task as the server has it now (its parts merged with what other devices did, done
    /// worked out); nil when the answer doesn't say. Throws `APIError.server(404, …)` for a task that is gone.
    func patchTask(id: String, patch: TaskPatch) async throws -> TaskItem?
    /// `DELETE /api/tasks/:id`; `stepBack`: the task came from a step the AI suggested and is being taken back (Undo),
    /// so the step goes on offer again (`?step=back`). A task already gone is fine.
    func deleteTask(id: String, stepBack: Bool) async throws

    // MARK: Goals

    /// `GET /api/goals?from=&week=`: every goal (oldest first) with the steps done before `from` counted, the tasks
    /// tied to goals from `from` on, and the steps the AI suggested for `week` (its first day) still on offer.
    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot
    /// `POST /api/goals` → the goal as kept (nil when it was there already). Throws `GoalFailure.tooMany`.
    func createGoal(_ goal: Goal) async throws -> Goal?
    /// `PATCH /api/goals/:id` → the goal as kept (its dates, its planned week; `doneBefore` isn't in it).
    func updateGoal(id: String, change: GoalChange) async throws -> Goal?
    /// `DELETE /api/goals/:id`: its steps and obstacles go, its tasks stay (no longer tied to it). Gone already: fine.
    func deleteGoal(id: String) async throws
    /// `POST /api/goals/steps`: this week's steps for the goals with AI planning on that are due a plan (a few goals
    /// a call: `WeekPlan.more` says others wait). Throws `AIFailure`.
    func planWeek(today: DayKey, weekStart: Int) async throws -> WeekPlan
    /// `PATCH /api/goals/steps/:id`: a suggested step waved away (`.dismissed`) or put back on offer (`.new`).
    func setStep(id: String, state: GoalStep.State) async throws
    /// `GET /api/goals/obstacles`: the obstacles on the way to the goals still open, soonest first.
    func fetchObstacles() async throws -> [Obstacle]
    /// `POST /api/goals/obstacles`: Claude looks again at a goal that is new or changed (`ObstacleLook.more`: others
    /// wait). Throws `AIFailure`.
    func lookForObstacles(today: DayKey) async throws -> ObstacleLook
    /// `PATCH /api/goals/obstacles/:id`: an obstacle taken off the Roadmap (`removed`) or put back.
    func setObstacle(id: String, removed: Bool) async throws
    /// `POST /api/goals/:id/plan`: a few steps for the stretch from `from` to `to` where a goal's plan runs out (only
    /// offered, nothing kept). Throws `AIFailure` (`.failed` for a goal that isn't open any more).
    func planStretch(goalID: String, today: DayKey, from: DayKey, to: DayKey) async throws -> (steps: [PlannedStep], left: Int)

    // MARK: Sizes

    /// `POST /api/tasks/size` with a title being written: Claude's guess (nothing is kept). Throws `AIFailure`.
    func guessSize(title: String) async throws -> SizeGuess
    /// `POST /api/tasks/size` with up to `Sizes.batch` tasks that have no size: the sizes Claude guessed, kept on the
    /// server as guesses (never over a size the person picked). Throws `AIFailure` when none could be sized.
    func guessSizes(ids: [String]) async throws -> SizeGuesses

    // MARK: Summaries, usage, the account

    /// `GET /api/summaries?period=&start=`: one period's summary state.
    func summaryState(_ period: SummaryPeriod, start: DayKey) async throws -> SummaryState
    /// `GET /api/summaries?keys=`: up to eight periods' states at once, by `SummaryState.key(_:start:)`.
    func summaryStates(_ periods: [(period: SummaryPeriod, start: DayKey)]) async throws -> [String: SummaryState]
    /// `GET /api/summaries`: every summary kept, newest first (the history).
    func savedSummaries() async throws -> [SavedSummary]
    /// `DELETE /api/summaries/:id`: its words go at once; the period's next summary still waits for its count.
    func deleteSummary(id: String) async throws
    /// `GET /api/usage?history=N`: today's allowance and what was used on each of the last `days` days (at most 60).
    func usage(history days: Int) async throws -> Usage
    /// `PATCH /api/account`: the name shown from now on instead of the one from Google or Apple → the name as kept.
    func renameAccount(_ name: String) async throws -> String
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
    private let token = OSAllocatedUnfairLock<String?>(initialState: nil)
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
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

    func createTask(_ task: TaskItem) async throws {
        try await createTask(task, stepID: nil)
    }

    func createTask(_ task: TaskItem, stepID: String?) async throws {
        do {
            _ = try await send(request("api/tasks", method: "POST", body: NewTask(task: task, stepID: stepID)))
        } catch APIError.server(409, _) {
            // Already there: an earlier attempt reached the server before the connection dropped.
        }
    }

    /// A new task as the server takes it: every field, and the step it takes up.
    struct NewTask: Encodable {
        let task: TaskItem
        let stepID: String?

        enum CodingKeys: String, CodingKey {
            case id, title, description, date, done, position, goalId, size, sizeBy, parts, split, stepId
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(task.id, forKey: .id)
            try c.encode(task.title, forKey: .title)
            try c.encode(task.notes, forKey: .description)
            try c.encode(task.date, forKey: .date)
            try c.encode(task.done, forKey: .done)
            try c.encodeIfPresent(task.position, forKey: .position)
            try c.encodeIfPresent(task.goalID, forKey: .goalId)
            if let size = task.sized {
                try c.encode(size.value, forKey: .size)
                try c.encode(size.by, forKey: .sizeBy)
            }
            try c.encodeIfPresent(task.parts, forKey: .parts)
            try c.encodeIfPresent(task.split, forKey: .split)
            try c.encodeIfPresent(stepID, forKey: .stepId)
        }
    }

    func updateTask(id: String, patch: TaskPatch) async throws {
        _ = try await patchTask(id: id, patch: patch)
    }

    func patchTask(id: String, patch: TaskPatch) async throws -> TaskItem? {
        struct Answer: Decodable { let task: TaskItem }
        let data = try await send(request("api/tasks/\(id)", method: "PATCH", body: patch))
        return (try? JSONDecoder().decode(Answer.self, from: data))?.task
    }

    func deleteTask(id: String) async throws {
        try await deleteTask(id: id, stepBack: false)
    }

    func deleteTask(id: String, stepBack: Bool) async throws {
        do {
            _ = try await send(request(stepBack ? "api/tasks/\(id)?step=back" : "api/tasks/\(id)", method: "DELETE"))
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

    func transcribe(audio: Data, mimeType: String, seconds: Double, language: String?) async throws -> (text: String, left: Int) {
        struct Answer: Decodable { let text: String; let left: Int }
        var c = URLComponents(url: baseURL.appending(path: "api/voice/transcribe"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "seconds", value: String(Int(seconds.rounded(.up))))] + (language.map { [URLQueryItem(name: "lang", value: $0)] } ?? [])
        var r = URLRequest(url: c.url!)
        r.httpMethod = "POST"
        r.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        r.httpBody = audio
        r.timeoutInterval = 60
        let a = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        return (a.text, a.left)
    }

    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) {
        struct Body: Encodable { let text: String; let today: DayKey; let weekStart: Int }
        struct Answer: Decodable { let tasks: [TaskDraft]; let left: Int }
        var r = try request("api/tasks/parse", method: "POST", body: Body(text: text, today: today, weekStart: weekStart))
        r.timeoutInterval = 60
        let a = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        return (a.tasks, a.left)
    }

    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer {
        struct Locked: Decodable { let error: String; let done: Int; let need: Int }
        var r = try request("api/summary", method: "POST", body: input)
        r.timeoutInterval = 60
        let data: Data
        do {
            let (body, status) = try await exchange(r)
            if status == 403, let locked = try? JSONDecoder().decode(Locked.self, from: body), locked.error == "locked" {
                throw SummaryLocked(done: locked.done, need: locked.need)
            }
            data = try Self.checked(body, status: status)
        } catch let locked as SummaryLocked {
            throw locked
        } catch {
            throw Self.aiFailure(error)
        }
        return try JSONDecoder().decode(SummaryAnswer.self, from: data)
    }

    // MARK: Requests (for HTTPBackend's own extensions too)

    /// An AI call: the server's error codes become `AIFailure` (offline too); the session ending stays `unauthorized`.
    func sendAI(_ request: URLRequest) async throws -> Data {
        do {
            return try await send(request)
        } catch {
            throw Self.aiFailure(error)
        }
    }

    /// What an AI call's error means: `AIFailure` from the server's code (or its status), offline too; anything else,
    /// the session ending included, stays as it was.
    static func aiFailure(_ error: Error) -> Error {
        guard let api = error as? APIError else { return error }
        switch api {
        case .offline:
            return AIFailure.offline
        case .server(let status, let message):
            if let failure = AIFailure(rawValue: message) { return failure }
            return status == 429 ? AIFailure.limit : status == 413 ? AIFailure.tooLong : status >= 500 ? AIFailure.busy : AIFailure.failed
        case .unauthorized:
            return error
        }
    }

    func request(_ path: String, method: String, body: (some Encodable)? = nil as String?) throws -> URLRequest {
        var r = URLRequest(url: url(path))
        r.httpMethod = method
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(body)
        }
        return r
    }

    /// The URL for `path`, which may end in a query of its own (`api/tasks/x?step=back`), plus `query`.
    func url(_ path: String, query: [URLQueryItem] = []) -> URL {
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        var c = URLComponents(url: baseURL.appending(path: parts.first ?? path), resolvingAgainstBaseURL: false)!
        let own: [URLQueryItem] = parts.count > 1 ? (URLComponents(string: "?" + parts[1])?.queryItems ?? []) : []
        if !own.isEmpty || !query.isEmpty { c.queryItems = own + query }
        return c.url!
    }

    /// Sends a request and returns the body; a status outside 2xx throws (`APIError`).
    func send(_ request: URLRequest, authorized: Bool = true) async throws -> Data {
        let (data, status) = try await exchange(request, authorized: authorized)
        return try Self.checked(data, status: status)
    }

    /// Sends a request and returns the body and the status, whatever it is. No connection: `APIError.offline`; a
    /// rejected token: `APIError.unauthorized`.
    func exchange(_ request: URLRequest, authorized: Bool = true) async throws -> (Data, Int) {
        var r = request
        if authorized, let token = token.withLock({ $0 }) {
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: r)
        } catch let e as URLError where e.isConnectivity {
            throw APIError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, authorized { throw APIError.unauthorized }
        return (data, status)
    }

    /// `data` for a status in 2xx; otherwise `APIError.server` with the server's `error`.
    static func checked(_ data: Data, status: Int) throws -> Data {
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(ErrorResponse.self, from: data))?.error ?? "Request failed (\(status))"
            throw APIError.server(status: status, message: message)
        }
        return data
    }
}

extension URLError {
    /// Failures that mean "try again when there's a connection", not "the request was wrong".
    var isConnectivity: Bool {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost,
             .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .callIsActive, .secureConnectionFailed:
            true
        default:
            false
        }
    }
}

/// Stand-ins for backends that don't offer the newer calls (test doubles): nothing found, nothing offered.
extension Backend {
    func fetchOpenTasks(before: DayKey) async throws -> [TaskItem] { [] }
    func searchTasks(_ query: String, today: DayKey) async throws -> [TaskItem] { [] }
    func exportCSV() async throws -> Data { Data() }
    func usage() async throws -> Usage { Usage(today: .init(used: 0, left: 0, limit: 0), features: .init(voice: false, transcribe: false, summary: false)) }
    func transcribe(audio: Data, mimeType: String, seconds: Double, language: String?) async throws -> (text: String, left: Int) { throw AIFailure.notConfigured }
    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) { throw AIFailure.notConfigured }
    func summarize(_ input: SummaryInput) async throws -> SummaryAnswer { throw AIFailure.notConfigured }
    func connections() async throws -> [ConnectedApp] { [] }
    func disconnect(id: String) async throws {}

    func createTask(_ task: TaskItem, stepID: String?) async throws { try await createTask(task) }
    func patchTask(id: String, patch: TaskPatch) async throws -> TaskItem? {
        try await updateTask(id: id, patch: patch)
        return nil
    }
    func deleteTask(id: String, stepBack: Bool) async throws { try await deleteTask(id: id) }

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot { GoalsSnapshot(goals: [], tasks: [], steps: []) }
    func createGoal(_ goal: Goal) async throws -> Goal? { nil }
    func updateGoal(id: String, change: GoalChange) async throws -> Goal? { nil }
    func deleteGoal(id: String) async throws {}
    func planWeek(today: DayKey, weekStart: Int) async throws -> WeekPlan { throw AIFailure.notConfigured }
    func setStep(id: String, state: GoalStep.State) async throws {}
    func fetchObstacles() async throws -> [Obstacle] { [] }
    func lookForObstacles(today: DayKey) async throws -> ObstacleLook { throw AIFailure.notConfigured }
    func setObstacle(id: String, removed: Bool) async throws {}
    func planStretch(goalID: String, today: DayKey, from: DayKey, to: DayKey) async throws -> (steps: [PlannedStep], left: Int) {
        throw AIFailure.notConfigured
    }
    func guessSize(title: String) async throws -> SizeGuess { throw AIFailure.notConfigured }
    func guessSizes(ids: [String]) async throws -> SizeGuesses { throw AIFailure.notConfigured }
    func summaryState(_ period: SummaryPeriod, start: DayKey) async throws -> SummaryState { SummaryState(current: nil, since: nil, total: 0) }
    func summaryStates(_ periods: [(period: SummaryPeriod, start: DayKey)]) async throws -> [String: SummaryState] { [:] }
    func savedSummaries() async throws -> [SavedSummary] { [] }
    func deleteSummary(id: String) async throws {}
    func usage(history days: Int) async throws -> Usage { try await usage() }
    func renameAccount(_ name: String) async throws -> String { name }
}
