import XCTest
@testable import Hyperanchor

// The expected values in the Roadmap tests come from the web's own Roadmap (src/components/roadmap/world.ts, draw.ts,
// engine.ts, words.ts) run in node on exactly the data RoadmapFixture builds.

/// The data the Roadmap tests share, the same as the web harness's: ten weeks of done tasks and two hundred days of
/// planned ones around Monday, December 7, 2026, with six goals (one reached, one overdue, one with no date); a road
/// crowded with eight goals; a road whose next step is one the AI suggested; and the road with no goals at all.
enum RoadmapFixture {
    static let today = DayKey(year: 2026, month: 12, day: 7)
    static let TODAY = today.ordinal
    /// The day the person joined, Monday, October 5.
    static let JOINED = DayKey(year: 2026, month: 10, day: 5).ordinal

    static let A = RoadmapWorld(.init(today: today, tasks: tasksA(), goals: goalsA()))
    static let MANY = RoadmapWorld(.init(today: today, tasks: tasksMany(), goals: goalsMany()))
    static let STEPS = RoadmapWorld(.init(today: today, tasks: stepsOnly().tasks, goals: stepsOnly().goals, steps: stepsOnly().steps))
    static let NONE = RoadmapWorld(.init(today: today, tasks: tasksA(), goals: []))

    /// The web's measure in node: 7.5 points a character, whatever the font.
    static func measure(_ s: String, _ font: RoadmapScene.Font) -> Double { Double(s.count) * 7.5 }

    private struct T {
        var id: String, n: Int, done: Bool, goal: String?, size: Int?
        var position: Double? = nil
    }

    /// The tasks, each written down at 08:00, 08:01, … on its day, in the order given.
    private static func make(_ list: [T]) -> [TaskItem] {
        var seen: [Int: Int] = [:]
        return list.map { t in
            let i = seen[t.n, default: 0]
            seen[t.n] = i + 1
            let created = DayKey(ordinal: t.n).description + "T08:" + (i < 10 ? "0\(i)" : "\(i)") + ":00.000Z"
            return TaskItem(id: t.id, date: DayKey(ordinal: t.n), title: t.id, notes: "", done: t.done, position: t.position, goalId: t.goal,
                            size: t.size.flatMap(TaskSize.init(rawValue:)), sizeBy: t.size == nil ? nil : .me, createdAt: created, updatedAt: created)
        }
    }

    /// 08:i:sec on day n, in milliseconds since 1970.
    private static func at(_ n: Int, _ i: Int, _ sec: Int = 0) -> Double { Double(((n * 24 + 8) * 60 + i) * 60 + sec) * 1000 }

    static func tasksA() -> [TaskItem] {
        var list: [T] = []
        for n in JOINED..<TODAY {
            let c = (n * 7 + 3) % 5
            for i in 0..<c {
                let s = (n + 3 * i) % 7
                list.append(T(id: "T\(n)-\(i)", n: n, done: true, goal: (n + i) % 6 == 0 ? "g1" : (n + i) % 9 == 0 ? "g2" : nil, size: s == 6 ? nil : s))
            }
            // left open; on a day with others it was moved to the top
            if n % 5 == 0 { list.append(T(id: "L\(n)", n: n, done: false, goal: nil, size: n % 3 == 0 ? nil : n % 6, position: c > 0 ? at(n, 0) - 1000 : nil)) }
        }
        list.append(T(id: "D1", n: TODAY, done: true, goal: "g2", size: 2))
        list.append(T(id: "D2", n: TODAY, done: true, goal: nil, size: nil))
        list.append(T(id: "O1", n: TODAY, done: false, goal: nil, size: 1))
        list.append(T(id: "O2", n: TODAY, done: false, goal: "g1", size: 4))
        list.append(T(id: "O3", n: TODAY, done: false, goal: nil, size: nil))
        // moved up, right after D1
        list.append(T(id: "O4", n: TODAY, done: false, goal: "g2", size: 3, position: at(TODAY, 0, 30)))
        for n in (TODAY + 1)...(TODAY + 200) where n % 4 == 0 {
            list.append(T(id: "P\(n)", n: n, done: false, goal: n % 8 == 0 ? "g1" : n % 12 == 0 ? "g3" : nil, size: n % 6))
        }
        // a task of a goal that is gone counts for no goal
        list.append(T(id: "X1", n: TODAY + 3, done: false, goal: "gone", size: 0))
        return make(list)
    }

