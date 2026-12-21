import XCTest
@testable import Hyperanchor

/// A title written in a field that grows (`TitleField`): what counts as Return there, and what becomes of the line
/// breaks that come with pasted words. The sequences are the ones the system's text field sends: every change is
/// written twice, and a word corrected on Return is written before the line break.
final class TitleTypingTests: XCTestCase {
    private typealias Settled = TitleTyping.Settled

    /// The field writes `next` over `old` — twice, as it does — and the change lands.
    private func change(_ typing: inout TitleTyping, _ next: String, over old: String) -> Settled? {
        typing.wrote(next, over: old)
        typing.wrote(next, over: next)
        return typing.settle(next)
    }

    func testReturnIsOneLineBreakAddedWhereverTheCursorIs() {
        XCTAssertTrue(TitleTyping.isReturn("Buy milk\n", after: "Buy milk"))
        XCTAssertTrue(TitleTyping.isReturn("Buy mi\nlk", after: "Buy milk"))
        XCTAssertTrue(TitleTyping.isReturn("\nBuy milk", after: "Buy milk"))
        XCTAssertTrue(TitleTyping.isReturn("\n", after: ""))
        // A line break of two code points is one character all the same.
        XCTAssertTrue(TitleTyping.isReturn("Buy milk\r\n", after: "Buy milk"))
        // A letter is not; nor are words that arrive with a line break, or the same text written again.
        XCTAssertFalse(TitleTyping.isReturn("Buy milk", after: "Buy mil"))
        XCTAssertFalse(TitleTyping.isReturn("Buy milk\n", after: ""))
        XCTAssertFalse(TitleTyping.isReturn("The\n", after: "Teh"))
        XCTAssertFalse(TitleTyping.isReturn("Buy milk\n", after: "Buy milk\n"))
        XCTAssertFalse(TitleTyping.isReturn("Buy milk!", after: "Buy milk"))
        XCTAssertFalse(TitleTyping.isReturn("", after: ""))
        // Beside a line break that is already there (an earlier Return the page hasn't caught up with).
        XCTAssertTrue(TitleTyping.isReturn("A\nB\n", after: "A\nB"))
        XCTAssertTrue(TitleTyping.isReturn("A\n\n", after: "A\n"))
        XCTAssertFalse(TitleTyping.isReturn("A\nBc", after: "A\nB"))
    }

    func testTypingLeavesTheTitleAsItIs() {
        var typing = TitleTyping()
        XCTAssertNil(change(&typing, "B", over: ""))
        XCTAssertNil(change(&typing, "Bu", over: "B"))
        XCTAssertNil(change(&typing, "", over: "B"))
        XCTAssertTrue(typing.returned.isEmpty)
    }

    func testReturnGivesTheTitleWholeAndIsToldOnce() {
        var typing = TitleTyping()
        // At the end, and in the middle of a word.
        XCTAssertEqual(change(&typing, "Buy milk\n", over: "Buy milk"), Settled(returned: ["Buy milk"], rest: ""))
        XCTAssertEqual(change(&typing, "Buy mi\nlk", over: "Buy milk"), Settled(returned: ["Buy milk"], rest: ""))
        // On an empty field.
        XCTAssertEqual(change(&typing, "\n", over: ""), Settled(returned: [""], rest: ""))
        // The title put back, and then cleared by whoever added the task, is no news.
        XCTAssertNil(typing.settle("Buy milk"))
        XCTAssertNil(typing.settle(""))
        XCTAssertTrue(typing.returned.isEmpty)
    }

    func testAWordCorrectedOnReturnIsStillReturn() {
        var typing = TitleTyping()
        // The keyboard writes the corrected word, then the line break, before either has landed.
        typing.wrote("The", over: "Teh")
        typing.wrote("The", over: "The")
        typing.wrote("The\n", over: "The")
        typing.wrote("The\n", over: "The\n")
        XCTAssertEqual(typing.settle("The\n"), Settled(returned: ["The"], rest: ""))
    }

