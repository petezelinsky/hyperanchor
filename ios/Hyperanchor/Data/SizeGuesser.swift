import Foundation
import Observation

/// Claude's size guesses, as the web asks for them (src/components/sizing.ts). Two kinds: a new task's while it is
/// written (`guess`), and the loaded tasks that have no size yet, a few dozen at a time in the background (`sizeSoon`).
/// Guesses have a small budget of their own each day: once the server says it is used up, or busy, they wait a while
/// before asking again, and a title already guessed is answered from memory.
@MainActor
@Observable
final class SizeGuesser {
    @ObservationIgnored private let backend: Backend
    /// Titles already guessed while the app runs (the same words are never asked twice), by `Sizes.sameTitle`.
    @ObservationIgnored private var known: [String: SizeGuess] = [:]
    /// Until when nothing is asked (the day's guesses used up, or the server busy): shared by both kinds of guess.
    @ObservationIgnored private var heldUntil = Date.distantPast
    /// Tasks already asked about (each once while the app runs).
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var busy = false
    /// A run that came while a request was out: it runs once that request is back.
    @ObservationIgnored private var missed = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private weak var store: TaskStore?
    @ObservationIgnored private var today = DayKey.today()

    init(backend: Backend) {
        self.backend = backend
    }

    /// Claude's guess for a task being written: a size, a task of the person's it is like, and for a big task of several
    /// jobs the parts it offers. Nil without one just now: no words, no network, or the day's guesses used up.
    func guess(_ title: String) async -> SizeGuess? {
        let key = Sizes.sameTitle(title)
        guard !key.isEmpty else { return nil }
        if let hit = known[key] { return hit }
        guard Date.now >= heldUntil else { return nil }
        do {
            let answer = try await backend.guessSize(title: title.trimmingCharacters(in: .whitespacesAndNewlines))
            if known.count > 300 { known.removeAll() }
            known[key] = answer
            return answer
        } catch {
            if let failure = error as? AIFailure, failure == .limit || failure == .busy { hold(Self.wait(after: failure)) }
            return nil
        }
    }

    /// Sizes the tasks `store` has that have none yet, in the background: the days nearest `today` first, a batch at a
    /// time, one request after another. The server keeps each size as Claude's guess (never over a size the person
    /// picked), with the parts it offers for a big task; the store shows them (`TaskStore.sized`). Call it when tasks
    /// load or change, while guesses are on (the person wants them, the server has the AI): it waits a moment, so a
    /// burst of changes makes one request. A task still waiting to be saved waits (the server doesn't know it yet).
    func sizeSoon(_ store: TaskStore, today: DayKey) {
        self.store = store
        self.today = today
        later(1.2)
    }

    /// Stops and forgets (another account, or guesses turned off).
    func reset() {
        timer?.cancel()
        timer = nil
        known = [:]
        asked = []
        heldUntil = .distantPast
        store = nil
    }

    private func later(_ seconds: Double) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    private func run() async {
        guard let store = self.store else { return }
        if busy {
            missed = true
            return
        }
        if Date.now < heldUntil {
            later(heldUntil.timeIntervalSinceNow + 1)
            return
        }
        let waiting = store.waitingIDs()
        var held = 0
        var todo: [TaskItem] = []
        for t in store.tasks.values where t.size == nil && !asked.contains(t.id) && !t.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if waiting.contains(t.id) { held += 1 } else { todo.append(t) }
        }
        guard !todo.isEmpty else {
            // A task the server doesn't have yet is asked about once it does.
            if held > 0 { later(4) }
            return
        }
        // Today, then the days ahead and behind it by how near they are (ahead first when it's a tie).
        let day = today
        todo.sort { (a: TaskItem, b: TaskItem) -> Bool in
            let x = a.date.days(since: day)
            let y = b.date.days(since: day)
            return abs(x) != abs(y) ? abs(x) < abs(y) : x > y
        }
        let batch = todo.prefix(Sizes.batch).map(\.id)
        busy = true
        do {
            let answer = try await backend.guessSizes(ids: batch)
            // Asked once; when the answer stopped short, the ones left unsized are asked again later.
            for id in batch where answer.failure == nil || answer.sizes[id] != nil { asked.insert(id) }
            store.sized(sizes: answer.sizes, splits: answer.splits)
            if let failure = answer.failure {
                let wait = Self.wait(after: failure)
                hold(wait)
                later(wait + 1)
            } else if todo.count > batch.count || missed {
                later(0.4)
            }
        } catch {
            let failure = error as? AIFailure
            if failure == .refused || failure == .failed {
                // Claude couldn't size these: they aren't asked about again.
                asked.formUnion(batch)
                later(0.4)
            } else if (error as? APIError) != .unauthorized {
                let wait = Self.wait(after: failure)
                hold(wait)
                later(wait + 1)
            }
        }
        busy = false
        missed = false
    }

    private func hold(_ seconds: Double) {
        heldUntil = max(heldUntil, Date.now.addingTimeInterval(seconds))
    }

    /// How long to wait after a refusal: the day's guesses used up wait longest, a busy server a little.
    private static func wait(after failure: AIFailure?) -> Double {
        switch failure {
        case .limit: 30 * 60
        case .busy, .notConfigured: 3 * 60
        default: 60
        }
    }
}