    private static func goal(_ id: String, _ title: String, _ made: String, notes: String = "", due: String? = nil, kind: DueKind? = nil,
                             ai: Bool = false, reached: String? = nil) -> Goal {
        Goal(id: id, title: title, notes: notes, due: due.flatMap { DayKey($0) }, dueKind: kind, ai: ai, reachedAt: reached, createdAt: made,
             updatedAt: made, doneBefore: nil)
    }

    static func goalsA() -> [Goal] {
        [
            goal("g1", "Half-marathon in April", "2026-10-05T10:00:00.000Z", notes: "Run 21 km.\n", due: "2027-04-30", kind: .day),
            goal("g2", "Portfolio site", "2026-10-05T10:01:00.000Z", due: "2027-02-28", kind: .day),
            goal("g4", "Read 12 books this year", "2026-10-05T10:02:00.000Z", notes: "One a month.", due: "2026-12-31", kind: .year,
                 reached: "2026-11-28T12:00:00.000Z"),
            goal("g3", "Speak Polish at the market", "2026-10-06T10:00:00.000Z", due: "2027-05-31", kind: .month),
            goal("g5", "Sleep by 11", "2026-10-07T10:00:00.000Z"),
            goal("g6", "Tax return", "2026-10-08T10:00:00.000Z", due: "2026-12-01", kind: .day),
        ]
    }

    /// Eight goals ahead, some close together in time, for a crowded road.
    static func goalsMany() -> [Goal] {
        let dues = ["2026-12-20", "2026-12-24", "2027-01-10", "2027-01-12", "2027-02-01", "2027-03-15", nil, nil]
        let names = ["Finish the quarterly report for the board", "Call grandma", "Ship the app", "Book the flights to Lisbon",
                     "Learn the first ten chords", "Paint the kitchen", "Read more", "Stretch every morning"]
        return dues.indices.map { i in
            goal("m\(i + 1)", names[i], "2026-11-0\(i + 1)T10:00:00.000Z", due: dues[i], kind: dues[i] == nil ? nil : .day)
        }
    }

    static func tasksMany() -> [TaskItem] {
        var list: [T] = []
        for n in (TODAY - 30)..<TODAY {
            for i in 0..<(n % 3 + 1) { list.append(T(id: "H\(n)-\(i)", n: n, done: true, goal: "m\((n + i) % 8 + 1)", size: (n + i) % 6)) }
        }
        list.append(T(id: "Q1", n: TODAY, done: false, goal: nil, size: 2))
        list.append(T(id: "Q2", n: TODAY + 2, done: false, goal: "m3", size: 3))
        return make(list)
    }

    /// No task leads to a goal: the next step is a step the AI suggested.
    static func stepsOnly() -> (tasks: [TaskItem], goals: [Goal], steps: [GoalStep]) {
        let tasks = make([T(id: "A1", n: TODAY, done: true, goal: nil, size: 1)])
        let goals = [
            goal("s1", "Run a 10k", "2026-11-01T10:00:00.000Z", due: "2027-03-01", kind: .day, ai: true),
            goal("s2", "Old goal", "2026-01-01T10:00:00.000Z", reached: "2025-06-15T12:00:00.000Z"),
        ]
        let day = { (d: Int) in DayKey(ordinal: TODAY + d) }
        let steps = [
            GoalStep(id: "st1", goalId: "s1", title: "Run 3 km easy", day: day(2), minutes: 25, state: .new),
            GoalStep(id: "st2", goalId: "s1", title: "Buy shoes", day: day(1), minutes: 40, state: .new),
            GoalStep(id: "st3", goalId: "s1", title: "Stretch", day: day(-1), minutes: 10, state: .new),
            GoalStep(id: "st4", goalId: "s1", title: "Rest", day: day(0), minutes: 5, state: .dismissed),
        ]
        return (tasks, goals, steps)
    }

