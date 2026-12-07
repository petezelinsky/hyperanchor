import XCTest
@testable import Hyperanchor

/// A task's card: how its line shares the width between the title, the notes and the goal's name; what its tag says;
/// and a size set, cleared and taken back.
@MainActor
final class TaskCardsTests: XCTestCase {
    typealias W = TaskLineLayout.Widths

    // MARK: The line

    func testEverythingShowsWhereItFits() {
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 100, notes: 80, goal: 60), W(title: 100, notes: 80, goal: 60))
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 100, notes: 0, goal: 0), W(title: 100, notes: 0, goal: 0))
    }

    func testTheNotesGiveWayFirst() {
        // 300 − 120 (title) − 10 − 70 (goal) − 10 leaves the notes 90 of their 200.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 120, notes: 200, goal: 70), W(title: 120, notes: 90, goal: 70))
        // Under 48 points the notes step aside, and the goal keeps its whole name where that fits.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 200, notes: 200, goal: 70), W(title: 200, notes: 0, goal: 70))
    }

    func testThenTheGoalsNameShortensBeforeTheTitle() {
        // The title takes its 200; the name gets the 90 left.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 200, notes: 0, goal: 150), W(title: 200, notes: 0, goal: 90))
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 230, notes: 0, goal: 150), W(title: 230, notes: 0, goal: 60))
        // Where less than its least (56) would be left, the name keeps 56 and the title gives up the difference.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 240, notes: 0, goal: 150), W(title: 234, notes: 0, goal: 56))
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 400, notes: 0, goal: 150), W(title: 234, notes: 0, goal: 56))
        // A short name is never stretched.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 400, notes: 0, goal: 40), W(title: 250, notes: 0, goal: 40))
    }

    func testTheGoalsNameStepsAsideWhereTheTitleWouldBeLeftTooLittle() {
        // 150 − 56 − 10 leaves the title 84, under its 96: the name goes, the title takes the line.
        XCTAssertEqual(TaskLineLayout.widths(in: 150, title: 300, notes: 0, goal: 120), W(title: 150, notes: 0, goal: 0))
        // A short title keeps the name even in a narrow line.
        XCTAssertEqual(TaskLineLayout.widths(in: 150, title: 60, notes: 0, goal: 120), W(title: 60, notes: 0, goal: 80))
    }

    func testAPickedTaskShowsTheGoalsNameWhole() {
        XCTAssertEqual(TaskLineLayout.wholeWidths(in: 300, title: 100, goal: 0), W(title: 300, notes: 300, goal: 0))
        // Beside the title where both fit on the line…
        XCTAssertEqual(TaskLineLayout.wholeWidths(in: 300, title: 100, goal: 120), W(title: 170, notes: 300, goal: 120))
        // …or else on a line of its own under it, the title taking the whole width.
        XCTAssertEqual(TaskLineLayout.wholeWidths(in: 300, title: 250, goal: 120), W(title: 300, notes: 300, goal: 120, goalBelow: true))
        XCTAssertEqual(TaskLineLayout.wholeWidths(in: 300, title: 250, goal: 400), W(title: 300, notes: 300, goal: 300, goalBelow: true))
    }

    // MARK: Words

    func testTheTagAndTheGoalSayWhatTheWebSays() {
        XCTAssertEqual(SizeTag.spoken(.m), "Size: Some effort, about an hour")
        XCTAssertEqual(SizeTag.spoken(nil), "Size: not set")
        XCTAssertEqual(GoalChoices.short("Half-marathon in April"), "Half-marathon in April")
        let long = "Speak Polish at the market without switching to English"
        XCTAssertEqual(GoalChoices.short(long).count, 32)
        XCTAssertTrue(GoalChoices.short(long).hasSuffix("…"))
    }

    func testClaudesGuessIsExplainedUnderTheSizes() {
        let today = DayKey("2026-12-07")!
        let like = SizeGuess.Like(title: "Hero section copy", size: .m, date: DayKey("2026-11-16")!)
        XCTAssertEqual(SizeGuesser.sentence(SizeGuess(size: .m, like: like), today: today),
                       "Claude's guess: about an hour, like “Hero section copy” on Nov 16.")
        XCTAssertEqual(SizeGuesser.sentence(SizeGuess(size: .s), today: today), "Claude's guess: under 30 min.")
        // A task like it from another year says which.
        let old = SizeGuess.Like(title: "Tax return", size: .xl, date: DayKey("2025-04-20")!)
        XCTAssertEqual(SizeGuesser.sentence(SizeGuess(size: .xl, like: old), today: today),
                       "Claude's guess: half a day, like “Tax return” on Apr 20, 2025.")
        // Once the person has picked: what Claude had guessed.
        XCTAssertEqual(SizeGuesser.footer(SizeGuess(size: .m, like: like), picked: .xl, today: today), "Your pick. Claude guessed some effort.")
        XCTAssertNil(SizeGuesser.footer(nil, picked: .xl, today: today))
    }

    func testTheWordsAreAskedAboutTrimmedAndFromThreeLetters() {
        XCTAssertEqual(SizeGuesser.title("  Call   the\naccountant "), "Call the accountant")
        XCTAssertEqual(SizeGuesser.key("Call  The Accountant"), "call the accountant")
        XCTAssertEqual(SizeGuesser.key(" ab "), "")
        XCTAssertEqual(SizeGuesser.key("abc"), "abc")
    }

    // MARK: Taking a size off again

    private func json(_ value: some Encodable) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as! [String: Any]
    }

    func testAPatchSendsNullToTakeASizeOff() throws {
        let off = TaskPatch(sizeCleared: true)
        XCTAssertFalse(off.isEmpty)
        XCTAssertTrue(try json(off)["size"] is NSNull)
        // A size and its clearing can't both be sent: the size wins.
        XCTAssertEqual(try json(TaskPatch(size: .l, sizeCleared: true))["size"] as? Int, 3)
        // The queue on disk keeps the difference between "taken off" and "unchanged".
        XCTAssertTrue(try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(off)).sizeCleared)
        XCTAssertFalse(try JSONDecoder().decode(TaskPatch.self, from: JSONEncoder().encode(TaskPatch(done: true))).sizeCleared)
    }

    func testPatchesWaitingTogetherKeepTheLastWordOnTheSize() {
        let set = TaskPatch(size: .m), off = TaskPatch(sizeCleared: true)
        XCTAssertEqual(set.merged(with: off).size, nil)
        XCTAssertTrue(set.merged(with: off).sizeCleared)
        XCTAssertEqual(off.merged(with: set).size, .m)
        XCTAssertFalse(off.merged(with: set).sizeCleared)
        // Another field changing keeps the clearing.
        XCTAssertTrue(off.merged(with: TaskPatch(done: true)).sizeCleared)
    }

    func testRestoringATaskThatHadNoSizeTakesItsSizeOff() {
        let old = TaskItem(id: "a", date: DayKey("2026-12-07")!, title: "Gym", notes: "", done: false, createdAt: "x", updatedAt: "x")
        var now = old
        now.size = .l
        let back = TaskPatch.restoring(old, from: now)
        XCTAssertTrue(back.sizeCleared)
        XCTAssertEqual(back.applied(to: now), old)
    }

    func testAFirstSizeCanBeTakenBackAndUndoGoesNoFurther() {
        let today = DayKey("2026-12-07")!
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        let t = store.create(title: "Gym", date: today)
        store.toggle(t.id)
        store.toggle(t.id)
        store.setSize(t.id, .m)
        XCTAssertEqual(store.task(t.id)?.size, .m)
        // ⌘Z takes the size back off — not the tick before it.
        XCTAssertEqual(store.undoLast(), "Size changed back")
        XCTAssertNil(store.task(t.id)?.size)
        XCTAssertEqual(store.task(t.id)?.done, false)
    }

    func testAGuessThatComesLateOnlyFillsATaskStillWithoutASize() {
        let today = DayKey("2026-12-07")!
        let store = TaskStore(backend: DemoBackend(today: today, seed: false, latency: .zero), cache: nil)
        let bare = store.create(title: "Gym", date: today)
        let sized = store.create(title: "Run", date: today, size: .xs)
        store.fillSize(bare.id, .l)
        store.fillSize(sized.id, .l)
        XCTAssertEqual(store.task(bare.id)?.size, .l)
        XCTAssertEqual(store.task(sized.id)?.size, .xs)
    }
}