    func testWhatIsTypedAfterReturnBeforeItLandsStartsTheNextTitle() {
        var typing = TitleTyping()
        // Return, then a letter, before the page has caught up.
        typing.wrote("Second\n", over: "Second")
        typing.wrote("Second\n", over: "Second\n")
        typing.wrote("Second\nT", over: "Second\n")
        typing.wrote("Second\nT", over: "Second\nT")
        XCTAssertEqual(typing.settle("Second\nT"), Settled(returned: ["Second"], rest: "T"))
        // Two whole titles and the start of a third.
        typing.wrote("A\n", over: "A")
        typing.wrote("A\nB", over: "A\n")
        typing.wrote("A\nB\n", over: "A\nB")
        typing.wrote("A\nB\nC", over: "A\nB\n")
        XCTAssertEqual(typing.settle("A\nB\nC"), Settled(returned: ["A", "B"], rest: "C"))
        // Nothing of that is left for the next change.
        XCTAssertNil(change(&typing, "Cd", over: "C"))
    }

    func testPastedLinesBecomeOneLineAndAreNotReturn() {
        var typing = TitleTyping()
        XCTAssertEqual(change(&typing, "Alpha\nBeta\nGamma\n", over: ""), Settled(rest: "Alpha Beta Gamma"))
        // One pasted line that ends in a line break adds nothing by itself either.
        XCTAssertEqual(change(&typing, "Buy milk\n", over: ""), Settled(rest: "Buy milk"))
        XCTAssertEqual(change(&typing, "Call Ann\n\nand Bo", over: "Call "), Settled(rest: "Call Ann and Bo"))
        XCTAssertEqual(change(&typing, "\n\n", over: ""), Settled(rest: ""))
        // Return after a paste is Return again.
        XCTAssertEqual(change(&typing, "Call Ann and Bo\n", over: "Call Ann and Bo"), Settled(returned: ["Call Ann and Bo"], rest: ""))
    }

    func testATitleStaysWithinWhatTheServerTakes() {
        var typing = TitleTyping()
        let long = String(repeating: "x", count: TaskItem.titleMax + 20)
        XCTAssertEqual(change(&typing, long, over: "")?.rest.count, TaskItem.titleMax)
        XCTAssertEqual(change(&typing, "one\n" + long, over: "")?.rest, String(("one " + long).prefix(TaskItem.titleMax)))
        XCTAssertNil(change(&typing, String(long.prefix(TaskItem.titleMax)), over: ""))
    }

    func testReturnThatNeverLandedIsForgotten() {
        var typing = TitleTyping()
        typing.wrote("Buy milk\n", over: "Buy milk")
        XCTAssertEqual(typing.returned, ["Buy milk"])
        // The words were replaced before the line break landed (the task was added some other way).
        XCTAssertNil(typing.settle(""))
        XCTAssertTrue(typing.returned.isEmpty)
        XCTAssertEqual(change(&typing, "A\nB", over: ""), Settled(rest: "A B"))
    }

    func testACorrectionThatComesLateIsRefused() {
        XCTAssertTrue(TitleTyping.isLate("Book", over: "Book dentist"))
        XCTAssertTrue(TitleTyping.isLate("water", over: "Water plants"))
        // The corrections a keyboard does make.
        XCTAssertFalse(TitleTyping.isLate("the", over: "teh"))
        XCTAssertFalse(TitleTyping.isLate("Water", over: "water"))
        XCTAssertFalse(TitleTyping.isLate("Book", over: "Book "))
        XCTAssertFalse(TitleTyping.isLate("in", over: "inn"))
        XCTAssertFalse(TitleTyping.isLate("a lot", over: "alot"))
        // A deletion (a word at a time, with the key held) is no correction.
        XCTAssertFalse(TitleTyping.isLate("", over: "Book dentist"))
    }
}
