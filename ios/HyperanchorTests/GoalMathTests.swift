import XCTest
@testable import Hyperanchor

/// Goals counted and put in words as on the web (src/lib/goals.ts, src/components/goals/words.ts). Every expectation
/// here is what the web's own code returns for the same input.
final class GoalMathTests: XCTestCase {
    private func day(_ s: String) -> DayKey { DayKey(s)! }

    private func task(_ id: String, _ date: String, done: Bool, created: String? = nil, updated: String? = nil) -> TaskItem {
        let createdAt = created ?? "\(date)T09:00:00.000Z"
        return TaskItem(id: id, date: day(date), title: id, notes: "", done: done, goalId: "g", createdAt: createdAt, updatedAt: updated ?? createdAt)
    }

    private func goal(created: String, doneBefore: Int? = 0, due: String? = nil, kind: DueKind? = nil) -> Goal {
        Goal(id: "g", title: "Goal", due: due.map(day), dueKind: kind, createdAt: created, doneBefore: doneBefore)
    }

    private func weeks(_ p: GoalMath.Progress) -> String {
        p.weeks.map { "\($0.start):\($0.done)" }.joined(separator: " ")
    }

    override func tearDown() {
        DayKey.weekStart = 1
        super.tearDown()
    }

    // MARK: By when

    func testTheSliderStopsAtMonthsAheadAndNextYear() {
        let stops = GoalMath.dueStops(today: day("2026-12-07"))
        XCTAssertEqual(stops.map { $0.due.map(\.description) ?? "-" }, ["-", "2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-06-30", "2027-12-31"])
        XCTAssertEqual(stops.map(\.kind), [nil, .month, .month, .month, .month, .month, .year])
        // Mid-January: months from February on; "next year" is the year after this one.
        XCTAssertEqual(GoalMath.dueStops(today: day("2027-01-15")).compactMap(\.due).map(\.description),
                       ["2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31", "2027-07-31", "2028-12-31"])
        // A leap February ends on the 29th.
        XCTAssertEqual(GoalMath.dueStops(today: day("2027-12-10"))[2].due, day("2028-02-29"))
    }

    func testTheSliderStandsOnTheStopAtOrAfterADeadline() {
        let today = day("2026-12-07")
        func stop(_ due: String?, _ kind: DueKind?) -> Int { GoalMath.stopOf(GoalMath.Due(due.map(day), kind), today: today) }
        XCTAssertEqual(stop(nil, nil), 0)
        XCTAssertEqual(stop("2027-03-31", .month), 3)
        // A day from the calendar: the first stop on or after it, the same day included.
        XCTAssertEqual(stop("2027-02-10", .day), 2)
        XCTAssertEqual(stop("2027-02-28", .day), 2)
        // Further than every stop, or a year: the last one.
        XCTAssertEqual(stop("2029-05-01", .day), 6)
        XCTAssertEqual(stop("2028-12-31", .year), 6)
        // A month already behind: the first month.
        XCTAssertEqual(stop("2026-11-30", .month), 1)
        // Five months ahead sits between the stops of four and six.
        XCTAssertEqual(stop("2027-05-31", .month), 5)
    }

    func testADeadlineWithoutADayHasNoKind() {
        XCTAssertNil(GoalMath.Due(nil, .month).kind)
        XCTAssertEqual(GoalMath.Due.noRush.patch, .noRush)
        XCTAssertEqual(GoalMath.Due(day("2027-04-30"), .month).patch, .on(day("2027-04-30"), .month))
        XCTAssertEqual(GoalMath.Due(of: goal(created: "2026-10-01T12:00:00.000Z", due: "2027-01-14", kind: .day)), GoalMath.Due(day("2027-01-14"), .day))
    }

    func testAGoalWithoutADeadlineCountsTheDaysOfItsLife() {
        let g = goal(created: "2026-10-01T12:00:00.000Z")
        XCTAssertEqual(GoalMath.dayOf(g, today: day("2026-10-01")), 1)
        XCTAssertEqual(GoalMath.dayOf(g, today: day("2026-12-07")), 68)
        XCTAssertEqual(GoalMath.daysLeft(goal(created: "2026-10-01T12:00:00.000Z", due: "2026-12-31", kind: .month), today: day("2026-12-07")), 24)
    }

    // MARK: Progress

