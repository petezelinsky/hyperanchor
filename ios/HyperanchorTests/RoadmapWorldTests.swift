import XCTest
@testable import Hyperanchor

/// The data the Roadmap tests share. The board's own code (Roadmap.dc.html's `M10`, `draw` and `Component`) was run in
/// node on exactly this data, with the app's rules in place of the board's samples (a task's effort is its size, an M when
/// it has none; "effort N" counts only sized tasks; no lateness), and printed the values these tests expect.
enum RoadmapFixture {
    /// Monday, December 7, 2026, and the first day with tasks, Monday, October 5.
    static let today = DayKey(year: 2026, month: 12, day: 7).ordinal
    static let start = DayKey(year: 2026, month: 10, day: 5).ordinal

    static func world() -> RoadmapWorld {
        var tasks: [Int: [TaskItem]] = [:]
        func add(_ n: Int, _ title: String, _ goal: String?, _ size: Int?, done: Bool) {
            tasks[n, default: []].append(TaskItem(id: title, date: DayKey(ordinal: n), title: title, notes: "", done: done, goalId: goal,
                                                  size: size.flatMap(TaskSize.init(rawValue:)), createdAt: "x", updatedAt: "x"))
        }
        for n in start..<today {
            for i in 0..<((n * 7 + 3) % 5) {
                let s = (n + 3 * i) % 7
                add(n, "T\(n)-\(i)", (n + i) % 6 == 0 ? "g1" : (n + i) % 9 == 0 ? "g2" : nil, s == 6 ? nil : s, done: true)
            }
            if n % 5 == 0 { add(n, "L\(n)", nil, n % 3 == 0 ? nil : n % 6, done: false) }
        }
        add(today, "D1", "g2", 2, done: true)
        add(today, "D2", nil, nil, done: true)
        add(today, "O1", nil, 1, done: false)
        add(today, "O2", "g1", 4, done: false)
        add(today, "O3", nil, nil, done: false)
        add(today, "O4", "g2", 3, done: false)
        for n in (today + 1)...(today + 200) where n % 4 == 0 {
            add(n, "P\(n)", n % 8 == 0 ? "g1" : n % 12 == 0 ? "g3" : nil, n % 6, done: false)
        }
        let day = { (y: Int, m: Int, d: Int) in DayKey(year: y, month: m, day: d).ordinal }
        let goals = [
            RoadmapWorld.GoalInfo(id: "g1", title: "Half-marathon in April", notes: "Run 21 km.", due: day(2027, 4, 30), reached: nil, doneBefore: nil),
            RoadmapWorld.GoalInfo(id: "g2", title: "Portfolio site", notes: "", due: day(2027, 2, 28), reached: nil, doneBefore: nil),
            RoadmapWorld.GoalInfo(id: "g3", title: "Speak Polish at the market", notes: "", due: day(2027, 5, 31), reached: nil, doneBefore: nil),
            RoadmapWorld.GoalInfo(id: "g4", title: "Read 12 books this year", notes: "One a month.", due: nil, reached: day(2026, 11, 28), doneBefore: nil),
            RoadmapWorld.GoalInfo(id: "g5", title: "Sleep by 11", notes: "", due: nil, reached: nil, doneBefore: nil),
        ]
        return RoadmapWorld(today: today, start: start, tasks: tasks, goals: goals)
    }

    /// The board's measure in node: 7.5 points a character, whatever the font.
    static func measure(_ s: String, _ font: RoadmapScene.Font) -> Double { Double(s.count) * 7.5 }
}

/// Two lists of numbers, the same to within `accuracy`.
func assertClose(_ a: [Double], _ b: [Double], accuracy: Double = 1e-3, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, message, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, message, file: file, line: line) }
}

final class RoadmapWorldTests: XCTestCase {
    private let W = RoadmapFixture.world()

    func testTheRoadRunsFromTheFirstDayToFourWeeksPastTheLastGoal() {
        XCTAssertEqual(W.T0, 20731)
        XCTAssertEqual(W.NOW, 20794)
        XCTAssertEqual(W.last, 20970)
        XCTAssertEqual(W.END, 20998)
        // 2 done of 6 today: you stand a little before the middle of the day.
        XCTAssertEqual(W.nowT, 20794.394231, accuracy: 1e-6)
        XCTAssertEqual(W.days.count, W.END - W.T0)
    }

