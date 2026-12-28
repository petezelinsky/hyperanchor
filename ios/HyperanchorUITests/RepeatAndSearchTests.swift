import XCTest

/// What came with 1.1 last: a task that repeats, search, and what is on the calendar over the day's tasks.
@MainActor
final class RepeatAndSearchTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// (A Friday.)
    private func launch(_ extra: String...) {
        app.launchArguments = ["-uitest", "-aiConsent", "yes", "-today", "2026-11-13", "-lang", "en"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["Call Mom"].firstMatch.waitForExistence(timeout: 15))
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Repeat stands at the foot of an opened task (where it says how often, once it does); on iPad it is in the task's menu.
    private func openRepeat(_ title: String, says word: String) {
        let task = app.buttons[title].firstMatch
        if pad {
            OpenMenu.act {
                task.press(forDuration: 1)
                XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 5))
                app.buttons["More"].firstMatch.tap()
                XCTAssertTrue(app.buttons["Repeat"].firstMatch.waitForExistence(timeout: 5))
                app.buttons["Repeat"].firstMatch.tap()
            }
        } else {
            // (A tap right after the start can come before the page has settled.)
            task.tap()
            if !app.buttons[word].firstMatch.waitForExistence(timeout: 3) { task.tap() }
            XCTAssertTrue(app.buttons[word].firstMatch.waitForExistence(timeout: 5))
            app.buttons[word].firstMatch.tap()
        }
    }
    private func says(_ words: String) -> Bool { app.staticTexts[words].firstMatch.waitForExistence(timeout: 5) }

    func testATaskComesBackEveryDay() {
        launch()
        openRepeat("Call Mom", says: "Repeat")
        XCTAssertTrue(any("days.save").waitForExistence(timeout: 5))
        XCTAssertTrue(says("No end"))
        // Once a month, and back.
        any("run.monthly").tap()
        XCTAssertTrue(says("of every month"))
        any("run.monthly").tap()
        XCTAssertTrue(says("No end"))
        any("days.save").tap()
        XCTAssertTrue(says("Repeats: every day"))
        app.buttons["Next day"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Call Mom"].firstMatch.waitForExistence(timeout: 5), "tomorrow has it too")
        // Opened, it says how often, and stops there.
        openRepeat("Call Mom", says: "Every day")
        XCTAssertTrue(any("days.stop").waitForExistence(timeout: 5))
        any("days.stop").tap()
        XCTAssertTrue(says("Not repeated any more"))
    }

    func testItsWordsSayHowOften() throws {
        try XCTSkipIf(pad, "the iPad writes in a row of the list")
        launch()
        any("composer.title").tap()
        any("composer.title").typeText("Take out the trash every Monday")
        XCTAssertTrue(any("composer.repeats").waitForExistence(timeout: 5))
        any("composer.add").tap()
        XCTAssertTrue(says("Repeats: Mon"))
        XCTAssertFalse(app.buttons["Take out the trash"].exists, "today is a Friday")
    }

    func testSearchLeadsToATaskInItsDay() {
        launch()
        if pad { any("sidebar.search").tap() } else {
            any("page.name").tap()
            XCTAssertTrue(app.buttons["Search"].firstMatch.waitForExistence(timeout: 5))
            app.buttons["Search"].firstMatch.tap()
        }
        XCTAssertTrue(any("search.field").waitForExistence(timeout: 5))
        any("search.field").tap()
        any("search.field").typeText("call mom")
        XCTAssertTrue(any("search.found").waitForExistence(timeout: 8))
        any("search.found").tap()
        let task = app.buttons["Call Mom"].firstMatch
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in task.exists && task.isSelected }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 8), .completed, "it is there, picked")
        XCTAssertFalse(any("search.field").exists)
    }

    func testMeetingsStandOverTheTasks() {
        launch("-calendar")
        XCTAssertTrue(any("day.event").waitForExistence(timeout: 5))
        XCTAssertLessThan(any("day.event").frame.minY, app.buttons["Call Mom"].firstMatch.frame.minY)
    }
}
