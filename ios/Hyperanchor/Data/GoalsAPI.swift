import Foundation

/// Goals, the Roadmap, sizes, the Analytics summaries, the usage history and the account's name on the real server
/// (the routes in src/app/api, read for their exact shapes).
extension HTTPBackend {
    // MARK: Goals

    func fetchGoals(from: DayKey, week: DayKey) async throws -> GoalsSnapshot {
        let query = [URLQueryItem(name: "from", value: from.description), URLQueryItem(name: "week", value: week.description)]
        return try JSONDecoder().decode(GoalsSnapshot.self, from: try await send(URLRequest(url: url("api/goals", query: query))))
    }

    func createGoal(_ goal: Goal) async throws -> Goal? {
        struct Answer: Decodable { let goal: Goal }
        do {
            let data = try await send(request("api/goals", method: "POST", body: NewGoal(goal: goal)))
            return (try? JSONDecoder().decode(Answer.self, from: data))?.goal
        } catch APIError.server(409, _) {
            // Already there: an earlier attempt reached the server before the connection dropped.
            return nil
        } catch APIError.server(422, "too_many") {
            throw GoalFailure.tooMany
        }
    }

    /// A new goal as the server takes it.
    private struct NewGoal: Encodable {
        let goal: Goal

        enum CodingKeys: String, CodingKey { case id, title, description, due, dueKind, ai }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(goal.id, forKey: .id)
            try c.encode(goal.title, forKey: .title)
            try c.encode(goal.notes, forKey: .description)
            try c.encode(goal.due?.date, forKey: .due)
            try c.encode(goal.due?.kind, forKey: .dueKind)
            try c.encode(goal.ai, forKey: .ai)
        }
    }

    func updateGoal(id: String, change: GoalChange) async throws -> Goal? {
        struct Answer: Decodable { let goal: Goal }
        let data = try await send(request("api/goals/\(id)", method: "PATCH", body: change))
        return (try? JSONDecoder().decode(Answer.self, from: data))?.goal
    }

    func deleteGoal(id: String) async throws {
        do {
            _ = try await send(request("api/goals/\(id)", method: "DELETE"))
        } catch APIError.server(404, _) {
            // Already gone.
        }
    }

    func planWeek(today: DayKey, weekStart: Int) async throws -> WeekPlan {
        struct Body: Encodable { let today: DayKey; let weekStart: Int }
        var r = try request("api/goals/steps", method: "POST", body: Body(today: today, weekStart: weekStart))
        r.timeoutInterval = 70
        return try JSONDecoder().decode(WeekPlan.self, from: try await sendAI(r))
    }

    func setStep(id: String, state: GoalStep.State) async throws {
        struct Body: Encodable { let state: GoalStep.State }
        _ = try await send(request("api/goals/steps/\(id)", method: "PATCH", body: Body(state: state)))
    }

    // MARK: The Roadmap

    func fetchObstacles() async throws -> [Obstacle] {
        struct Answer: Decodable { let obstacles: [Obstacle] }
        return try JSONDecoder().decode(Answer.self, from: try await send(URLRequest(url: url("api/goals/obstacles")))).obstacles
    }

    func lookForObstacles(today: DayKey) async throws -> ObstacleLook {
        struct Body: Encodable { let today: DayKey }
        var r = try request("api/goals/obstacles", method: "POST", body: Body(today: today))
        r.timeoutInterval = 70
        return try JSONDecoder().decode(ObstacleLook.self, from: try await sendAI(r))
    }

    func setObstacle(id: String, removed: Bool) async throws {
        struct Body: Encodable { let removed: Bool }
        _ = try await send(request("api/goals/obstacles/\(id)", method: "PATCH", body: Body(removed: removed)))
    }

    func planStretch(goalID: String, today: DayKey, from: DayKey, to: DayKey) async throws -> (steps: [PlannedStep], left: Int) {
        struct Body: Encodable { let today: DayKey; let from: DayKey; let to: DayKey }
        struct Answer: Decodable { let steps: [PlannedStep]; let left: Int? }
        var r = try request("api/goals/\(goalID)/plan", method: "POST", body: Body(today: today, from: from, to: to))
        r.timeoutInterval = 60
        let answer = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        return (answer.steps, answer.left ?? 0)
    }

    // MARK: Sizes

    func guessSize(title: String) async throws -> SizeGuess {
        struct Body: Encodable { let title: String }
        struct Answer: Decodable {
            let size: Int
            let like: SizeGuess.Like?
            let split: [SplitPart]?

            enum CodingKeys: String, CodingKey { case size, like, split }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                size = try c.decode(Int.self, forKey: .size)
                like = try? c.decodeIfPresent(SizeGuess.Like.self, forKey: .like)
                split = try? c.decodeIfPresent([SplitPart].self, forKey: .split)
            }
        }
        var r = try request("api/tasks/size", method: "POST", body: Body(title: title))
        r.timeoutInterval = 30
        let answer = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        guard Sizes.isSize(answer.size) else { throw AIFailure.failed }
        return SizeGuess(size: answer.size, like: answer.like, split: answer.split.flatMap { Parts.isOffer($0) ? $0 : nil })
    }

    func guessSizes(ids: [String]) async throws -> SizeGuesses {
        struct Body: Encodable { let ids: [String] }
        /// One offer, kept only when it reads as one.
        struct MaybeSplit: Decodable {
            let parts: [SplitPart]?
            init(from decoder: Decoder) throws { parts = try? decoder.singleValueContainer().decode([SplitPart].self) }
        }
        struct Answer: Decodable {
            let sizes: [String: Int]?
            let splits: [String: MaybeSplit]?
            let error: String?
        }
        var r = try request("api/tasks/size", method: "POST", body: Body(ids: Array(ids.prefix(Sizes.batch))))
        r.timeoutInterval = 30
        let answer = try JSONDecoder().decode(Answer.self, from: try await sendAI(r))
        var splits: [String: [SplitPart]] = [:]
        for (id, offer) in answer.splits ?? [:] {
            if let parts = offer.parts, Parts.isOffer(parts) { splits[id] = parts }
        }
        let sizes = (answer.sizes ?? [:]).filter { Sizes.isSize($0.value) }
        let failure: AIFailure? = answer.error.map { AIFailure(rawValue: $0) ?? .failed }
        return SizeGuesses(sizes: sizes, splits: splits, failure: failure)
    }

    // MARK: Summaries

    func summaryState(_ period: SummaryPeriod, start: DayKey) async throws -> SummaryState {
        let query = [URLQueryItem(name: "period", value: period.rawValue), URLQueryItem(name: "start", value: start.description)]
        return try JSONDecoder().decode(SummaryState.self, from: try await send(URLRequest(url: url("api/summaries", query: query))))
    }

    func summaryStates(_ periods: [(period: SummaryPeriod, start: DayKey)]) async throws -> [String: SummaryState] {
        struct Answer: Decodable { let states: [String: SummaryState] }
        guard !periods.isEmpty else { return [:] }
        let keys = periods.prefix(8).map { SummaryState.key($0.period, start: $0.start) }.joined(separator: ",")
        let r = URLRequest(url: url("api/summaries", query: [URLQueryItem(name: "keys", value: keys)]))
        return try JSONDecoder().decode(Answer.self, from: try await send(r)).states
    }

    func savedSummaries() async throws -> [SavedSummary] {
        struct Answer: Decodable { let items: [SavedSummary] }
        return try JSONDecoder().decode(Answer.self, from: try await send(URLRequest(url: url("api/summaries")))).items
    }

    func deleteSummary(id: String) async throws {
        do {
            _ = try await send(request("api/summaries/\(id)", method: "DELETE"))
        } catch APIError.server(404, _) {
            // Already gone.
        }
    }

    // MARK: Usage, the account

    func usage(history days: Int) async throws -> Usage {
        let r = URLRequest(url: url("api/usage", query: [URLQueryItem(name: "history", value: String(max(1, min(60, days))))]))
        return try JSONDecoder().decode(Usage.self, from: try await send(r))
    }

    func renameAccount(_ name: String) async throws -> String {
        struct Body: Encodable { let name: String }
        struct Answer: Decodable { let name: String }
        let data = try await send(request("api/account", method: "PATCH", body: Body(name: name)))
        return try JSONDecoder().decode(Answer.self, from: data).name
    }
}