    func testTheGoalsAheadAreNearestFirstAndTheReachedOnesLatestFirst() {
        XCTAssertEqual(W.strands.map(\.goal), ["g2", "g1", "g3"])
        XCTAssertEqual(W.strands.map(\.tip), [20878, 20939, 20970])
        XCTAssertEqual(W.strands.map(\.sub), ["Feb 28 · 83 days", "Apr 30 · 144 days", "May 31 · 175 days"])
        XCTAssertEqual(W.reached.map(\.goal), ["g4"])
        XCTAssertEqual(W.reached[0].tip, 20786)
        XCTAssertEqual(W.reached[0].sub, "Reached Nov 28")
    }

    func testTheRulersMonthsReachWellPastBothEnds() {
        XCTAssertEqual(W.months.count, 20)
        XCTAssertEqual(W.months.first?.t, 20635)
        XCTAssertEqual(W.months.first?.name, "July")
        XCTAssertEqual(W.months.first?.y, 2026)
        XCTAssertEqual(W.months.last?.t, 21215)
        XCTAssertEqual(W.months.filter(\.cur).map(\.name), ["December"])
    }

    func testADayKeepsWhatWasDoneFirstAndTodayWhatLeadsToAGoal() {
        let d = W.day(20732)!
        XCTAssertEqual([d.done, d.open, d.left, d.plan, d.effort, d.sized], [2, 0, 0, 0, 6, 6])
        let y = W.day(20793)!
        XCTAssertEqual([y.done, y.effort, y.sized], [4, 12, 10])
        let t = W.day(20794)!
        XCTAssertEqual([t.done, t.open, t.effort, t.sized], [2, 4, 4, 2])
        XCTAssertEqual(t.list.map(\.title), ["D1", "D2", "O2", "O4", "O1", "O3"])
        XCTAssertEqual(t.list.map(\.kind), [.done, .done, .open, .open, .open, .open])
        XCTAssertEqual(W.day(20790)!.list.last?.kind, .left)
        XCTAssertEqual(W.day(20796)!.list.map(\.kind), [.plan])
    }

    func testStretchesInNumbers() {
        let cases: [(Int, Int, [Int])] = [
            (20731, 20795, [128, 4, 12, 0, 270]),
            (20794, 20801, [2, 4, 0, 2, 2]),
            (20788, 20819, [16, 4, 1, 6, 32]),
            (20795, 20825, [0, 0, 0, 8, 0]),
            (20791, 20792, [0, 0, 0, 0, 0]),
        ]
        for (a, b, want) in cases {
            let q = W.stats(a, b)
            XCTAssertEqual([q.done, q.open, q.left, q.plan, q.effort], want, "\(a)…\(b)")
        }
    }

    func testTheNextStepAndAGoalsStepsBothWays() {
        XCTAssertEqual(W.nextStep()?.title, "O2")
        XCTAssertEqual(W.nextStep()?.n, 20794)
        XCTAssertEqual(W.todo("g1", cap: 12).map(\.title),
                       ["O2", "P20800", "P20808", "P20816", "P20824", "P20832", "P20840", "P20848", "P20856", "P20864", "P20872", "P20880"])
        XCTAssertEqual(W.todo("g1").count, 26)
        XCTAssertEqual(W.steps("g1", cap: 40).prefix(4).map(\.title), ["T20793-3", "T20790-0", "T20788-2", "T20784-0"])
        XCTAssertEqual(W.steps("g1").count, 21)
        XCTAssertEqual(W.stepsDone("g1"), 21)
        XCTAssertEqual(W.todo("g2").map(\.title), ["O4"])
        XCTAssertEqual(W.steps("g2").map(\.title), ["D1", "T20780-1", "T20778-3", "T20763-0", "T20762-1", "T20745-0", "T20743-2"])
        XCTAssertEqual(W.todo("g3").count, 9)
        XCTAssertTrue(W.steps("g3").isEmpty)
        XCTAssertTrue(W.todo("g4").isEmpty)
    }