    /// Two lists of numbers, the same to within `accuracy`.
    static func assertClose(_ a: [Double], _ b: [Double], accuracy: Double = 1e-3, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, "count " + message, file: file, line: line)
        for (i, (x, y)) in zip(a, b).enumerated() { XCTAssertEqual(x, y, accuracy: accuracy, "[\(i)] " + message, file: file, line: line) }
    }
}

final class RoadmapWorldTests: XCTestCase {
    private let A = RoadmapFixture.A

    override func setUp() {
        super.setUp()
        DayKey.weekStart = 1
    }

    private enum Next { case task(String, n: Int, goal: String), step(String, n: Int) }

    /// The road's ends, where you stand, the goals ahead and behind, the next step, and how much room today takes.
    private func road(_ W: RoadmapWorld, ends: [Int], nowT: Double, goals: [String], tips: [Double], due: [Int?], subs: [String], late: [Bool],
                      reached: [String], next: Next?, dest: String?, warp: [Double], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual([W.T0, W.NOW, W.last, W.END], ends, "ends", file: file, line: line)
        XCTAssertEqual(W.days.count, W.END - W.T0, file: file, line: line)
        XCTAssertEqual(W.nowT, nowT, accuracy: 1e-4, "nowT", file: file, line: line)
        XCTAssertEqual(W.strands.map(\.goal), goals, "goals", file: file, line: line)
        RoadmapFixture.assertClose(W.strands.map(\.tip), tips, accuracy: 1e-4, "tips", file: file, line: line)
        XCTAssertEqual(W.strands.map(\.due), due, "due", file: file, line: line)
        XCTAssertEqual(W.strands.map(\.sub), subs, "subs", file: file, line: line)
        XCTAssertEqual(W.strands.map(\.late), late, "late", file: file, line: line)
        XCTAssertEqual(W.reached.count, reached.count, "reached", file: file, line: line)
        for (r, want) in zip(W.reached, reached) {
            let parts = want.split(separator: " ", maxSplits: 2).map(String.init)
            XCTAssertEqual(r.goal, parts[0], file: file, line: line)
            XCTAssertEqual(r.tip, Double(parts[1])!, accuracy: 1e-4, file: file, line: line)
            XCTAssertEqual(r.sub, parts[2], file: file, line: line)
        }
        switch (W.next, next) {
        case (.task(let t)?, .task(let id, let n, let goal)?):
            XCTAssertEqual([t.id, t.goal ?? ""], [id, goal], file: file, line: line)
            XCTAssertEqual(t.n, n, file: file, line: line)
        case (.step(let s, let at)?, .step(let id, let n)?):
            XCTAssertEqual(s.id, id, file: file, line: line)
            XCTAssertEqual(at, n, file: file, line: line)
        case (nil, nil): break
        default: XCTFail("next: \(String(describing: W.next))", file: file, line: line)
        }
        XCTAssertEqual(W.dest?.goal, dest, "dest", file: file, line: line)
        RoadmapFixture.assertClose([1, 26, 70, 80, 90, 144, 230].map { W.warp($0) }, warp, accuracy: 1e-4, "warp", file: file, line: line)
    }

    func testTheRoadWithSixGoals() {
        road(RoadmapFixture.A, ends: [20732, 20794, 20984, 21012], nowT: 20794.3942,
             goals: ["g6", "g2", "g1", "g3", "g5"],
             tips: [20796.3942, 20878, 20939, 20970, 20984],
             due: [20788, 20877, 20938, 20969, nil],
             subs: ["Dec 1 · Overdue", "Feb 28, 2027 · 83 days", "Apr 30, 2027 · 144 days", "~ May · 175 days", "No rush"],
             late: [true, false, false, false, false],
             reached: ["g4 20786 Reached Nov 28"],
             next: .task("O4", n: 20794, goal: "g2"), dest: "g2",
             warp: [0, 0, 0.0336, 0.7673, 0.9414, 0.2134, 0])
    }

