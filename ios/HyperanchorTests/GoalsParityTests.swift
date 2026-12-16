import XCTest
@testable import Hyperanchor

/// The Swift ports of src/lib/sizes.ts, parts.ts, goals.ts and summaries.ts (and what dates.ts and stats.ts gained with
/// them) must agree with the web exactly. Expected values come from running the web code: `node scripts/ios-fixtures.mjs`.
final class GoalsParityTests: XCTestCase {
    /// Two values in a JSON array: `[input, expected]`.
    struct Pair<A: Decodable & Sendable, B: Decodable & Sendable>: Decodable, Sendable {
        let a: A
        let b: B
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            a = try c.decode(A.self)
            b = try c.decode(B.self)
        }
    }

    /// A task's done and parts, as the web writes them.
    struct PartsState: Decodable {
        let done: Bool
        let parts: [TaskPart]?
    }

    /// A change to done and parts, with each field missing, null or set.
    struct Change: Decodable {
        let done: Bool?
        let parts: PatchField<[TaskPart]>
        let partsBase: PatchField<[TaskPart]>

        enum CodingKeys: String, CodingKey { case done, parts, partsBase }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            done = try c.decodeIfPresent(Bool.self, forKey: .done)
            parts = try c.decodeField([TaskPart].self, forKey: .parts)
            partsBase = try c.decodeField([TaskPart].self, forKey: .partsBase)
        }
    }

    struct Fixtures: Decodable {
        struct SizesJSON: Decodable {
            let minutes: [Pair<Double, Int>]
            let names: [Pair<Int, String>]
            let sameTitle: [Pair<String, String>]
        }
        struct PartsJSON: Decodable {
            struct Settle: Decodable { let was: PartsState; let change: Change; let out: Change }
            struct Merge: Decodable { let now: [TaskPart]?; let base: [TaskPart]?; let next: [TaskPart]?; let out: [TaskPart]? }
            struct Apply: Decodable { let task: PartsState; let patch: Change; let out: PartsState }
            struct Offer: Decodable {
                struct Item: Decodable { let done: Bool; let parts: [TaskPart]?; let split: [SplitPart]?; let size: Int? }
                let task: Item
                let offer: [SplitPart]?
            }
            struct Progress: Decodable { let parts: [TaskPart]?; let progress: Double? }
            let settle: [Settle]
            let merge: [Merge]
            let apply: [Apply]
            let offers: [Offer]
            let progress: [Progress]
        }
        struct GoalsJSON: Decodable {
            struct WeekOf: Decodable { let day: String; let weekStart: Int; let week: String }
            struct NeedsPlan: Decodable { let plannedWeek: String?; let week: String; let needs: Bool }
            struct From: Decodable { let weekStart: Int; let today: String; let from: String }
            struct DueJSON: Decodable { let due: String?; let dueKind: DueKind? }
            struct DueStops: Decodable { let today: String; let stops: [DueJSON] }
            struct StopOf: Decodable { let today: String; let due: DueJSON; let stop: Int }
            struct Reached: Decodable { let goals: [Goal]; let ids: [String] }
            struct WeekJSON: Decodable { let start: String; let done: Int }
            struct Progress: Decodable {
                let weekStart: Int, today: String, goal: Goal, steps: [TaskItem], weeks: [WeekJSON]
                let inWeeks: Int, total: Int, done: [String], open: [String]
            }
            struct MarkJSON: Decodable { let day: String; let mark: String; let today: Bool }
            struct Marks: Decodable { let weekStart: Int, today: String, steps: [TaskItem], suggested: [GoalStep], marks: [MarkJSON] }
            struct Offer: Decodable { let today: String, selected: String, rested: [String], steps: [GoalStep], ids: [String] }
            let weekOf: [WeekOf]
            let needsPlan: [NeedsPlan]
            let from: [From]
            let dueStops: [DueStops]
            let stopOf: [StopOf]
            let reached: Reached
            let progress: [Progress]
            let marks: [Marks]
            let offers: [Offer]
        }
        struct MoreDates: Decodable {
            struct ShortRange: Decodable { let start: String, end: String, thisYear: Int, label: String }
            let dayMonth: [Pair<String, String>]
            let yearAfter: [Pair<Int, String>]
            let shortRange: [ShortRange]
        }
        struct SummariesJSON: Decodable {
            struct Unlock: Decodable { let period: SummaryPeriod, done: Int, since: Int?, left: Int }
            struct Bounds: Decodable { let today: String, period: SummaryPeriod, offset: Int, start: String, end: String, days: Int }
            let toUnlock: [Unlock]
            let bounds: [Bounds]
        }
        let sizes: SizesJSON
        let parts: PartsJSON
        let goals: GoalsJSON
        let moreDates: MoreDates
        let summaries: SummariesJSON
    }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: GoalsParityTests.self).url(forResource: "web-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    private func key(_ s: String) -> DayKey { DayKey(s)! }

    // MARK: Sizes

    func testSizes() {
        let f = Self.fixtures.sizes
        XCTAssertFalse(f.minutes.isEmpty)
        for c in f.minutes { XCTAssertEqual(Sizes.size(forMinutes: c.a), c.b, "\(c.a) minutes") }
        for c in f.names { XCTAssertEqual(Sizes.name(c.a), c.b) }
        for c in f.sameTitle { XCTAssertEqual(Sizes.sameTitle(c.a), c.b, "“\(c.a)”") }
    }

    // MARK: Parts

    func testSettlingDoneAndParts() {
        let cases = Self.fixtures.parts.settle
        XCTAssertFalse(cases.isEmpty)
        for (i, c) in cases.enumerated() {
            let got = Parts.settle(wasDone: c.was.done, wasParts: c.was.parts, done: c.change.done, parts: c.change.parts)
            XCTAssertEqual(got.done, c.out.done, "settle #\(i)")
            XCTAssertEqual(got.parts, c.out.parts, "settle #\(i)")
        }
    }

    func testMergingParts() {
        let cases = Self.fixtures.parts.merge
        XCTAssertFalse(cases.isEmpty)
        for (i, c) in cases.enumerated() {
            XCTAssertEqual(Parts.merge(now: c.now, base: c.base, next: c.next), c.out, "merge #\(i)")
        }
    }

    /// A change to done and parts comes to what the server makes of it (src/lib/taskUpdate.ts).
    func testPatchAppliedLikeTheServer() {
        let cases = Self.fixtures.parts.apply
        XCTAssertFalse(cases.isEmpty)
        for (i, c) in cases.enumerated() {
            let task = Self.task(done: c.task.done, parts: c.task.parts)
            let patch = TaskPatch(done: c.patch.done, parts: c.patch.parts, partsBase: c.patch.partsBase)
            let got = patch.applied(to: task)
            XCTAssertEqual(got.done, c.out.done, "apply #\(i)")
            XCTAssertEqual(got.parts, c.out.parts, "apply #\(i)")
        }
    }

    func testOffersAndProgress() {
        for (i, c) in Self.fixtures.parts.offers.enumerated() {
            var task = Self.task(done: c.task.done, parts: c.task.parts, split: c.task.split)
            task.size = c.task.size
            XCTAssertEqual(task.offer, c.offer, "offer #\(i)")
        }
        for (i, c) in Self.fixtures.parts.progress.enumerated() {
            XCTAssertEqual(Self.task(done: false, parts: c.parts).progress, c.progress, "progress #\(i)")
        }
    }

    private static func task(done: Bool, parts: [TaskPart]?, split: [SplitPart]? = nil) -> TaskItem {
        TaskItem(id: "t", date: DayKey(year: 2026, month: 10, day: 22), title: "T", notes: "", done: done,
                 createdAt: "2026-10-22T09:00:00.000Z", updatedAt: "2026-10-22T09:00:00.000Z", parts: parts, split: split)
    }

    // MARK: Goals

    func testWeeksAndPlans() {
        let g = Self.fixtures.goals
        for c in g.weekOf {
            XCTAssertEqual(Goals.week(of: key(c.day), weekStart: c.weekStart), key(c.week), "\(c.day), weeks from \(c.weekStart)")
        }
        for c in g.needsPlan {
            XCTAssertEqual(Goals.needsPlan(c.plannedWeek.map { key($0) }, week: key(c.week)), c.needs, "\(c.plannedWeek ?? "never") → \(c.week)")
        }
        XCTAssertEqual(Set(g.from.map(\.weekStart)), [0, 1])
        defer { DayKey.weekStart = 1 }
        for c in g.from {
            DayKey.weekStart = c.weekStart
            XCTAssertEqual(Goals.from(today: key(c.today)), key(c.from), "\(c.today), weeks from \(c.weekStart)")
        }
    }

    func testByWhen() {
        let g = Self.fixtures.goals
        for c in g.dueStops {
            let stops = Goals.dueStops(today: key(c.today))
            XCTAssertEqual(stops.count, c.stops.count, c.today)
            for (got, want) in zip(stops, c.stops) {
                XCTAssertEqual(got?.date.description, want.due, c.today)
                XCTAssertEqual(got?.kind, want.dueKind, c.today)
            }
        }
        XCTAssertFalse(g.stopOf.isEmpty)
        for c in g.stopOf {
            let due = c.due.due.map { Due(date: key($0), kind: c.due.dueKind ?? .day) }
            XCTAssertEqual(Goals.stop(of: due, today: key(c.today)), c.stop, "\(c.due.due ?? "none") \(c.due.dueKind?.rawValue ?? "") @ \(c.today)")
        }
    }

    func testReachedOrder() {
        let r = Self.fixtures.goals.reached
        XCTAssertEqual(Goals.stableSorted(r.goals, by: Goals.latestReached).map(\.id), r.ids)
    }

    func testGoalProgress() {
        let cases = Self.fixtures.goals.progress
        XCTAssertEqual(Set(cases.map(\.weekStart)), [0, 1])
        defer { DayKey.weekStart = 1 }
        for c in cases {
            DayKey.weekStart = c.weekStart
            let name = "\(c.goal.id) @ \(c.today), weeks from \(c.weekStart)"
            let p = Goals.progress(of: c.goal, steps: c.steps, today: key(c.today))
            XCTAssertEqual(p.weeks.map(\.start.description), c.weeks.map(\.start), name)
            XCTAssertEqual(p.weeks.map(\.done), c.weeks.map(\.done), name)
            XCTAssertEqual(p.inWeeks, c.inWeeks, name)
            XCTAssertEqual(p.total, c.total, name)
            XCTAssertEqual(p.done.map(\.id), c.done, name)
            XCTAssertEqual(p.open.map(\.id), c.open, name)
        }
    }

    func testWeekMarks() {
        let names: [Goals.Mark: String] = [.done: "done", .planned: "plan", .suggested: "sug", .empty: ""]
        defer { DayKey.weekStart = 1 }
        for c in Self.fixtures.goals.marks {
            DayKey.weekStart = c.weekStart
            let name = "\(c.today), weeks from \(c.weekStart)"
            let marks = Goals.weekMarks(steps: c.steps, suggested: c.suggested, today: key(c.today))
            XCTAssertEqual(marks.map(\.day.description), c.marks.map(\.day), name)
            XCTAssertEqual(marks.map { names[$0.mark] ?? "?" }, c.marks.map(\.mark), name)
            XCTAssertEqual(marks.map(\.isToday), c.marks.map(\.today), name)
        }
    }

    func testStepsToOffer() {
        let cases = Self.fixtures.goals.offers
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let got = Goals.stepsToOffer(c.steps, selected: key(c.selected), today: key(c.today), rested: Set(c.rested))
            XCTAssertEqual(got.map(\.id), c.ids, "\(c.selected) @ \(c.today), resting \(c.rested)")
        }
    }

    // MARK: Dates and summaries

    func testDatesAddedForGoals() {
        let d = Self.fixtures.moreDates
        for c in d.dayMonth { XCTAssertEqual(Dates.dayMonth(key(c.a)), c.b) }
        for c in d.yearAfter { XCTAssertEqual(Dates.yearAfter(c.a), c.b) }
        for c in d.shortRange {
            XCTAssertEqual(Dates.shortRange(key(c.start), key(c.end), thisYear: c.thisYear), c.label, "\(c.start) – \(c.end) in \(c.thisYear)")
        }
    }

    func testSummaryPeriods() {
        let s = Self.fixtures.summaries
        for c in s.toUnlock {
            XCTAssertEqual(c.period.toUnlock(done: c.done, since: c.since), c.left, "\(c.period) \(c.done) since \(c.since.map(String.init) ?? "never")")
        }
        XCTAssertTrue(s.bounds.contains { $0.period == .day })
        for c in s.bounds {
            let b = c.period.bounds(offset: c.offset, today: key(c.today))
            XCTAssertEqual(b, Stats.Bounds(start: key(c.start), end: key(c.end), days: c.days), "\(c.period) \(c.offset) @ \(c.today)")
        }
    }
}
