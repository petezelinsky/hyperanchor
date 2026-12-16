import Foundation

// A day's tasks are in the person's own order (manual order only: the owner dropped the other orders, 2026-12-14).

enum TaskSorting {
    /// Creation order; ties (same timestamp) by id, so rows never shuffle.
    static func addedBefore(_ a: TaskItem, _ b: TaskItem) -> Bool {
        a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id < b.id
    }

    /// Where a task sits in its day's manual order: its position once it has been moved, its creation time (in
    /// milliseconds since 1970, like `Date.parse`) until then. `placeOf` in src/lib/tasks.ts.
    static func place(of task: TaskItem) -> Double {
        if let p = task.position { return p }
        return milliseconds(task.createdAt)
    }

    /// `Date.parse` of an ISO timestamp, in milliseconds (0 when it can't be read).
    static func milliseconds(_ iso: String) -> Double {
        if let d = try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return (d.timeIntervalSince1970 * 1000).rounded() }
        if let d = try? Date(iso, strategy: Date.ISO8601FormatStyle()) { return (d.timeIntervalSince1970 * 1000).rounded() }
        return 0
    }

    /// A position that puts a task between `before` and `after` (either may be missing): `placeBetween` on the web.
    static func placeBetween(_ before: TaskItem?, _ after: TaskItem?, now: Date = .now) -> Double {
        switch (before, after) {
        case let (b?, a?): (place(of: b) + place(of: a)) / 2
        case let (b?, nil): place(of: b) + 1000
        case let (nil, a?): place(of: a) - 1000
        case (nil, nil): (now.timeIntervalSince1970 * 1000).rounded()
        }
    }

    /// The tasks in their day's own order (`sortTasks` with the web's default sort): by place, ties in creation order.
    static func inOrder(_ tasks: [TaskItem]) -> [TaskItem] {
        tasks.sorted { a, b in
            let pa = place(of: a), pb = place(of: b)
            return pa != pb ? pa < pb : addedBefore(a, b)
        }
    }

    /// Title or notes contain the query (case-insensitive); an empty query matches everything.
    static func matches(_ task: TaskItem, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q.isEmpty || task.title.lowercased().contains(q) || task.notes.lowercased().contains(q)
    }
}