    func testACrowdedRoad() {
        road(RoadmapFixture.MANY, ends: [20764, 20794, 20921, 20949], nowT: 20794.3878,
             goals: ["m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8"],
             tips: [20808, 20812, 20829, 20831, 20851, 20893, 20907, 20921],
             due: [20807, 20811, 20828, 20830, 20850, 20892, nil, nil],
             subs: [
                 "Dec 20 · 13 days", "Dec 24 · 17 days", "Jan 10, 2027 · 34 days", "Jan 12, 2027 · 36 days", "Feb 1, 2027 · 56 days",
                 "Mar 15, 2027 · 98 days", "No rush", "No rush",
             ],
             late: [false, false, false, false, false, false, false, false],
             reached: [],
             next: .task("Q2", n: 20796, goal: "m3"), dest: "m1",
             warp: [0, 0, 0.0079, 0.0788, 0, 0, 0])
    }

    func testARoadWhoseNextStepTheAISuggested() {
        road(RoadmapFixture.STEPS, ends: [20254, 20794, 20879, 20907], nowT: 20794.6122,
             goals: ["s1"],
             tips: [20879],
             due: [20878],
             subs: ["Mar 1, 2027 · 84 days"],
             late: [false],
             reached: ["s2 20255 Reached Jun 15, 2025"],
             next: .step("st2", n: 20795), dest: "s1",
             warp: [0, 0, 0.0079, 0.0788, 0, 0, 0])
    }

    func testARoadWithNoGoals() {
        road(RoadmapFixture.NONE, ends: [20732, 20794, 20854, 20882], nowT: 20794.3942,
             goals: [],
             tips: [],
             due: [],
             subs: [],
             late: [],
             reached: [],
             next: nil, dest: nil,
             warp: [0, 0, 0.0336, 0.7673, 0.9414, 0.2134, 0])
    }

    private func day(_ n: Int, _ counts: [Int], _ list: [String], file: StaticString = #filePath, line: UInt = #line) {
        let d = A.day(n)
        XCTAssertEqual([d.done, d.open, d.left, d.plan, d.E], counts, "day \(n)", file: file, line: line)
        let kind: (RoadmapWorld.Item.Kind) -> String = { k in
            switch k {
            case .done: "done"
            case .open: "open"
            case .left: "left"
            case .plan: "plan"
            }
        }
        XCTAssertEqual(d.list.map { "\($0.id):\(kind($0.kind)):\($0.goal ?? "-"):\($0.size.map { String($0.rawValue) } ?? "-"):\($0.e)" }, list,
                       "day \(n)", file: file, line: line)
    }

    /// A day's tasks in the person's own order (moved ones where they were moved to), each with what became of it, its
    /// goal (none for a goal that is gone) and its effort (an unsized task counts as S).
    func testDays() {
        day(20732, [2, 0, 0, 0, 6], ["T20732-0:done:-:5:5", "T20732-1:done:-:1:1"])
        day(20733, [4, 0, 0, 0, 9], ["T20733-0:done:-:-:1", "T20733-1:done:-:2:2", "T20733-2:done:-:5:5", "T20733-3:done:g1:1:1"])
        day(20790, [3, 0, 1, 0, 4], ["L20790:left:-:-:1", "T20790-0:done:g1:0:0", "T20790-1:done:-:3:3", "T20790-2:done:-:-:1"])
        day(20793, [4, 0, 0, 0, 11], ["T20793-0:done:-:3:3", "T20793-1:done:-:-:1", "T20793-2:done:-:2:2", "T20793-3:done:g1:5:5"])
        day(20794, [2, 4, 0, 0, 3], ["D1:done:g2:2:2", "O4:open:g2:3:3", "D2:done:-:-:1", "O1:open:-:1:1", "O2:open:g1:4:4", "O3:open:-:-:1"])
        day(20797, [0, 0, 0, 1, 0], ["X1:plan:-:0:0"])
        day(20798, [0, 0, 0, 0, 0], [])
    }

    func testStretchesInNumbers() {
        func stats(_ a: Int, _ b: Int) -> [Int] {
            let s = A.stats(a, b)
            return [s.done, s.open, s.left, s.plan, s.eff]
        }
        XCTAssertEqual(stats(20732, 20795), [128, 4, 12, 0, 290])
        XCTAssertEqual(stats(20794, 20801), [2, 4, 0, 3, 3])
        XCTAssertEqual(stats(20788, 20819), [16, 4, 1, 7, 36])
        XCTAssertEqual(stats(20795, 20825), [0, 0, 0, 9, 0])
        XCTAssertEqual(stats(20791, 20792), [0, 0, 0, 0, 0])
        XCTAssertEqual(stats(20682, 20722), [0, 0, 0, 0, 0])
    }

