import Foundation
import Observation

/// The first days with Hyperanchor: what someone who has just come can begin with, and the few things worth knowing, one at
/// a time and each when it is of use. The agent says them under the day's tasks (`LessonRow`); a thing that was done, or was
/// told on an earlier day, isn't told any more, and all of it ends with a tap on the cross. Who was here before is never told.
@MainActor
@Observable
final class FirstSteps {
    static let shared = FirstSteps()

    enum Lesson: String, CaseIterable {
        case tick, move, open, goal, agent
    }

    /// A task on offer on the first visit. Taken, it keeps its id: the very card it was offered on is the task's.
    struct Start: Identifiable, Equatable {
        let id = TaskItem.newID()
        /// Its title as `tr` knows it: while it is only offered, it is in the language on screen.
        let words: String
        let size: TaskSize
        /// Its place in the day: taken in whatever order, they stay as they stood.
        var place = 0.0

        var title: String { tr(words) }
    }

    private(set) var on = false
    /// It is the first visit itself: they came with this launch.
    private(set) var justCame = false
    private(set) var starts: [Start] = []
    private var known: Set<Lesson> = []
    /// The day each was first told on.
    private var told: [Lesson: DayKey] = [:]
    @ObservationIgnored private var defaults: UserDefaults?

    private static let onKey = "firstSteps", knownKey = "firstSteps.known", toldKey = "firstSteps.told"

    /// Where this device keeps them. `fresh`: as if nobody had been here (the demo's newcomer).
    func use(_ defaults: UserDefaults, fresh: Bool) {
        self.defaults = defaults
        if fresh { [Self.onKey, Self.knownKey, Self.toldKey].forEach(defaults.removeObject) }
        on = defaults.bool(forKey: Self.onKey)
        known = Set((defaults.stringArray(forKey: Self.knownKey) ?? []).compactMap(Lesson.init))
        told = (defaults.dictionary(forKey: Self.toldKey) as? [String: String] ?? [:]).reduce(into: [:]) { days, one in
            if let lesson = Lesson(rawValue: one.key), let day = DayKey(one.value) { days[lesson] = day }
        }
        (starts, justCame) = ([], false)
    }

    /// The first visit.
    func begin() {
        justCame = true
        guard !on else { return }
        on = true
        (known, told) = ([], [:])
        let now = (Date.now.timeIntervalSince1970 * 1000).rounded()
        starts = [(mark("Call Mom"), TaskSize.s), (mark("30-minute walk"), .m), (mark("Read 20 pages"), .s)].enumerated()
            .map { Start(words: $1.0, size: $1.1, place: now + Double($0)) }
        save()
    }

    /// What it is time for: the first thing not known yet that can be done now. (What was told yesterday isn't said again.)
    func lesson(on day: DayKey, _ possible: (Lesson) -> Bool) -> Lesson? {
        on ? Lesson.allCases.first { !known.contains($0) && told[$0].map { $0 >= day } != false && possible($0) } : nil
    }

    func tells(_ lesson: Lesson, on day: DayKey) {
        guard on, told[lesson] == nil else { return }
        told[lesson] = day
        save()
    }

    func did(_ lesson: Lesson) {
        guard on, known.insert(lesson).inserted else { return }
        if known.count == Lesson.allCases.count { on = false }
        save()
    }

    /// Taken, or not wanted.
    func leave(_ start: Start) { starts.removeAll { $0.id == start.id } }
    func bring(_ start: Start) { if on { starts = (starts + [start]).sorted { $0.place < $1.place } } }
    /// They write tasks of their own by now.
    func ownWords() { starts = [] }

    func end() {
        on = false
        starts = []
        save()
    }

    private func save() {
        defaults?.set(on, forKey: Self.onKey)
        defaults?.set(known.map(\.rawValue).sorted(), forKey: Self.knownKey)
        defaults?.set(Dictionary(uniqueKeysWithValues: told.map { ($0.rawValue, $1.description) }), forKey: Self.toldKey)
    }
}
