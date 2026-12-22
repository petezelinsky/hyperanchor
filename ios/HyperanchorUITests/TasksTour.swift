import XCTest

/// Not a check of behavior: walks through the task pages of the redesign — the cards and their size tags, the sizes, the
/// menu, the steps from goals, a new task with Claude's guess, a big task in parts and Claude's offer to split one, Week and Month — and attaches a
/// screenshot of each, in light and dark, for design review. Skipped unless asked for:
///   TEST_RUNNER_TASKS_TOUR=1 xcodebuild test … -only-testing:HyperanchorUITests/TasksTour -resultBundlePath Tasks.xcresult
///   xcrun xcresulttool export attachments --path Tasks.xcresult --output-path Screenshots
@MainActor
final class TasksTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TASKS_TOUR"] != nil, "Set TEST_RUNNER_TASKS_TOUR=1 to take the tour.")
        continueAfterFailure = true
    }

    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    func testDayLight() { day("light") }
    func testDayDark() { day("dark") }
    func testWritingLight() { writing("light") }
    func testWritingDark() { writing("dark") }
    func testPartsLight() { parts("light") }
    func testPartsDark() { parts("dark") }
    func testWeekLight() { week("light") }
    func testWeekDark() { week("dark") }
    func testMonthLight() { month("light") }
    func testMonthDark() { month("dark") }

    // MARK: Day

    private func day(_ appearance: String) {
        self.appearance = appearance
        launch()
        snap("Day 1 today")
        // A task's tag opens the six sizes.
        let tag = app.buttons.matching(identifier: "task.size").element(boundBy: 1)
        tap(tag)
        snap("Day 2 sizes")
        tap(item("XL"))
        snap("Day 3 size picked")
        // The long press: Size, the moves, A step towards.
        app.buttons["Call Mom"].firstMatch.press(forDuration: 1)
        snap("Day 4 menu")
        tap(item("Size"))
        snap("Day 5 menu sizes")
        // Afresh, without the menu.
        launch()
        // A step from a goal is waved away; afresh, it becomes a task of the goal.
        tap(app.buttons["offer.pass"].firstMatch)
        snap("Day 6 step dismissed")
        launch()
        tap(app.buttons["offer.add"].firstMatch)
        snap("Day 7 step added")
        // The task taken from the goal, picked: whole, with its goal's name. Tapped on its title (its goal's name, under
        // it, leads to the goal).
        let taken = app.buttons["task.Easy 4 km before breakfast"].firstMatch
        if taken.waitForExistence(timeout: 3) {
            taken.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.1)
        }
        snap("Day 8 picked")
        tap(app.buttons.matching(NSPredicate(format: "identifier == 'fold.earlier'")).firstMatch)
        app.swipeUp()
        snap("Day 9 earlier days")
    }

    // MARK: A new task

    private func writing(_ appearance: String) {
        self.appearance = appearance
        launch()
        if pad { tap(app.buttons["newTask"].firstMatch) } else { tap(app.descendants(matching: .any)["composer.title"].firstMatch) }
        let field = app.descendants(matching: .any)["composer.title"].firstMatch
        guard field.waitForExistence(timeout: 3) else { return XCTFail("no field") }
        field.typeText("Water the plants on the balcony")
        _ = app.buttons["composer.size"].waitForExistence(timeout: 4)
        sleep(1)
        snap("New 1 guess")
        tap(app.buttons["composer.size"].firstMatch)
        snap("New 2 sizes")
        tap(item("XL"))
        snap("New 3 picked")
        app.typeText("\n")
        snap("New 4 added")
        app.typeText("Book a table for Friday")
        _ = app.buttons["composer.size"].waitForExistence(timeout: 4)
        sleep(1)
        snap("New 5 next guess")
    }

    // MARK: Parts

    private func parts(_ appearance: String) {
        self.appearance = appearance
        launch()
        // "Launch the new website" under way (its parts out, its box drawn a quarter round), and Claude's offer beside
        // "Write the about page".
        snap("Parts 1 day")
        tap(app.buttons["task.Launch the new website"].firstMatch)
        snap("Parts 2 picked")
        // The offer opened: a tap on its chip, right after the task's words.
        let about = app.buttons["task.Write the about page"].firstMatch
        if about.waitForExistence(timeout: 3) {
            about.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 205, dy: 25)).press(forDuration: 0.1)
        }
        snap("Parts 3 offer")
        app.swipeUp()
        tap(app.buttons["parts.split"].firstMatch)
        snap("Parts 4 split")
        tap(app.buttons["part.remove"].firstMatch)
        snap("Parts 4 toast")
        launch("-tab", "week")
        snap("Parts 5 week")
    }

    // MARK: Week

    private func week(_ appearance: String) {
        self.appearance = appearance
        launch("-tab", "week")
        snap("Week 1")
        if pad {
            // A card picked: its title whole, its foot and ⋯.
            tap(app.buttons["Call Mom"].firstMatch)
            snap("Week 2 picked")
            app.buttons["Call Mom"].firstMatch.press(forDuration: 1)
            snap("Week 3 menu")
            launch("-tab", "week")
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New task on Tuesday'")).firstMatch)
            let field = app.descendants(matching: .any)["composer.title"].firstMatch
            if field.waitForExistence(timeout: 3) {
                field.typeText("Call the accountant about taxes")
                _ = app.buttons["composer.size"].waitForExistence(timeout: 4)
                sleep(1)
            }
            snap("Week 4 new task")
        } else {
            app.buttons["Call Mom"].firstMatch.press(forDuration: 1)
            snap("Week 2 menu")
            launch("-tab", "week")
            app.swipeUp()
            snap("Week 3 later days")
            tap(app.descendants(matching: .any)["composer.title"].firstMatch)
            app.typeText("Call the accountant about taxes")
            _ = app.buttons["composer.size"].waitForExistence(timeout: 4)
            sleep(1)
            snap("Week 4 new task")
        }
    }

    // MARK: Month

    private func month(_ appearance: String) {
        self.appearance = appearance
        launch("-tab", "month")
        snap("Month 1")
        if pad {
            tap(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Monday, December 7,'")).firstMatch)
            snap("Month 2 day window")
            let line = app.textFields["daysheet.new"].firstMatch
            if line.waitForExistence(timeout: 3) {
                tap(line)
                line.typeText("Water the plants on the balcony")
                _ = app.buttons["composer.size"].waitForExistence(timeout: 4)
                sleep(1)
            }
            snap("Month 3 new task")
        } else {
            app.swipeUp()
            snap("Month 2 the day")
            // A task of the day, held: the same menu as in Week.
            app.staticTexts["Call Mom"].firstMatch.press(forDuration: 1)
            snap("Month 3 menu")
        }
    }

    // MARK: Helpers

    /// A menu's item, by the start of its words ("XL  Hard" for the sizes).
    private func item(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// A press long enough for the simulator to take it as a tap.
    private func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 3) else { return XCTFail("Missing \(element)") }
        element.press(forDuration: 0.1)
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-12-07", "-appearance", appearance] + arguments
        app.launch()
        sleep(3)
    }

    private func snap(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name) (\(appearance))"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
