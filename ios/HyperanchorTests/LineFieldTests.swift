import SwiftUI
import XCTest
@testable import Hyperanchor

/// The line things are written on one after another: Return hands the words over and keeps the keyboard.
@MainActor
final class LineFieldTests: XCTestCase {
    /// What the field writes to, as a page keeps it.
    private final class Page {
        var words = ""
        var added: [String] = []
        var left = 0
    }

    private func field(_ page: Page, most: Int = 40) -> (LineField.Coordinator, LineTextField) {
        let line = LineField(text: Binding { page.words } set: { page.words = $0 }, prompt: "Next part", style: .subheadline, most: most,
                             returnKey: .next, spoken: "New part", identifier: "part.new") {
            page.added.append(page.words)
            page.words = ""
        } onEscape: {
            page.left += 1
        }
        let coordinator = line.makeCoordinator()
        let view = LineTextField()
        view.delegate = coordinator
        view.onEscape = line.onEscape
        return (coordinator, view)
    }

    private func write(_ words: String, _ line: (LineField.Coordinator, LineTextField)) {
        line.1.text = (line.1.text ?? "") + words
        line.0.changed(line.1)
    }

    func testReturnHandsTheWordsOverAndStays() {
        let page = Page(), line = field(page)
        write("Find the number", line)
        XCTAssertEqual(page.words, "Find the number")
        XCTAssertFalse(line.0.textFieldShouldReturn(line.1), "The field would give the keyboard up")
        // Empty before the next letter arrives, which already belongs to the next line.
        XCTAssertEqual(line.1.text, "")
        write("A", line)
        XCTAssertEqual(page.words, "A")
        _ = line.0.textFieldShouldReturn(line.1)
        XCTAssertEqual(page.added, ["Find the number", "A"])
    }

    func testNoMoreThanItTakes() {
        let page = Page(), line = field(page, most: 10)
        write("Water the plants", line)
        XCTAssertEqual(line.1.text, "Water the ")
        XCTAssertEqual(page.words, "Water the ")
    }

    func testEscLetsItGo() throws {
        let page = Page(), line = field(page)
        let key = try XCTUnwrap(line.1.keyCommands?.first { $0.input == UIKeyCommand.inputEscape })
        XCTAssertTrue(key.wantsPriorityOverSystemBehavior)
        line.1.perform(key.action)
        XCTAssertEqual(page.left, 1)
    }
}
