import XCTest
@testable import Hyperanchor

/// No dots between words, and none before lines: facts are said with commas.
final class PhraseTests: XCTestCase {
    func testFactsAreSaidWithCommas() {
        XCTAssertEqual(Phrase.of("127 days", "On time so far"), "127 days, on time so far")
        XCTAssertEqual(Phrase.of("", nil, "On time"), "On time")
        XCTAssertEqual(Phrase.of("Learn Spanish", "Day 12 of 30"), "Learn Spanish, day 12 of 30")
        XCTAssertEqual(Phrase.of([]), "")
    }

    func testADayWithinASentence() {
        XCTAssertEqual(Phrase.day("Today"), "today")
        XCTAssertEqual(Phrase.day("Tomorrow"), "tomorrow")
        XCTAssertEqual(Phrase.day("Sunday"), "Sunday")
        XCTAssertEqual(Phrase.day("Dec 27"), "Dec 27")
    }

    func testNotesOnOneLine() {
        XCTAssertEqual("Milk\nBread\n\n Eggs ".onOneLine, "Milk, Bread, Eggs")
        XCTAssertEqual("Ask Dana.\n- Bring the keys!\n• Call (home)\nthen rest".onOneLine, "Ask Dana. Bring the keys! Call (home), then rest")
        XCTAssertEqual("One line".onOneLine, "One line")
        XCTAssertEqual("".onOneLine, "")
    }

    func testWhatTheAIWroteHasNoDots() {
        XCTAssertEqual("• Start early\n- Then rest\n* Done".withoutDots, "Start early\nThen rest\nDone")
        XCTAssertEqual("Three tasks · about an hour".withoutDots, "Three tasks, about an hour")
        XCTAssertEqual("Well-known, 5 - 3 = 2".withoutDots, "Well-known, 5 - 3 = 2")
        XCTAssertEqual("-5 degrees".withoutDots, "-5 degrees")
    }

    /// Not one sentence of the app has a dot between its words, in any language.
    func testNoSentenceHasDots() throws {
        for language in ["ru", "pl", "be"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: "words-\(language)", withExtension: "json"))
            let words = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(words.contains("·"), language)
            XCTAssertFalse(words.contains("•"), language)
        }
    }
}
