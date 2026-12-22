import XCTest
@testable import Hyperanchor

/// What is written is cut where the server would refuse it: it counts UTF-16 units, as the web's fields do.
final class TextLimitTests: XCTestCase {
    func testPlainTextIsCutByLetters() {
        XCTAssertEqual("half-marathon".cut(to: 4), "half")
        XCTAssertEqual("half".cut(to: 4), "half")
        XCTAssertFalse("half".isLonger(than: 4))
        XCTAssertTrue("half-".isLonger(than: 4))
        XCTAssertEqual("".cut(to: 4), "")
    }

    func testAnEmojiCountsAsTheServerCountsIt() {
        // One character to a person, two units to the server: 140 of them are twice too long.
        let runs = String(repeating: "🏃", count: Goal.titleMax)
        XCTAssertTrue(runs.isLonger(than: Goal.titleMax))
        XCTAssertEqual(runs.cut(to: Goal.titleMax).count, Goal.titleMax / 2)
        XCTAssertLessThanOrEqual(runs.cut(to: Goal.titleMax).utf16.count, Goal.titleMax)
    }

    func testACharacterIsNeverCutInTwo() {
        let family = "👨‍👩‍👧‍👦"
        XCTAssertEqual(family.utf16.count, 11)
        XCTAssertEqual(("ab" + family).cut(to: 12), "ab")
        XCTAssertEqual(("ab" + family).cut(to: 13), "ab" + family)
        XCTAssertEqual("Cafe\u{301}".cut(to: 4), "Caf")
    }
}
