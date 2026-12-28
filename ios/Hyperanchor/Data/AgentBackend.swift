import Foundation

/// The agent's calls on the server (`/api/agent`), with the bearer token like every other call. Only a wish goes on to
/// Claude, and only once the person has allowed the AI (`AIGate`); the page's numbers and what it remembers do not.
extension HTTPBackend {
    func agentAbout(today: DayKey) async throws -> AgentAbout {
        var c = URLComponents(url: baseURL.appending(path: "api/agent"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "today", value: today.description)]
        var r = URLRequest(url: c.url!)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        return try JSONDecoder().decode(AgentAbout.self, from: try await send(r))
    }

    func agentRemember(_ notes: String) async throws -> String {
        struct Body: Codable { let notes: String }
        return try JSONDecoder().decode(Body.self, from: try await send(request("api/agent", method: "PATCH", body: Body(notes: notes)))).notes
    }

    /// Returns once the server has begun to answer; what it decides then comes as it is decided.
    func agentPlan(_ wish: AgentWish) async throws -> AsyncThrowingStream<AgentEvent, Error> {
        // Nothing goes to the AI before the person allows it (AIConsent).
        guard AIGate.isOpen else { throw AgentTrouble(.notConfigured) }
        var r = try request("api/agent", method: "POST", body: wish)
        r.setValue("application/x-ndjson, application/json", forHTTPHeaderField: "Accept")
        // (A minute at most on the server; between two of its lines, some seconds.)
        r.timeoutInterval = 60
        if let token = token.withLock({ $0 }) { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: r)
        } catch let e where !e.isCancellation {
            throw AgentTrouble(.offline, "net \((e as NSError).code)")
        }
        // A Wi-Fi's sign-in page answering in the server's place is no connection, as for every other request.
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(300..<400).contains(status), response.mimeType != "text/html" else {
            throw AgentTrouble(.offline, "page \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        if status == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(status) else {
            struct Problem: Decodable { let error: String; let left: Int? }
            var body = Data()
            for try await byte in bytes.prefix(4096) { body.append(byte) }
            let problem = try? JSONDecoder().decode(Problem.self, from: body)
            // (429 or 403 without a word of our own is the site's firewall: a moment, and again)
            throw AgentTrouble(problem.flatMap { AIFailure(rawValue: $0.error) } ?? (problem != nil && status < 500 ? .failed : .busy), left: problem?.left, "\(status) \(problem?.error ?? "")")
        }
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    for try await line in bytes.lines {
                        if let event = AgentEvent.read(line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AgentTrouble(.offline, "cut \((error as NSError).code)"))
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }
}

/// What went wrong with a wish, in the server's word, and what is left of the agent's tokens where it says so.
struct AgentTrouble: Error, Equatable, Sendable {
    var failure: AIFailure
    var left: Int?
    /// What came back, in a few letters (a status, an error's number), for `AgentTrace`.
    var detail = ""

    init(_ failure: AIFailure, left: Int? = nil, _ detail: String = "") { (self.failure, self.left, self.detail) = (failure, left, detail) }

    static func == (a: Self, b: Self) -> Bool { a.failure == b.failure && a.left == b.left }
}

/// Backends without the agent (test doubles; a server that doesn't have it): it isn't available.
extension Backend {
    func agentAbout(today: DayKey) async throws -> AgentAbout { throw AgentTrouble(.notConfigured) }
    func agentRemember(_ notes: String) async throws -> String { throw AgentTrouble(.notConfigured) }
    func agentPlan(_ wish: AgentWish) async throws -> AsyncThrowingStream<AgentEvent, Error> { throw AgentTrouble(.notConfigured) }
}

/// How the last wishes went, kept on this device to find out why one didn't: when, how long it took, what came back. Never a word of the
/// person's, and nothing of it is sent anywhere.
enum AgentTrace {
    struct Line: Codable {
        var at: Date
        var seconds: Double
        /// "done", or what went wrong.
        var end: String
        var detail: String
        var events: Int
        /// The phone did it by itself.
        var own: Bool
    }

    private static let file = URL.cachesDirectory.appending(path: "agent-trace.json")

    static func note(_ line: Line) {
        Task.detached(priority: .utility) {
            let coder = JSONEncoder()
            coder.dateEncodingStrategy = .iso8601
            let reader = JSONDecoder()
            reader.dateDecodingStrategy = .iso8601
            let had = (try? Data(contentsOf: file)).flatMap { try? reader.decode([Line].self, from: $0) } ?? []
            try? coder.encode((had + [line]).suffix(20)).write(to: file, options: .atomic)
        }
    }
}
