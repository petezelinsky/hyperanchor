import Foundation
import Observation

/// The AI summaries as this app knows them, by account and period ("…:week:2026-11-09"): what the server keeps of each,
/// and what is going on with it here (summaryStore.ts on the web). It outlives whatever shows it: a period stepped away
/// from is still being written, and has its summary there at once when it is back on screen.
@MainActor
@Observable
final class SummaryBook {
    static let shared = SummaryBook()

    /// One period's summary.
    struct Known: Hashable, Sendable {
        /// What the server keeps; nil: not heard yet.
        var state: SummaryState?
        /// When the server was last asked for it.
        var asked: Date?
        var writing = false
        /// Why it didn't come.
        var problem: SummaryProblem?
        /// The one written here and not looked at yet: it is seen arriving.
        var fresh: String?
    }

    private var known: [String: Known] = [:]

    /// What was heard less than a minute ago isn't asked for again.
    private static let recent: TimeInterval = 60

    init() {
        // Summaries used to be kept on this device, and could be hidden on the page; they live on the server now, so the
        // old copies (and the old choice) go.
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("summary:") || key == "summaryHidden" {
            defaults.removeObject(forKey: key)
        }
    }

    nonisolated static func key(_ account: String, _ period: Stats.Period, _ start: DayKey) -> String {
        "\(account):\(period.rawValue):\(start)"
    }

    subscript(key: String) -> Known { known[key] ?? Known() }

    /// The period's mark, for the button in the bar.
    func mark(_ key: String) -> SummaryMark {
        self[key].writing ? .writing : self[key].state?.current != nil ? .written : .none
    }

    /// Asks the server for the periods named, in one request; `again`, whatever was heard already.
    func read(_ backend: Backend, account: String, _ periods: [(period: Stats.Period, start: DayKey)], again: Bool = false) async {
        let now = Date.now
        var asked: [(name: String, key: String, had: Known)] = []
        for (period, start) in periods {
            let key = Self.key(account, period, start)
            let had = self[key]
            let heard = !again && had.asked.map { now.timeIntervalSince($0) < Self.recent } ?? false
            if !had.writing, !heard, !asked.contains(where: { $0.key == key }) { asked.append(("\(period.rawValue):\(start)", key, had)) }
        }
        guard !asked.isEmpty else { return }
        for a in asked { known[a.key, default: Known()].asked = now }
        do {
            // (Read to the end, whatever period is on screen by then: stepped through quickly, none of them is said not to have
            // come.)
            let names = asked.map(\.name)
            let states = try await Task { try await backend.summaryStates(names) }.value
            // One written or deleted here meanwhile knows better than this answer does.
            for a in asked where !self[a.key].writing && self[a.key].state == a.had.state {
                guard let state = states[a.name] else { continue }
                known[a.key]?.state = state
                if a.had.problem == .unread { known[a.key]?.problem = nil }
            }
        } catch {
            for a in asked {
                known[a.key]?.asked = a.had.asked
                if self[a.key].state == nil { known[a.key]?.problem = .unread }
            }
        }
    }

    /// Asks Claude for a summary, and keeps what comes back whether or not its period is still on screen. Throws only when
    /// the server doesn't know the account any more.
    func write(_ backend: Backend, account: String, _ input: SummaryInput, offer: AIOffer) async throws {
        let key = Self.key(account, input.period, input.start)
        guard !self[key].writing else { return }
        known[key, default: Known()].writing = true
        leave(key)
        var input = input
        let lang = Language.shared.current
        if lang != .en { input.lang = lang.rawValue }
        do {
            let answer = try await backend.summarize(input)
            // (Signed out meanwhile: no one here to keep it for.)
            guard self[key].writing else { return }
            offer.left(answer.left)
            guard let saved = answer.saved else { throw AIFailure.failed }
            // Every period of the account counts one summary more (the history is offered from any of them).
            for other in known.keys where other.hasPrefix("\(account):") { known[other]?.state?.total += 1 }
            let total = self[key].state?.total ?? 1
            known[key] = Known(state: SummaryState(current: saved, since: saved.done, total: total), asked: .now, fresh: saved.id)
        } catch let locked as SummaryLocked {
            end(key, .locked(toGo: locked.need - locked.done))
            // It counts otherwise than this page does (one was written on another device, say): what it knows is read again.
            await read(backend, account: account, [(input.period, input.start)], again: true)
        } catch APIError.unauthorized {
            end(key, nil)
            throw APIError.unauthorized
        } catch {
            let failure = error as? AIFailure ?? .failed
            if failure == .limit { offer.left(0) }
            end(key, .failed(failure))
        }
    }

