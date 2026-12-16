import XCTest

/// The main flows, against the in-memory demo backend (`-uitest`): signing in; the bar (the view switch, the arrows,
/// the way back, the month to pick a day from); the pages from the account menu (iPhone) or the sidebar (iPad);
/// Settings and Usage; Search; and the tasks themselves (add, complete, delete, move, focus).
/// "Today" is pinned to Thursday, October 22, 2026, so the sample data is always the same.
@MainActor
final class FlowTests: XCTestCase {
    /// Made on first use, on the main actor (each test gets a fresh one).
    private lazy var app: XCUIApplication = {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-10-22", "-appearance", "light"]
        return app
    }()

    override func setUp() {
        continueAfterFailure = false
    }

    private func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    private func waitFor(_ element: XCUIElement, _ timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(element)", file: file, line: line)
    }

    /// The bar's title — the page's name and date ("Today, Thursday, October 22") — once it starts with `title`.
    private func waitForTitle(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bar.title' AND label BEGINSWITH %@", title)).firstMatch
        waitFor(match, file: file, line: line)
    }

    /// A segment of the bar's switch (Day / Week / Month, or Analytics' periods).
    private func segment(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'viewSwitch', 'periodSwitch'}")).firstMatch.buttons[label]
    }

    /// iPad lists the pages in the sidebar; iPhone in the account menu.
    private func page(_ name: String) -> XCUIElement {
        let row = button("page.\(name)")
        if !row.exists { button("account").tap() }
        return row
    }

    private func openSettings() {
        button("account").tap()
        button("settings").tap()
        waitFor(app.navigationBars["Settings"])
    }

    /// Any element with this identifier whose label starts with `text`.
    private func labelled(_ id: String, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", id, text)).firstMatch
    }

    // MARK: Signing in

    func testSignInWithTheStubAccount() {
        app.launchArguments.append("-signedOut")
        app.launch()
        waitFor(app.descendants(matching: .any)["Own your day, week and month."])
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Hyperanchor is a calm, fast planner.'")).firstMatch)
        waitFor(button("signin.apple"))
        button("signin.google").tap()
        waitForTitle("Today")
    }

    // MARK: The bar

    func testViewsArrowsAndTheWayBack() {
        app.launch()
        waitForTitle("Today")
        segment("Week").tap()
        waitForTitle("This week")
        button("Next week").tap()
        waitForTitle("Next week")
        button("bar.back").tap()
        waitForTitle("This week")
        segment("Month").tap()
        waitForTitle("October")
        segment("Day").tap()
        waitForTitle("Today")
        button("Next day").tap()
        waitForTitle("Tomorrow")
        button("bar.back").tap()
        waitForTitle("Today")
        XCTAssertFalse(button("bar.back").exists)
    }

    func testPickADayFromTheTitle() {
        app.launch()
        button("bar.title").tap()
        let saturday = button("day.2026-10-24")
        waitFor(saturday)
        saturday.tap()
        waitForTitle("Saturday")
        XCTAssertFalse(saturday.exists)
    }

    func testPagesFromTheAccountOrTheSidebar() {
        app.launch()
        page("analytics").tap()
        waitForTitle("Analytics")
        segment("Month").tap()
        waitForTitle("Analytics, October 2026")
        page("goals").tap()
        waitForTitle("Goals")
        page("roadmap").tap()
        waitForTitle("Roadmap")
        XCTAssertFalse(button("page.agent").exists)
        page("tasks").tap()
        waitForTitle("Today")
    }

    func testTasksComesBackToTheViewLeft() {
        app.launch()
        segment("Week").tap()
        waitForTitle("This week")
        page("roadmap").tap()
        waitForTitle("Roadmap")
        page("tasks").tap()
        waitForTitle("This week")
    }

    // MARK: Settings

    func testSettings() {
        app.launch()
        openSettings()
        let sunday = app.descendants(matching: .any)["settings.weekStart"].buttons["Sunday"]
        sunday.tap()
        XCTAssertTrue(sunday.isSelected)

        button("settings.order").tap()
        button("Name A–Z").tap()
        // The row says the order picked.
        waitFor(app.buttons.matching(NSPredicate(format: "identifier == 'settings.order' AND (value == 'Name A–Z' OR label CONTAINS 'Name A–Z')")).firstMatch)

        // A switch, as VoiceOver meets it.
        let sounds = app.switches.matching(NSPredicate(format: "identifier == 'settings.sounds' OR label == 'Sounds'")).firstMatch
        waitFor(sounds)
        let before = sounds.value as? String
        sounds.tap()
        XCTAssertNotEqual(sounds.value as? String, before)

        button("settings.account").tap()
        waitFor(app.navigationBars["Account"])
        waitFor(app.staticTexts["alex@example.com"])
        waitFor(button("settings.export"))
        button("settings.delete").tap()
        waitFor(app.staticTexts["Delete your account?"])
        button("settings.delete.cancel").tap()
        waitFor(button("settings.delete"))

        app.navigationBars["Account"].buttons.firstMatch.tap()
        waitFor(app.navigationBars["Settings"])
        button("settings.close").tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: 3))
    }

    func testRenameInSettings() {
        app.launch()
        openSettings()
        button("settings.account").tap()
        let field = app.textFields["settings.name"]
        waitFor(field)
        XCTAssertEqual(field.value as? String, "Alex Morgan")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Sam  Lee\n")
        app.navigationBars["Account"].buttons.firstMatch.tap()
        // Saved, with the spaces tidied: Settings and the account menu say the new name.
        waitFor(app.buttons.matching(NSPredicate(format: "identifier == 'settings.account' AND label BEGINSWITH 'Sam Lee'")).firstMatch)
    }

    /// The page keys, as on the web: D W M the views, G R A the pages, / and ⌘K search. Each is checked on its own, so one
    /// run says which of them a keyboard reaches.
    func testKeysForTheViewsAndPages() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "A hardware keyboard's keys: iPad.")
        continueAfterFailure = true
        app.launch()
        waitForTitle("Today")
        for (key, title) in [("w", "This week"), ("g", "Goals"), ("r", "Roadmap"), ("a", "Analytics"), ("d", "Today")] {
            app.typeKey(key, modifierFlags: [])
            waitForTitle(title)
        }
        let field = app.textFields["search.field"]
        app.typeKey("/", modifierFlags: [])
        waitFor(field)
        if field.exists {
            button("search.cancel").tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 3))
        }
        app.typeKey("k", modifierFlags: .command)
        waitFor(field)
    }

    func testKeyboardShortcutsOpenOnTheirOwn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "A hardware keyboard's list: iPad.")
        app.launch()
        app.typeKey("?", modifierFlags: .shift)
        waitFor(app.navigationBars["Keyboard shortcuts"])
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Undo the last action'")).firstMatch)
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Roadmap:'")).firstMatch)
    }

    // MARK: Usage

    func testUsageFromTheAccountMenu() {
        app.launch()
        button("account").tap()
        let usage = button("account.usage")
        waitFor(usage)
        usage.tap()
        waitFor(app.navigationBars["Usage"])
        // The demo account has used 1,840 of the day's 15,000.
        waitFor(labelled("usage.used", "1,840"))
        waitFor(labelled("usage.left", "13,160 left"))
        button("usage.close").tap()
        XCTAssertTrue(app.navigationBars["Usage"].waitForNonExistence(timeout: 3))
    }

    // MARK: Search

    func testSearchOpensTheFoundTasksDay() {
        app.launch()
        waitForTitle("Today")
        app.typeKey("k", modifierFlags: .command)
        let field = app.textFields["search.field"]
        waitFor(field)
        waitFor(app.staticTexts["Find any task by its title or notes, on any day."])
        field.typeText("quarterly")
        let result = button("search.result")
        waitFor(result)
        XCTAssertTrue(app.staticTexts["Fri, Oct 30"].exists)
        result.tap()
        waitForTitle("Friday")
    }

    func testSearchWithNothingFound() {
        app.launch()
        waitForTitle("Today")
        app.typeKey("k", modifierFlags: .command)
        let field = app.textFields["search.field"]
        waitFor(field)
        field.typeText("zebra")
        waitFor(app.staticTexts["No tasks match “zebra”."])
        button("search.cancel").tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 3))
    }

    // MARK: Tasks

    func testAddATaskAndComplete() {
        app.launch()
        waitForTitle("Today")
        // iPad writes new tasks in the web's row at the top (opened by New task); iPhone in the bar at the bottom.
        let newTask = button("newTask")
        if newTask.waitForExistence(timeout: 2) { newTask.tap() }
        let title = app.textFields["composer.title"]
        waitFor(title)
        if !newTask.exists { title.tap() }
        title.typeText("Buy oat milk\n")
        waitFor(button("Mark “Buy oat milk” as done"))
        // The row stays open, with the keyboard, for the next one.
        waitFor(app.textFields["composer.title"])
        app.typeText("Water the plants\n")
        waitFor(button("Mark “Water the plants” as done"))

        button("Mark “Buy oat milk” as done").tap()
        waitFor(button("Mark “Buy oat milk” as open"))
        // The day's count in the bar.
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bar.count' AND label == '3 of 7 done'")).firstMatch)
    }

    func testDeleteFromTheMenuAndUndo() {
        app.launch()
        let row = button("Call Mom")
        waitFor(row)
        // A left swipe moves a task to tomorrow (as on the web's phones); deleting is in the menu.
        row.press(forDuration: 1.0)
        button("Delete").tap()
        waitFor(app.staticTexts["Deleted “Call Mom”"])
        XCTAssertFalse(button("Call Mom").exists)
        button("toast.action").tap()
        waitFor(button("Call Mom"))
    }

    func testMoveToTomorrowFromTheMenu() {
        app.launch()
        let row = button("30-minute walk")
        waitFor(row)
        row.press(forDuration: 1.0)
        button("Move to tomorrow").tap()
        waitFor(app.staticTexts["Moved to tomorrow"])
        XCTAssertFalse(button("30-minute walk").exists)
        button("Next day").tap()
        waitForTitle("Tomorrow")
        waitFor(button("30-minute walk"))
    }

    func testFocusOneThingAtATime() {
        app.launch()
        button("focus").tap()
        waitFor(button("focus.done"))
        button("focus.exit").tap()
        waitForTitle("Today")
    }
}