    func testProgressCountsTwelveWeeksAndTheStepsBefore() {
        let today = day("2026-12-07")
        let steps = [
            task("t1", "2026-09-15", done: true),
            task("t2", "2026-09-24", done: true),
            task("t3", "2026-10-05", done: true, created: "2026-10-05T09:00:00.000Z", updated: "2026-10-05T10:00:00.000Z"),
            task("t4", "2026-10-05", done: true, created: "2026-10-05T08:00:00.000Z", updated: "2026-10-05T18:00:00.000Z"),
            task("t5", "2026-11-30", done: true),
            task("t6", "2026-12-09", done: true),
            task("t7", "2026-12-10", done: false, created: "2026-12-01T09:00:00.000Z"),
            task("t8", "2026-12-03", done: false, created: "2026-11-30T09:00:00.000Z"),
            task("t9", "2026-12-10", done: false, created: "2026-11-29T09:00:00.000Z"),
            task("t10", "2026-12-20", done: true),
        ]
        let p = GoalMath.goalProgress(goal(created: "2026-10-01T12:00:00.000Z", doneBefore: 4), steps: steps, today: today)
        XCTAssertEqual(weeks(p), "2026-09-21:1 2026-09-28:0 2026-10-05:2 2026-10-12:0 2026-10-19:0 2026-10-26:0 2026-11-02:0 2026-11-09:0 2026-11-16:0 2026-11-23:0 2026-11-30:1 2026-12-07:2")
        XCTAssertEqual(p.inWeeks, 6)
        XCTAssertEqual(p.total, 10)
        // Newest first; on one day, the one ticked last leads. A step ticked ahead of its day counts this week.
        XCTAssertEqual(p.done.map(\.id), ["t10", "t6", "t5", "t4", "t3", "t2"])
        // Soonest first; on one day, the one written first leads.
        XCTAssertEqual(p.open.map(\.id), ["t8", "t9", "t7"])
    }

    func testAGoalWrittenDownThisWeekHasOneWeek() {
        let p = GoalMath.goalProgress(goal(created: "2026-12-08T12:00:00.000Z", doneBefore: 2), steps: [], today: day("2026-12-09"))
        XCTAssertEqual(weeks(p), "2026-12-07:0")
        XCTAssertEqual(p.inWeeks, 0)
        XCTAssertEqual(p.total, 2)
        XCTAssertEqual(weeks(.none(today: day("2026-12-09"))), "2026-12-07:0")
    }

    func testAnOldGoalLooksTwelveWeeksBack() {
        let steps = [task("c1", "2026-12-01", done: true), task("c2", "2026-09-21", done: true), task("c3", "2026-09-20", done: true)]
        let p = GoalMath.goalProgress(goal(created: "2026-01-10T12:00:00.000Z", doneBefore: nil), steps: steps, today: day("2026-12-07"))
        XCTAssertEqual(weeks(p), "2026-09-21:1 2026-09-28:0 2026-10-05:0 2026-10-12:0 2026-10-19:0 2026-10-26:0 2026-11-02:0 2026-11-09:0 2026-11-16:0 2026-11-23:0 2026-11-30:1 2026-12-07:0")
        XCTAssertEqual(p.inWeeks, 2)
        XCTAssertEqual(p.total, 2)
        XCTAssertEqual(p.done.map(\.id), ["c1", "c2"])
    }