    private func goal(_ id: String, count: [Int], todo: [String], steps: [String], file: StaticString = #filePath, line: UInt = #line) {
        let c = A.count(id)
        XCTAssertEqual([c.done, c.todo], count, id, file: file, line: line)
        XCTAssertEqual(A.todo(id, cap: 60).map(\.id), todo, id, file: file, line: line)
        XCTAssertEqual(A.steps(id, cap: 40).map(\.id), steps, id, file: file, line: line)
    }

    /// A goal's steps: what is still to do, nearest first, and what got done, latest first.
    func testAGoalsSteps() {
        goal("g1", count: [21, 26],
             todo: [
                 "O2", "P20800", "P20808", "P20816", "P20824", "P20832", "P20840", "P20848", "P20856", "P20864", "P20872", "P20880",
                 "P20888", "P20896", "P20904", "P20912", "P20920", "P20928", "P20936", "P20944", "P20952", "P20960", "P20968", "P20976",
                 "P20984", "P20992",
             ],
             steps: [
                 "T20793-3", "T20790-0", "T20788-2", "T20784-0", "T20783-1", "T20778-0", "T20777-1", "T20772-0", "T20770-2", "T20765-1",
                 "T20763-3", "T20760-0", "T20758-2", "T20754-0", "T20753-1", "T20748-0", "T20747-1", "T20742-0", "T20740-2", "T20735-1",
                 "T20733-3",
             ])
        goal("g2", count: [7, 1],
             todo: ["O4"],
             steps: ["D1", "T20780-1", "T20778-3", "T20763-0", "T20762-1", "T20745-0", "T20743-2"])
        goal("g3", count: [0, 9],
             todo: ["P20796", "P20820", "P20844", "P20868", "P20892", "P20916", "P20940", "P20964", "P20988"],
             steps: [])
        goal("g4", count: [0, 0],
             todo: [],
             steps: [])
        goal("g5", count: [0, 0],
             todo: [],
             steps: [])
        goal("g6", count: [0, 0],
             todo: [],
             steps: [])
        XCTAssertEqual(A.steps("g1", cap: 3).map(\.id), ["T20793-3", "T20790-0", "T20788-2"])
        XCTAssertEqual(A.todo("g1", cap: 2).map(\.id), ["O2", "P20800"])
    }

    private func spread(_ key: Int, ref: Double, e: [Double], count: Int, file: StaticString = #filePath, line: UInt = #line) {
        let s = A.spread(exp(Double(key) / 12))
        XCTAssertEqual(RoadmapWorld.spreadKey(exp(Double(key) / 12)), key, file: file, line: line)
        XCTAssertEqual(s.ref, ref, accuracy: 1e-3, "ref \(key)", file: file, line: line)
        XCTAssertEqual(s.e.count, count, file: file, line: line)
        RoadmapFixture.assertClose([0, 1, 2, 30, 31, 61, 62].map { s.e[$0] }, e, accuracy: 1e-3, "e \(key)", file: file, line: line)
    }

    /// The road's width behind you: each day's effort spread over its neighbours, as far as the zoom calls for, and the
    /// effort that fills the road (a hard stretch of this person's own weeks).
    func testTheEffortSpreadAlongTheRoad() {
        spread(-6, ref: 8.9379, e: [6.5903, 6.958, 2.3793, 3.3546, 6.1154, 8.9379, 4.6432], count: 63)
        spread(5, ref: 6.0011, e: [5.8178, 5.0175, 4.0324, 4.2827, 4.3011, 6.1419, 6.2125], count: 63)
        spread(22, ref: 4.7268, e: [4.7187, 4.7151, 4.7206, 4.639, 4.6048, 4.6535, 4.7114], count: 63)
        spread(38, ref: 4.6259, e: [4.6312, 4.6294, 4.6276, 4.5862, 4.5852, 4.5781, 4.5788], count: 63)
    }
}
