import Foundation

/// A change to the goals waiting to reach the server. Kept on disk with the goals, like the tasks' outbox.
struct PendingGoalChange: Codable, Sendable, Identifiable {
    enum Kind: Codable, Sendable {
        case create(Goal)
        case update(GoalChange)
        case delete
        /// A suggested step waved away (`.dismissed`) or brought back (`.new`), with the step itself to show meanwhile.
        case step(GoalStep, GoalStep.State)

        var isCreate: Bool { if case .create = self { true } else { false } }
    }

    var id = UUID()
    /// The goal's id; for `.step`, the step's.
    let targetID: String
    var kind: Kind
    /// What a message calls it ("Couldn’t save “Run a half marathon”.").
    var title: String
    var attempts = 0
}

/// The goals, the week's suggested steps and the goal changes not yet sent, on disk: the goals open at once with what
/// there was, and changes made offline outlive the app. One file per signed-in account.
final class GoalCache: Sendable {
    struct Snapshot: Codable, Sendable {
        var version = 1
        var goals: [Goal]
        var steps: [GoalStep]
        var outbox: [PendingGoalChange]
        /// Until when planning the week waits after a try that didn't work out.
        var planHold: Date?
        /// That wait is for today's AI allowance to come back.
        var planHoldLimit = false
    }

    let url: URL
    private let queue = DispatchQueue(label: "app.hyperanchor.goal-cache", qos: .utility)

    /// `account` keeps different people's goals apart on a shared device.
    init(directory: URL, account: String) {
        let safe = account.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "default"
        url = directory.appending(path: "goals-\(safe).json")
    }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    /// Writes in the background; the latest snapshot wins.
    func save(_ snapshot: Snapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        let url = url
        queue.async {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    func clear() {
        let url = url
        queue.async { try? FileManager.default.removeItem(at: url) }
    }
}
