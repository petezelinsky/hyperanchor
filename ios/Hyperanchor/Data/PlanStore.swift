import Foundation
import Observation

/// Claude's steps for where a goal has nothing planned (the Roadmap's "Plan next steps", `usePlans` on the web). They are
/// only offered: nothing is kept until the person adds them. An offer lasts while the app is open: leaving the Roadmap and
/// coming back finds it where it was, and an answer that comes while another page is open waits here.
@MainActor
@Observable
final class PlanStore {
    enum Plan: Equatable {
        /// Asking.
        case think
        case offer([PlanIdea])
        /// Why there are none (kept as it is in the code; `plan` says it in the language on screen). `spent`: the day whose AI
        /// tokens are all used, so there is nothing to try again before the next one.
        case problem(String, spent: DayKey?)
    }

    /// By goal.
    private var plans: [String: Plan] = [:]

    @ObservationIgnored private let backend: Backend
    /// Whether changes still wait to be saved: the steps added a moment ago go first, so Claude is told of them.
    @ObservationIgnored private let waiting: () -> Bool
    @ObservationIgnored var onUnauthorized: () -> Void = {}
    /// Which question a goal's answer is waited for by.
    @ObservationIgnored private var asked: [String: UUID] = [:]

    init(backend: Backend, waiting: @escaping () -> Bool) {
        self.backend = backend
        self.waiting = waiting
    }

    func plan(_ goal: String, today: DayKey) -> Plan? {
        guard case .problem(let why, let spent)? = plans[goal] else { return plans[goal] }
        // (A new day has tokens of its own.)
        return spent == nil || spent == today ? .problem(tr(why), spent: spent) : nil
    }

    /// The steps on offer, by goal, for the map.
    var ideas: [String: [PlanIdea]] {
        plans.compactMapValues { if case .offer(let ideas) = $0 { ideas } else { nil } }
    }

    /// Asks Claude for a few steps for the first days of a goal's way with nothing planned.
    func ask(_ g: RoadmapWorld.Ahead, today: DayKey) {
        guard let days = RoadmapWorld.daysToPlan(g), plans[g.id] != .think else { return }
        let mine = UUID()
        asked[g.id] = mine
        plans[g.id] = .think
        Task { [backend, waiting] in
            for _ in 0..<30 where waiting() { try? await Task.sleep(for: .milliseconds(100)) }
            let answer: Plan?
            do {
                let steps = try await backend.planStretch(goalId: g.id, today: today, from: DayKey(ordinal: days.from), to: DayKey(ordinal: days.to))
                answer = steps.isEmpty ? .problem(Self.words(.failed), spent: nil) : .offer(steps)
            } catch APIError.unauthorized {
                answer = nil
                onUnauthorized()
            } catch {
                let why = error as? AIFailure ?? .failed
                answer = .problem(Self.words(why), spent: why == .limit ? today : nil)
            }
            // (Nobody waits for the answer once an earlier offer is back: an Undo while Claude was thinking.)
            guard asked[g.id] == mine, plans[g.id] == .think else { return }
            plans[g.id] = answer
        }
    }

    /// The offer taken (its steps are tasks now) or waved away.
    func drop(_ goal: String) { plans[goal] = nil }

    /// On offer again (the steps taken were taken back).
    func offer(_ goal: String, _ ideas: [PlanIdea]) { plans[goal] = .offer(ideas) }

    /// Everything was erased.
    func reset() {
        plans = [:]
        asked = [:]
    }

    private static func words(_ why: AIFailure) -> String {
        switch why {
        case .limit: mark("That’s all of today’s AI tokens. More tomorrow.")
        case .busy: mark("AI is busy right now. Try again in a moment.")
        case .offline: mark("You’re offline. Try again when you’re back.")
        default: mark("AI couldn’t plan these weeks. Try again.")
        }
    }
}