    func testStepsDoneCountWhatTheServerCountedBefore() {
        var goals = W.goals.values.sorted { $0.id < $1.id }
        goals[0].doneBefore = 5
        var tasks: [Int: [TaskItem]] = [:]
        for d in W.days { tasks[d.n] = d.list.map { TaskItem(id: $0.id, date: DayKey(ordinal: $0.n), title: $0.title, notes: "", done: $0.kind == .done,
                                                             goalId: $0.goal, size: $0.size, createdAt: "x", updatedAt: "x") } }
        // Steps before Nov 23 are the server's 5; since then, 5 more were done.
        let w = RoadmapWorld(today: W.NOW, start: W.T0, tasks: tasks, goals: goals, stepsFrom: 20780)
        XCTAssertEqual(w.steps("g1").count { $0.n >= 20780 }, 5)
        XCTAssertEqual(w.stepsDone("g1"), 10)
    }

    func testTheRoadsWidthSpreadsEachDaysEffort() {
        let cases: [(Int, [Double])] = [
            (-6, [9.251754, 1.256571, 2.410793, 9.765844, 5.639752]),
            (2, [6.635774, 3.330142, 4.848573, 7.424554, 7.105781]),
            (5, [6.048711, 3.821995, 5.382696, 6.75871, 6.978967]),
            (19, [5.087356, 4.287031, 5.06613, 5.265175, 5.380657]),
            (38, [4.902356, 4.77143, 4.800912, 4.909952, 4.912595]),
        ]
        for (key, want) in cases {
            let s = W.spread(exp(Double(key) / 12))
            let got = [s.ref, s.e[0], s.e[10], s.e[W.NOW - 1 - W.T0], s.e[W.NOW - W.T0]]
            assertClose(got, want, accuracy: 1e-5, "key \(key)")
        }
        XCTAssertEqual(RoadmapWorld.spreadKey(0.6), -6)
        XCTAssertEqual(RoadmapWorld.spreadKey(1.5), 5)
    }

    func testTodayGrowsTallerCloseUp() {
        let cases: [(Double, Double)] = [(50, 0), (70, 0.0336), (80, 0.767291), (100, 0.747273), (230, 0)]
        for (z, want) in cases { XCTAssertEqual(W.warp(z), want, accuracy: 1e-6, "z \(z)") }
        let e = W.warp(100), now = Double(W.NOW)
        XCTAssertEqual(W.stretch(now + 0.5, e), 20794.873636, accuracy: 1e-6)
        XCTAssertEqual(W.stretch(now + 3, e), 20797.747273, accuracy: 1e-6)
        XCTAssertEqual(W.unstretch(now + 0.9, e), 20794.515088, accuracy: 1e-6)
        XCTAssertEqual(W.unstretch(now + 5, e), 20798.252727, accuracy: 1e-6)
        XCTAssertEqual(W.unstretch(W.stretch(now + 0.4, e), e), now + 0.4, accuracy: 1e-9)
    }

    func testFromTheStoresTheRoadStartsAtTheFirstDayAndLeavesOutGoalsWithoutADate() {
        let today = DayKey(year: 2026, month: 12, day: 7)
        let t = { (d: Int, title: String, done: Bool) in
            TaskItem(id: title, date: today.adding(days: d), title: title, notes: "", done: done, createdAt: "2026-01-01T00:00:00.000Z", updatedAt: "x")
        }
        let goals = [Goal(id: "a", title: "Run", due: today.adding(days: 30), createdAt: "2026-11-01T10:00:00.000Z"),
                     Goal(id: "b", title: "No rush", createdAt: "2026-11-01T10:00:00.000Z"),
                     Goal(id: "c", title: "Late", due: today.adding(days: -3), createdAt: "2026-11-01T10:00:00.000Z")]
        let w = RoadmapWorld(.init(today: today, tasks: [t(-20, "x", true), t(-400, "old", true), t(2, "y", false)], goals: goals))
        XCTAssertEqual(w.T0, today.adding(days: -36).ordinal, "the goal written down on Nov 1 starts the road")
        XCTAssertFalse(w.truncated)
        XCTAssertEqual(w.strands.map(\.goal), ["a"])
        XCTAssertEqual(w.day(today.adding(days: -20).ordinal)?.done, 1)
        // A year of tasks right back to the horizon: there is more behind it.
        let full = RoadmapWorld(.init(today: today, tasks: [t(-364, "x", true)], goals: []))
        XCTAssertTrue(full.truncated)
        // Nothing at all: the road starts today and runs on two months.
        let empty = RoadmapWorld(.init(today: today, tasks: [], goals: []))
        XCTAssertEqual(empty.T0, today.ordinal)
        XCTAssertEqual(empty.last, today.ordinal + 60)
        XCTAssertNil(empty.nextStep())
    }
}
