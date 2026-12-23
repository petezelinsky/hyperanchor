import Foundation

/// What was waved away ("Not now") of the things the person keeps doing, and for which days: kept for each account on this
/// device for four weeks (`Passed` in src/components/prefs.ts). A thing waved away isn't offered for that day again;
/// waved away on three days within that time, it rests until the oldest of them is forgotten.
struct Passed: Equatable {
    private(set) var days: [String: [DayKey]] = [:]

    private static let kept = 28
    private static let rest = 3
    private static func key(_ account: String) -> String { "habitsPassed:\(account)" }

    static func read(account: String, today: DayKey, defaults: UserDefaults) -> Passed {
        let saved = defaults.dictionary(forKey: key(account)) as? [String: [String]] ?? [:]
        return Passed(days: saved.mapValues { $0.compactMap(DayKey.init) }).since(today)
    }

    func save(account: String, defaults: UserDefaults) {
        defaults.set(days.mapValues { $0.map(\.description) }, forKey: Self.key(account))
    }

    static func forget(account: String, defaults: UserDefaults) {
        defaults.removeObject(forKey: key(account))
    }

    /// Without the days too long ago to count.
    func since(_ today: DayKey) -> Passed {
        let from = today.adding(days: -Self.kept)
        return Passed(days: days.mapValues { $0.filter { $0 >= from } }.filter { !$0.value.isEmpty })
    }

    /// Whether a thing was waved away for `day`.
    func isPassed(_ key: String, on day: DayKey) -> Bool { days[key]?.contains(day) ?? false }
    /// Whether a thing was waved away often enough lately to be let alone for a while.
    func isMuted(_ key: String) -> Bool { (days[key]?.count ?? 0) >= Self.rest }

    /// A thing waved away for `day`, or that taken back.
    mutating func pass(_ key: String, on day: DayKey, _ on: Bool) {
        let others = (days[key] ?? []).filter { $0 != day }
        let next = on ? others + [day] : others
        days[key] = next.isEmpty ? nil : next
    }

    /// Nothing said about a thing any more: it was added, so it is wanted after all.
    mutating func forget(_ key: String) { days[key] = nil }
}

/// The goals whose step for today was added or waved away: today offers nothing more for them until tomorrow
/// (`readRested` / `saveRested` on the web). Kept for the day it was written on; another day starts afresh.
struct RestedGoals: Equatable {
    var day: DayKey?
    var goals: Set<String> = []

    private static let key = "restedGoals"

    static func read(defaults: UserDefaults) -> RestedGoals {
        guard let saved = defaults.dictionary(forKey: key), let day = (saved["day"] as? String).flatMap(DayKey.init),
              let goals = saved["goals"] as? [String] else { return RestedGoals() }
        return RestedGoals(day: day, goals: Set(goals))
    }

    func save(defaults: UserDefaults) {
        guard let day else { return defaults.removeObject(forKey: Self.key) }
        defaults.set(["day": day.description, "goals": goals.sorted()], forKey: Self.key)
    }

    /// The goals resting on `today`.
    func on(_ today: DayKey) -> Set<String> { day == today ? goals : [] }
}
