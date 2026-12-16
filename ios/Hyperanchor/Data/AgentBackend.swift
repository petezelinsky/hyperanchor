import Foundation

/// The agent's calls on the real server (`/api/agent/*`), with the bearer token like every other call. The ones that send
/// the person's tasks to Claude (the morning, an answer, a change, a task given) go only once the person has allowed the
/// AI (`AIGate`); reading the page, the settings and the person's own edits send nothing to it.
extension HTTPBackend {
    func agentDay(_ day: DayKey) async throws -> AgentDay {
        var c = URLComponents(url: baseURL.appending(path: "api/agent"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "day", value: day.description)]
        var r = URLRequest(url: c.url!)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        return try decode(AgentDay.self, try await agentCall(r))
    }

    func agentSettings(auto: Bool?, notes: String?) async throws -> AgentSettings {
        struct Body: Encodable { let auto: Bool?; let notes: String? }
        return try decode(AgentSettings.self, try await agentCall(try request("api/agent", method: "PATCH", body: Body(auto: auto, notes: notes))))
    }

    func agentRun(day: DayKey, lang: String) async throws -> AsyncThrowingStream<AgentEvent, Error> {
        // Nothing goes to the AI before the person allows it (AIConsent).
        guard AIGate.isOpen else { throw AgentProblem.notConfigured }
        struct Body: Encodable { let day: DayKey; let lang: String }
        var r = try request("api/agent/run", method: "POST", body: Body(day: day, lang: lang))
        r.setValue("application/x-ndjson, application/json", forHTTPHeaderField: "Accept")
        // A minute at most on the server; between two of its lines, some seconds.
        r.timeoutInterval = 75
        if let token = token.withLock({ $0 }) { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let request = r
        let session = self.session
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 401 { throw APIError.unauthorized }
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await byte in bytes { data.append(byte) }
                        throw AgentProblem.decode(data, status: status)
                    }
                    for try await line in bytes.lines {
                        guard let data = line.data(using: .utf8), let event = try? JSONDecoder().decode(AgentEvent.self, from: data) else { continue }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch is URLError {
                    continuation.finish(throwing: AgentProblem.offline)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    func agentAnswer(taskId: String, answer: String, lang: String) async throws -> AgentAnswer {
        struct Body: Encodable { let taskId: String; let answer: String; let lang: String }
        var r = try request("api/agent/answer", method: "POST", body: Body(taskId: taskId, answer: answer, lang: lang))
        r.timeoutInterval = 70
        return try decode(AgentAnswer.self, try await agentCall(r, ai: true))
    }

    func agentChange(taskId: String, words: String, text: String?, lang: String) async throws -> AgentChange {
        struct Body: Encodable { let taskId: String; let words: String; let text: String?; let lang: String }
        var r = try request("api/agent/change", method: "POST", body: Body(taskId: taskId, words: words, text: text, lang: lang))
        r.timeoutInterval = 70
        return try decode(AgentChange.self, try await agentCall(r, ai: true))
    }

    func agentGive(day: DayKey, title: String, id: String, lang: String) async throws -> AgentGiven {
        struct Body: Encodable { let day: DayKey; let title: String; let id: String; let lang: String }
        var r = try request("api/agent/give", method: "POST", body: Body(day: day, title: title, id: id, lang: lang))
        r.timeoutInterval = 70
        return try decode(AgentGiven.self, try await agentCall(r, ai: true))
    }

    func agentEdit(taskId: String, change: AgentEdit) async throws -> AgentItem {
        struct Answer: Decodable { let item: AgentItem }
        return try decode(Answer.self, try await agentCall(try request("api/agent/items/\(taskId)", method: "PATCH", body: change))).item
    }

    /// A request about the agent: what came back, or `AgentProblem` with the server's word and what it sent with it
    /// (`offline` when nothing came back). `ai`: it sends the person's words to Claude, so it waits for their consent.
    private func agentCall(_ request: URLRequest, ai: Bool = false) async throws -> Data {
        // Nothing goes to the AI before the person allows it (AIConsent).
        if ai, !AIGate.isOpen { throw AgentProblem.notConfigured }
        var r = request
        if let token = token.withLock({ $0 }) { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: r)
        } catch is URLError {
            throw AgentProblem.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(status) else { throw AgentProblem.decode(data, status: status) }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw AgentProblem("failed", status: 502)
        }
    }
}

/// Backends without the agent (test doubles; a server that doesn't have it): it isn't available.
extension Backend {
    func agentDay(_ day: DayKey) async throws -> AgentDay { throw AgentProblem.notConfigured }
    func agentSettings(auto: Bool?, notes: String?) async throws -> AgentSettings { throw AgentProblem.notConfigured }
    func agentRun(day: DayKey, lang: String) async throws -> AsyncThrowingStream<AgentEvent, Error> { throw AgentProblem.notConfigured }
    func agentAnswer(taskId: String, answer: String, lang: String) async throws -> AgentAnswer { throw AgentProblem.notConfigured }
    func agentChange(taskId: String, words: String, text: String?, lang: String) async throws -> AgentChange { throw AgentProblem.notConfigured }
    func agentGive(day: DayKey, title: String, id: String, lang: String) async throws -> AgentGiven { throw AgentProblem.notConfigured }
    func agentEdit(taskId: String, change: AgentEdit) async throws -> AgentItem { throw AgentProblem.notConfigured }
}
