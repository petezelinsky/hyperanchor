import Foundation

/// How long Claude's size guesses wait after the server said no (`heldUntil` in src/components/sizing.ts), shared by the
/// guess while a task is written and the guesses in the background: the day's guesses used up, 30 minutes; a busy
/// server (or one without the key), 3 minutes; anything else, a minute.
@MainActor
enum SizeHold {
    private(set) static var until = Date.distantPast

    static var holding: Bool { Date.now < until }

    static func wait(after failure: Error) -> TimeInterval {
        switch failure {
        case AIFailure.limit: 30 * 60
        case AIFailure.busy, AIFailure.notConfigured: 3 * 60
        default: 60
        }
    }

    static func hold(after failure: Error) {
        // A request given up on here (the words changed, signing out) is no answer from the server: nothing to wait for.
        guard !failure.isCancellation else { return }
        until = max(until, .now.addingTimeInterval(wait(after: failure)))
    }

    /// A new account starts afresh.
    static func reset() { until = .distantPast }
}

/// Claude's guesses for the tasks the app holds that have no size yet (`useSizeGuesses` in src/components/sizing.ts), in
/// the background: a moment after the tasks change, today first and then the days ahead and behind by how near they are,
/// up to `TaskSize.batch` in one request, one request after another. The server keeps each as Claude's guess (never over a
/// size the person picked) and the store shows them at once. A task is asked about once a launch; one still waiting to
/// be saved waits for the server to have it.
@MainActor
final class SizeGuessing {
    private let backend: Backend
    private weak var store: TaskStore?
    private let today: () -> DayKey
    /// The person wants guesses (Settings) and the server can make them.
    private let allowed: () -> Bool
    private var asked: Set<String> = []
    private var busy = false
    /// A run that came while a request was out: it runs once that request is back.
    private var missed = false
    /// The wait before the next run. A later `soon` cancels the wait, never a request already out (the web's
    /// `clearTimeout`): that one runs in `running`.
    private var timer: Task<Void, Never>?
    private var running: Task<Void, Never>?
    /// The app is in the background: nothing is asked until it comes back (the web skips a hidden tab).
    private var asleep = false

    init(backend: Backend, store: TaskStore, today: @escaping () -> DayKey, allowed: @escaping () -> Bool) {
        self.backend = backend
        self.store = store
        self.today = today
        self.allowed = allowed
    }

    /// Runs a moment from now (after a load or a new task), so a burst of changes makes one request.
    func soon(after delay: TimeInterval = 1.2) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.start()
        }
    }

    /// The app went to the background: the wait stops (a request already out finishes).
    func sleep() {
        asleep = true
        timer?.cancel()
    }

    /// The app is back: a moment from now, the tasks are looked at again.
    func wake() {
        asleep = false
        soon()
    }

    /// Signed out: the next account's tasks are asked about afresh.
    func reset() {
        timer?.cancel()
        running?.cancel()
        asked = []
        missed = false
    }

    private func start() {
        if busy { missed = true; return }
        running = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        guard allowed(), !asleep, let store else { return }
        if busy { missed = true; return }
        if SizeHold.holding { return soon(after: SizeHold.until.timeIntervalSinceNow + 1) }
        let waiting = store.waitingIDs, now = today()
        var held = 0
        let todo = store.tasks.values.filter { task in
            guard task.size == nil, !asked.contains(task.id), !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            // (The same thing on many days is asked about once, on its day: the days after it take that size.)
            if Run.Mark(task.id) != nil, task.date > now || store.sizedAsBefore(task) { return false }
            if waiting.contains(task.id) { held += 1; return false }
            return true
        }
        guard !todo.isEmpty else {
            // A task the server doesn't have yet is asked about once it does.
            if held > 0 { soon(after: 4) }
            return
        }
        let day = now.ordinal
        // Today, then the days ahead and behind it by how near they are (ahead first on a tie).
        let batch = todo.sorted { a, b in
            let x = a.date.ordinal - day, y = b.date.ordinal - day
            return abs(x) != abs(y) ? abs(x) < abs(y) : x != y ? x > y : a.id < b.id
        }.prefix(TaskSize.batch).map(\.id)
        busy = true
        defer {
            busy = false
            missed = false
        }
        do {
            let answer = try await backend.guessSizes(ids: batch)
            // Asked once a launch; when the answer stopped short (an error), the ones left unsized are asked again later.
            asked.formUnion(batch.filter { answer.error == nil || answer.sizes[$0] != nil })
            store.sized(answer.sizes, splits: answer.splits)
            if let error = answer.error {
                // Some were sized and the rest not (the day's guesses ran out midway, say): those wait as a refusal would.
                let failure = AIFailure(rawValue: error) ?? .failed
                SizeHold.hold(after: failure)
                soon(after: SizeHold.wait(after: failure) + 1)
            } else if todo.count > batch.count || missed {
                soon(after: 0.4)
            }
        } catch AIFailure.refused, AIFailure.failed {
            // Claude couldn't size these: they aren't asked about again this launch.
            asked.formUnion(batch)
            soon(after: 0.4)
        } catch APIError.unauthorized {
            // Signing in again starts over.
        } catch let failure where failure.isCancellation {
            // Given up on here (signing out): nothing to wait for.
        } catch {
            SizeHold.hold(after: error)
            soon(after: SizeHold.wait(after: error) + 1)
        }
    }
}

extension Error {
    /// The request was given up on by the app itself (its task cancelled), not answered.
    var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}