    private func end(_ key: String, _ problem: SummaryProblem?) {
        known[key]?.writing = false
        known[key]?.problem = problem
    }

    /// The period's summary leaves the screen: it has been seen arriving, and what went wrong is not said again.
    func leave(_ key: String) {
        known[key]?.fresh = nil
        known[key]?.problem = nil
    }

    /// One was deleted from the history: its period's next one still waits (`since` stays), and its page shows the one
    /// before it, if the server still keeps any.
    func forget(_ backend: Backend, account: String, _ saved: SavedSummary) async {
        var shown = false
        for (key, had) in known where key.hasPrefix("\(account):") {
            guard var state = had.state else { continue }
            if state.current?.id == saved.id { (state.current, shown) = (nil, true) }
            state.total = max(0, state.total - 1)
            known[key]?.state = state
        }
        guard shown, let period = Stats.Period(rawValue: saved.period) else { return }
        await read(backend, account: account, [(period, saved.start)], again: true)
    }

    /// Signed out, or the account deleted: nothing of anyone's summaries stays in memory.
    func reset() { known = [:] }
}

/// A period without a summary, with one, or with one being written (the button in the bar shows which).
enum SummaryMark: Sendable { case none, written, writing }

/// Why a period's summary didn't come.
enum SummaryProblem: Hashable, Sendable {
    /// What the server keeps of it couldn't be read.
    case unread
    /// The server counts the period's tasks itself: so many more to go.
    case locked(toGo: Int)
    /// Claude's answer didn't come.
    case failed(AIFailure)
}

/// Where a period's summary stands, for the panel to show: whether it can be written, or why not (as AiSummary.tsx works
/// it out).
struct SummaryStanding: Hashable, Sendable {
    /// About what a summary costs, in tokens (`SUMMARY_ESTIMATE`): with fewer left today there is none.
    static let estimate = 3000

    /// How many more tasks it waits for, 0: none; nil: not known yet.
    let toGo: Int?
    /// Today's tokens are used up.
    let spent: Bool
    /// It can be written now.
    let can: Bool
    /// What went wrong, in a sentence.
    let trouble: String?

    /// `done`: the period's tasks done, as the page counts them (nil: they haven't come yet); `left`: today's tokens left
    /// (nil: not known).
    init(_ known: SummaryBook.Known, _ period: Stats.Period, done: Int?, left: Int?) {
        let toGo = known.state.flatMap { state in done.map { period.toUnlock(done: $0, since: state.since) } }
        self.toGo = toGo
        spent = known.problem == .failed(.limit) || left.map { $0 < Self.estimate } ?? false
        can = toGo == 0 && !spent && !known.writing
        trouble = known.writing ? nil : known.problem?.words(toGo: toGo)
    }
}

private extension SummaryProblem {
    /// In a sentence; nil where the panel says it another way (today's tokens; the count it shows itself, `toGo`).
    func words(toGo: Int?) -> String? {
        switch self {
        case .locked(let n): toGo == 0 && n > 0 ? AnalyticsWords.unlocks(after: n) : nil
        case .unread: tr("The summary didn’t load. Check your connection.")
        case .failed(let failure):
            switch failure {
            case .limit: nil
            case .notConfigured: tr("The summary isn’t set up on this server yet.")
            case .refused: tr("This one couldn’t be summarized.")
            case .busy: tr("AI is busy right now. Try again in a moment.")
            case .offline: tr("You’re offline. Try again when you’re back.")
            case .failed, .tooLong: tr("The summary didn’t come through. Try again.")
            }
        }
    }
}