    func testWeeksFromSunday() {
        DayKey.weekStart = 0
        let today = day("2026-12-09")
        XCTAssertEqual(GoalMath.from(today: today), day("2026-09-20"))
        let steps = [task("d1", "2026-11-29", done: true), task("d2", "2026-12-05", done: true), task("d3", "2026-12-06", done: true), task("d4", "2026-12-12", done: false)]
        let p = GoalMath.goalProgress(goal(created: "2026-11-18T12:00:00.000Z"), steps: steps, today: today)
        XCTAssertEqual(weeks(p), "2026-11-15:0 2026-11-22:0 2026-11-29:2 2026-12-06:1")
        XCTAssertEqual(p.inWeeks, 3)
        XCTAssertEqual(p.done.map(\.id), ["d3", "d2", "d1"])
        XCTAssertEqual(p.open.map(\.id), ["d4"])

        let suggested = [GoalStep(id: "s", goalId: "g", title: "Run", day: day("2026-12-08"), minutes: 30, state: .new),
                         GoalStep(id: "s2", goalId: "g", title: "Run", day: day("2026-12-12"), minutes: 30, state: .new)]
        let marks = GoalMath.weekMarks([steps[1], steps[2], steps[3]], suggested: suggested, today: today)
        XCTAssertEqual(marks.map(\.day.description), ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12"])
        XCTAssertEqual(marks.map(\.mark), [.done, .none, .suggested, .none, .none, .none, .plan])
        XCTAssertEqual(marks.map(\.today), [false, false, false, true, false, false, false])
        XCTAssertEqual(GoalWords.weekName(day("2026-12-06"), today: today), "This week")
        XCTAssertEqual(GoalWords.weekName(day("2026-11-29"), today: today), "Last week")
        XCTAssertEqual(GoalWords.weekName(day("2026-11-22"), today: today), "Nov 22 – 28")
    }

    func testADayShowsDoneBeforePlannedBeforeSuggested() {
        let today = day("2026-12-10")
        let steps = [task("m1", "2026-12-07", done: true), task("m2", "2026-12-07", done: false), task("m3", "2026-12-09", done: false),
                     task("m4", "2026-12-13", done: true), task("m5", "2026-12-14", done: false)]
        let suggested = [GoalStep(id: "s1", goalId: "g", title: "Run", day: day("2026-12-09"), minutes: 30, state: .new),
                         GoalStep(id: "s2", goalId: "g", title: "Run", day: day("2026-12-11"), minutes: 30, state: .new)]
        let marks = GoalMath.weekMarks(steps, suggested: suggested, today: today)
        XCTAssertEqual(marks.map(\.mark), [.done, .none, .plan, .none, .suggested, .none, .done])
        XCTAssertEqual(marks.firstIndex(where: \.today), 3)
    }

    // MARK: Words

    func testDeadlinesInWords() {
        let today = day("2026-12-07")
        func words(_ due: String?, _ kind: DueKind?) -> String {
            let d = GoalMath.Due(due.map(day), kind)
            return "\(GoalWords.dueShort(d, today: today)) | \(GoalWords.dueLong(d, today: today))"
        }
        XCTAssertEqual(words(nil, nil), "No rush | No rush")
        XCTAssertEqual(words("2027-01-31", .month), "~ Jan | Around January")
        XCTAssertEqual(words("2026-12-31", .month), "~ Dec | Around December")
        XCTAssertEqual(words("2028-03-31", .month), "~ Mar 2028 | Around March 2028")
        XCTAssertEqual(words("2027-12-31", .year), "~ 2027 | Sometime next year")
        XCTAssertEqual(words("2026-12-31", .year), "~ 2026 | Sometime this year")
        XCTAssertEqual(words("2029-12-31", .year), "~ 2029 | Sometime in 2029")
        XCTAssertEqual(words("2027-01-14", .day), "Jan 14, 2027 | By January 14, 2027")
        XCTAssertEqual(words("2026-12-24", .day), "Dec 24 | By December 24")
    }

    func testDaysAndWeeksInWords() {
        let today = day("2026-12-07")
        XCTAssertEqual(GoalWords.reachedOn("2026-11-28T12:00:00.000Z", today: today), "Nov 28")
        XCTAssertEqual(GoalWords.reachedOn("2025-12-30T12:00:00.000Z", today: today), "Dec 30, 2025")
        XCTAssertEqual(["2026-12-07", "2026-11-30", "2026-11-23", "2026-10-26"].map { GoalWords.weekName(day($0), today: today) },
                       ["This week", "Last week", "Nov 23 – 29", "Oct 26 – Nov 1"])
        XCTAssertEqual(GoalWords.weekName(day("2025-12-29"), today: day("2026-01-14")), "Dec 29 – Jan 4")
        XCTAssertEqual(["2026-12-07", "2026-12-08", "2026-12-06", "2026-12-10", "2026-12-13", "2026-12-14", "2026-12-01", "2026-11-30", "2027-01-02"]
            .map { GoalWords.stepDay(day($0), today: today) },
                       ["Today", "Tomorrow", "Yesterday", "Thursday", "Sunday", "Dec 14", "Tuesday", "Nov 30", "Jan 2"])
        XCTAssertEqual(GoalWords.doneDay(day("2026-12-08")), "Tue")
        XCTAssertEqual(GoalWords.minutes(30), "30 min")
        XCTAssertEqual(GoalWords.minutes(1200), "1,200 min")
        XCTAssertEqual(GoalWords.number(2.5), "2.5")
    }
}
