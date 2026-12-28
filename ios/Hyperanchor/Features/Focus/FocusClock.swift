import SwiftUI
import UIKit

/// The focus timer (the web's `useFocusTimer`): optional, for a stretch of focus. It lives in focus itself; the clock in the bar shows it, a
/// disc that goes as the time does (`FocusSign`), and the page stays empty but for the task. When the time is up a message at the foot says so, until it is answered or the next task or round begins. The screen stays
/// awake while a round runs, and only then. Leaving focus ends it.
@MainActor @Observable
final class FocusClock {
    /// When the running round started and when it is up; nil at rest.
    private(set) var started: Date?
    private(set) var end: Date? {
        // Nobody touches the phone during a round: left to itself, it would lock long before the time is up.
        didSet { UIApplication.shared.isIdleTimerDisabled = running }
    }
    /// The round ran out, and nothing has come after it yet.
    private(set) var over = false
    /// The running (or the last) round's length, in seconds.
    private(set) var total: TimeInterval = 25 * 60
    /// How many rounds have run out here: each one is felt.
    private(set) var rounds = 0
    /// The timer is open: how long is being set, or what is left looked at. Focus's keys are the timer's meanwhile.
    var open = false
    /// When the round was begun or made longer last.
    private var changed = Date.distantPast
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// How long a minute lasts: a second with `-demo -quickFocus`, so tests and screenshots see a round run out.
    static var minute: TimeInterval = 60

    var running: Bool { end != nil }

    /// The round's length in minutes ("25 minutes are up").
    var minutes: Int { Int((total / Self.minute).rounded()) }

    /// Seconds left of the round at `date`; none at rest.
    func left(at date: Date) -> TimeInterval {
        guard let end else { return 0 }
        // (Whoever looks at it now and then may still have the time from before it was changed.)
        return min(total, max(0, end.timeIntervalSince(max(date, changed))))
    }

    /// The same in minutes.
    func minutesLeft(at date: Date) -> Double { left(at: date) / Self.minute }

    /// Whole seconds before the end the figures change: a moment to count them from.
    var beat: Date? { end.map { $0.addingTimeInterval(-total.rounded(.up)) } }

    /// Starts a round of `minutes` (another one at once when the last just ran out).
    func start(minutes: Int) {
        let now = Date.now
        run(from: now, until: now.addingTimeInterval(TimeInterval(minutes) * Self.minute))
    }

    /// Makes the running round longer or shorter: from now on so many minutes are left of it.
    func change(left minutes: Int) {
        guard let started else { return }
        run(from: started, until: .now.addingTimeInterval(TimeInterval(minutes) * Self.minute))
    }

    /// A round begun before iOS ended the app goes on as if nothing had happened.
    func goOn(_ round: ClosedRange<Date>) {
        run(from: round.lowerBound, until: round.upperBound)
    }

    private func run(from start: Date, until end: Date) {
        changed = .now
        total = end.timeIntervalSince(start)
        started = start
        self.end = end
        over = false
        waiting?.cancel()
        // The clock it sleeps on keeps going while the phone does: back from the background, a round that ended
        // meanwhile is over at once.
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.end == end else { return }
            self.started = nil
            self.end = nil
            self.over = true
            self.rounds += 1
        }
    }

    /// Stops the round: there is no pause, the next one starts from the full length.
    func stop() {
        waiting?.cancel()
        waiting = nil
        started = nil
        end = nil
        over = false
    }

    /// The time being up has been taken note of: the next task has begun.
    func goPast() { over = false }
}

/// A moment for every whole second of the running round, counted from its start; at rest, just the one moment.
struct FocusSeconds: TimelineSchedule {
    let start: Date?

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        guard let start else {
            var once: Date? = startDate
            return AnyIterator { defer { once = nil }; return once }
        }
        var next = start.addingTimeInterval(max(0, startDate.timeIntervalSince(start)).rounded(.down))
        return AnyIterator {
            defer { next = next.addingTimeInterval(1) }
            return next
        }
    }
}
