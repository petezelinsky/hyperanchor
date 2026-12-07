import XCTest
@testable import Hyperanchor

/// A task's card: how its line shares the width between the title, the notes and the goal's name, and what its tag and
/// the sizes under it say.
@MainActor
final class TaskCardsTests: XCTestCase {
    typealias W = TaskLineLayout.Widths

    // MARK: The line

    func testEverythingShowsWhereItFits() {
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 100, notes: 80, goal: 60), W(title: 100, notes: 80, goal: 60))
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 100, notes: 0, goal: 0), W(title: 100, notes: 0, goal: 0))
    }

    func testTheNotesGiveWayFirst() {
        // 300 − 70 (the goal's name) − 10 leaves the line 220: the title's 120, then 90 of the notes' 200.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 120, notes: 200, goal: 70), W(title: 120, notes: 90, goal: 70))
        // Under 48 points the notes step aside.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 200, notes: 200, goal: 70), W(title: 200, notes: 0, goal: 70))
    }

    func testOnIPadTheGoalsNameStandsAtTheEndAndTheTitleGivesWay() {
        // The name keeps its width (the title is cut)…
        XCTAssertEqual(TaskLineLayout.widths(in: 500, title: 400, notes: 0, goal: 150), W(title: 340, notes: 0, goal: 150))
        // …up to 190 points, as on the web.
        XCTAssertEqual(TaskLineLayout.widths(in: 500, title: 400, notes: 0, goal: 260), W(title: 300, notes: 0, goal: 190))
    }

    func testOnIPhoneTheGoalsNameHasALineOfItsOwn() {
        // Under the title, the whole width its own: the title keeps the line above.
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 200, notes: 0, goal: 150, goalBelow: true), W(title: 200, notes: 0, goal: 150))
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 400, notes: 0, goal: 500, goalBelow: true), W(title: 300, notes: 0, goal: 300))
    }

    func testAPickedTaskWrapsItsTitle() {
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 500, notes: 40, goal: 0, whole: true), W(title: 300, notes: 300, goal: 0))
        XCTAssertEqual(TaskLineLayout.widths(in: 300, title: 500, notes: 40, goal: 120, goalBelow: true, whole: true),
                       W(title: 300, notes: 300, goal: 120))
        // iPad: beside the goal's name.
        XCTAssertEqual(TaskLineLayout.widths(in: 500, title: 900, notes: 40, goal: 120, whole: true), W(title: 370, notes: 370, goal: 120))
    }

    // MARK: Words

    func testTheTagAndTheGoalSayWhatTheWebSays() {
        XCTAssertEqual(SizeTag.spoken(.m), "Size M: Some effort")
        XCTAssertEqual(SizeTag.spoken(.xl, guessed: true), "Size XL: Hard, Claude's guess")
        XCTAssertEqual(SizeTag.spoken(nil), "Size: none")
        XCTAssertEqual(SizeTag.tip(.m), "Some effort · about an hour")
        XCTAssertEqual(GoalChoices.short("Half-marathon in April"), "Half-marathon in April")
        let long = "Speak Polish at the market without switching to English"
        XCTAssertEqual(GoalChoices.short(long).count, 32)
        XCTAssertTrue(GoalChoices.short(long).hasSuffix("…"))
    }

    func testClaudesGuessIsExplainedUnderTheSizes() {
        let like = SizeGuess.Like(title: "Hero section copy", date: DayKey("2026-11-16")!)
        XCTAssertEqual(SizeGuesser.sentence(SizeGuess(size: .m, like: like)),
                       "Claude's guess: about an hour, like “Hero section copy” on Nov 16.")
        XCTAssertEqual(SizeGuesser.sentence(SizeGuess(size: .s)), "Claude's guess: under 30 min.")
        // As the web's sentence: the day without its year, and a long title cut to one line.
        let old = SizeGuess.Like(title: "Write the quarterly report for the big board meeting", date: DayKey("2025-04-20")!)
        XCTAssertEqual(SizeGuesser.sentence(SizeGuess(size: .xl, like: old)),
                       "Claude's guess: half a day, like “Write the quarterly report for the big…” on Apr 20.")
        // Once the person has picked: what Claude had guessed.
        XCTAssertEqual(SizeGuesser.footer(SizeGuess(size: .m, like: like), picked: .xl), "Your pick. Claude guessed some effort.")
        XCTAssertNil(SizeGuesser.footer(nil, picked: .xl))
    }

    func testAGuessedSizeSaysSoUnderTheSizes() {
        var task = TaskItem(id: "a", date: DayKey("2026-12-07")!, title: "Gym", notes: "", done: false, size: .l, sizeBy: .ai,
                            createdAt: "x", updatedAt: "x")
        XCTAssertTrue(SizeOptions.guessed(task))
        XCTAssertEqual(SizeOptions.footer(task), "Claude's guess. Your pick replaces it.")
        task.sizeBy = .me
        XCTAssertNil(SizeOptions.footer(task))
        task.size = nil
        XCTAssertFalse(SizeOptions.guessed(task))
    }

    func testTitlesAreComparedAsTheWebComparesThem() {
        XCTAssertEqual(SizeGuesser.key("  Call   The\naccountant! "), "call the accountant")
        XCTAssertEqual(SizeGuesser.key("Call the accountant"), SizeGuesser.key("call, the ACCOUNTANT"))
        XCTAssertEqual(SizeGuesser.key("Ｃａｌｌ　２"), "call 2")
        XCTAssertEqual(SizeGuesser.key(" -- "), "")
        XCTAssertEqual(SizeGuesser.quote("Short"), "Short")
        XCTAssertEqual(SizeGuesser.quote(String(repeating: "a", count: 40)).count, 40)
        XCTAssertEqual(SizeGuesser.quote(String(repeating: "a", count: 41)), String(repeating: "a", count: 39) + "…")
    }
}
