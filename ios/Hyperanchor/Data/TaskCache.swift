import Foundation
import os

/// What a store keeps on disk, one file per signed-in account.
protocol Kept: Codable, Sendable {
    /// What its files are called ("tasks" for "tasks-<account>.json").
    static var name: String { get }
}

/// The tasks and the queue of unsent changes, on disk: the app opens instantly with what it had and keeps changes made
/// offline across launches.
struct KeptTasks: Kept {
    static let name = "tasks"
    var version = 1
    var tasks: [TaskItem]
    var outbox: [PendingOperation]
    /// The days the server has told of, and the person's first day with a task (missing in files saved before they were
    /// kept).
    var known: [ClosedRange<DayKey>]?
    var first: DayKey?
}

/// The goals and their waiting changes.
struct KeptGoals: Kept {
    static let name = "goals"
    var version = 1
    var goals: [Goal]
    var outbox: [GoalOperation]
    /// The goals are all there as the server had them, even if there are none (missing in files written before it was kept).
    var ready: Bool?
}

typealias TaskCache = DiskCache<KeptTasks>
typealias GoalCache = DiskCache<KeptGoals>

/// One store's copy on disk. Encoding and writing happen on the cache's own queue, never on the main thread; when several
/// copies wait there, only the latest is written.
final class DiskCache<Copy: Kept>: Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "app.hyperanchor.cache.\(Copy.name)", qos: .utility)
    /// What the file is to become: a copy, or gone (`.some(nil)`); nil when it is as it should be.
    private let next = OSAllocatedUnfairLock<Copy??>(initialState: nil)

    /// `account` keeps different people's tasks apart on a shared device.
    init(directory: URL, account: String) {
        let safe = account.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "default"
        url = directory.appending(path: "\(Copy.name)-\(safe).json")
    }

    static var defaultDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func load() -> Copy? {
        finish()
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Copy.self, from: data)
    }

    func save(_ copy: Copy) { make(copy) }

    func clear() { make(nil) }

    /// Waits until the file is written (the app is about to be suspended, or the store let go).
    func finish() { queue.sync {} }

    private func make(_ copy: Copy?) {
        let waiting = next.withLock { next in
            defer { next = .some(copy) }
            return next != nil
        }
        guard !waiting else { return }
        queue.async { [next, url] in
            guard let latest = next.withLock({ next in
                defer { next = nil }
                return next
            }) else { return }
            if let copy = latest {
                guard let data = try? JSONEncoder().encode(copy) else { return }
                try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
