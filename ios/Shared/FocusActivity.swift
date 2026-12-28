import ActivityKit
import AppIntents
import Foundation

/// Focus outside the app, on the Lock Screen and in the Dynamic Island: the task in hand, and what is left of the round.
struct FocusActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        /// The task in hand, and its words.
        var id: String
        var title: String
        /// It was ticked just now.
        var done = false
        /// Which of the day's tasks it is, and out of how many.
        var n: Int
        var count: Int
        /// The running round, from start to end; nil: none runs.
        var round: ClosedRange<Date>?
        /// Everything is done.
        var finished = false

        /// The round's length ("25 minutes are up").
        var minutes: Int { round.map { max(1, Int(($0.upperBound.timeIntervalSince($0.lowerBound) / 60).rounded())) } ?? 0 }
    }

    /// Tapped, it opens the app on Focus.
    static let url = URL(string: "hyperanchor://focus")
}

/// What the buttons outside the app do. They are pressed in the app's own process, which says what that is (`AppModel`).
@MainActor
final class FocusHand {
    enum Act: Sendable { case done, later }

    static let shared = FocusHand()
    var act: @MainActor (Act, String) async -> Void = { _, _ in }

    func press(_ what: Act, _ task: String) async { await act(what, task) }
}

/// The box on the task in hand.
struct FocusDoneIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Done"
    static let isDiscoverable = false
    @Parameter(title: "Task") var task: String

    init() {}
    init(task: String) { self.task = task }

    func perform() async throws -> some IntentResult {
        await FocusHand.shared.press(.done, task)
        return .result()
    }
}

/// On to the next one; this one comes back at the end.
struct FocusLaterIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Later"
    static let isDiscoverable = false
    @Parameter(title: "Task") var task: String

    init() {}
    init(task: String) { self.task = task }

    func perform() async throws -> some IntentResult {
        await FocusHand.shared.press(.later, task)
        return .result()
    }
}
