import XCTest

/// The main flows, against the in-memory demo backend (`-uitest`): signing in; the bar (the view switch, the arrows,
/// the way back, the month to pick a day from); the pages from the side panel (iPhone: the burger) or the sidebar (iPad);
/// Settings; and the tasks themselves (add, complete, delete, move, focus).
/// "Today" is pinned to Thursday, October 22, 2026, so the sample data is always the same.
@MainActor
final class FlowTests: XCTestCase {
    /// How long a test waits for something to come or go. (On a busy Mac finding one row can take a second.)
    nonisolated private static let patience: TimeInterval = 15

    nonisolated private static let arguments = ["-uitest", "-today", "2026-10-22", "-appearance", "light"]

    /// Made on first use, on the main actor (each test gets a fresh one).
    private lazy var app: XCUIApplication = {
        let app = XCUIApplication()
        app.launchArguments = Self.arguments
        return app
    }()

    override func setUp() {
        continueAfterFailure = false
    }

    private func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    private func waitFor(_ element: XCUIElement, _ timeout: TimeInterval = FlowTests.patience, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(element)", file: file, line: line)
    }

    /// Waits for a row to be there and within reach: on a busy Mac the list may still be moving up.
    private func waitInSight(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(element, file: file, line: line)
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [reached], timeout: Self.patience), .completed, "Out of sight: \(element)", file: file, line: line)
    }

    /// Waits until `done` is so (rows on their way take a moment).
    private func wait(for what: String, file: StaticString = #filePath, line: UInt = #line, _ done: @escaping () -> Bool) {
        let soon = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in done() }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [soon], timeout: Self.patience), .completed, what, file: file, line: line)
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

    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Where a new task is written: iPhone's bar (a text view), or iPad's row (a text field).
    private var composer: XCUIElement { app.descendants(matching: .any)["composer.title"].firstMatch }

    /// Nothing is written in the field. An empty field reads as its prompt up to iOS 27.1 and as "" from iOS 27.2.
    private func assertEmpty(_ field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let written = field.value as? String
        XCTAssertTrue(written == "" || written == "New task", "The field still holds “\(written ?? "nothing readable")”", file: file, line: line)
    }

    /// iPad lists the pages in the sidebar; iPhone in the side panel the burger opens.
    private func page(_ name: String) -> XCUIElement {
        let row = button("page.\(name)")
        if !row.exists { button("menu").tap() }
        return row
    }

    /// iPhone: the account at the foot of the side panel opens Settings; iPad: the account's panel has the line.
    private func openSettings() {
        if pad {
            button("account").tap()
            button("settings").tap()
        } else {
            button("menu").tap()
            button("menu.settings").tap()
        }
        waitFor(app.navigationBars["Settings"])
    }

    /// Settings' first row, the account, one level down.
    private func openAccount() {
        button("settings.account").tap()
        waitFor(app.navigationBars["Account"])
    }

    /// A button of the alert on screen. (iOS 26 lists each one twice, one inside the other.)
    private func answer(_ title: String) {
        app.alerts.buttons[title].firstMatch.tap()
    }

    // MARK: Signing in

    func testSignInWithTheStubAccount() {
        app.launchArguments.append("-signedOut")
        app.launch()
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

    func testThePhonesSidePanel() throws {
        try XCTSkipIf(pad, "iPad has the sidebar")
        app.launch()
        waitForTitle("Today")
        // The burger opens it; a tap on the dimmed page closes it.
        button("menu").tap()
        waitFor(button("page.analytics"))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertTrue(button("page.analytics").waitForNonExistence(timeout: Self.patience))
        // A swipe in from the left edge opens it too.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        waitFor(button("page.goals"))
        // Dragging it to the left closes it — started on one of its rows too, and the row is not taken as tapped.
        let goals = button("page.goals")
        goals.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: goals.coordinate(withNormalizedOffset: CGVector(dx: -0.02, dy: 0.5)))
        XCTAssertTrue(button("page.goals").waitForNonExistence(timeout: Self.patience))
        waitForTitle("Today")
        // The account is in it.
        button("menu").tap()
        button("menu.settings").tap()
        waitFor(app.navigationBars["Settings"])
    }

    func testPagesFromTheSidePanelOrTheSidebar() {
        app.launch()
        page("analytics").tap()
        waitForTitle("Analytics")
        segment("Month").tap()
        waitForTitle("Analytics, October 2026")
        page("goals").tap()
        waitForTitle("Goals")
        page("tasks").tap()
        waitForTitle("Today")
    }

    /// iPad on its side: the AI summary's sidebar is dragged wider by its edge, and a double tap on the edge sets it back.
    func testTheSummarysEdgeOnIPad() throws {
        try XCTSkipUnless(pad, "On iPhone the summary is a sheet")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        page("analytics").tap()
        button("summary.toggle").tap()
        let edge = app.descendants(matching: .any)["summary.edge"].firstMatch
        waitFor(edge)
        let width = { Double(edge.value as? String ?? "") ?? 0 }
        XCTAssertEqual(width(), 380)
        let grip = edge.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: -60, dy: 0)))
        XCTAssertEqual(width(), 440, accuracy: 2)
        edge.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).doubleTap()
        XCTAssertEqual(width(), 380)
        button("Hide AI summary").tap()
        XCTAssertTrue(edge.waitForNonExistence(timeout: 3))
        waitFor(button("summary.toggle"))
    }

    // MARK: Settings

    func testSettings() {
        app.launch()
        openSettings()
        let sunday = app.descendants(matching: .any)["settings.weekStart"].buttons["Sunday"]
        sunday.tap()
        XCTAssertTrue(sunday.isSelected)

        openAccount()
        waitFor(app.staticTexts["alex@example.com"])
        button("settings.delete").tap()
        waitFor(app.alerts["Delete your account?"])
        answer("Cancel")
        button("settings.erase").tap()
        waitFor(app.alerts["Erase all data?"])
        answer("Cancel")
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: Self.patience))

        app.navigationBars["Account"].buttons.firstMatch.tap()
        waitFor(app.navigationBars["Settings"])
        button("settings.close").tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout: Self.patience))
    }

    /// A big task in parts (the sample's "Launch the new website", 1 of 4 done): a tap on a part's box ticks it, the last
    /// part ticks the task itself, and a part's words are edited on the picked task. Claude's offer shows beside another
    /// big task's words.
    func testABigTaskInParts() {
        app.launch()
        waitForTitle("Today")
        let photos = button("Mark “Pick the photos” as done")
        waitFor(photos)
        photos.tap()
        waitFor(button("Mark “Pick the photos” as open"))
        // On the picked task a part's words are a field away; cleared words take the part out ("Part removed"). (The
        // row is tapped on its words' start: in its middle, on a wide iPhone, sits the "2 of 4" chip that folds the parts.)
        let website = button("task.Launch the new website").coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        website.tap()
        let domain = app.descendants(matching: .any)["part.Set up the domain"].firstMatch
        waitFor(domain)
        domain.tap()
        let field = app.descendants(matching: .any)["part.field"].firstMatch
        waitFor(field)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Set up the domain".count) + "Point the domain")
        // Leaving the field keeps the words, as Return does (Return can't be sent from here): the keyboard goes to the
        // task's own title.
        website.tap()
        waitFor(button("Mark “Point the domain” as done"))
        // From the title straight to another part: the keyboard goes along.
        app.descendants(matching: .any)["part.Test on a phone"].firstMatch.tap()
        waitFor(field)
        field.typeText(" twice")
        website.tap()
        waitFor(button("Mark “Test on a phone twice” as done"))
        button("Mark “Point the domain” as done").tap()
        button("Mark “Test on a phone twice” as done").tap()
        // The last part done: the task ticked itself.
        waitFor(button("Mark “Launch the new website” as open"))
        // Claude's offer, beside the words of a big task in one piece.
        let about = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Write the about page, Split into 4 parts: Claude’s idea")).firstMatch
        waitFor(about)
    }

    /// Deleting the account, all the way: back to the sign-in screen, without a note about a session that ended.
    func testDeletingTheAccountSignsOut() {
        app.launch()
        openSettings()
        openAccount()
        button("settings.delete").tap()
        waitFor(app.alerts["Delete your account?"])
        answer("Delete for good")
        waitFor(button("signin.apple"), 10)
        XCTAssertFalse(app.staticTexts["Your session has ended. Please sign in again."].exists)
    }

    /// Erasing everything: Settings closes on an empty day, and the person is still signed in.
    func testErasingAllDataKeepsTheAccount() {
        app.launch()
        waitFor(button("task.Launch the new website"))
        openSettings()
        openAccount()
        button("settings.erase").tap()
        waitFor(app.alerts["Erase all data?"])
        answer("Erase everything")
        waitFor(app.staticTexts["All data erased"])
        XCTAssertTrue(app.navigationBars["Account"].waitForNonExistence(timeout: Self.patience))
        waitForTitle("Today")
        XCTAssertTrue(button("task.Launch the new website").waitForNonExistence(timeout: Self.patience))
        openSettings()
        waitFor(button("settings.account"))
    }

    /// Signing out right from Settings' first page.
    func testSigningOutFromSettings() {
        app.launch()
        openSettings()
        button("settings.signOut").tap()
        waitFor(button("signin.apple"), 10)
    }

    func testKeyboardShortcutsOpenOnTheirOwn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "A hardware keyboard's list: iPad.")
        app.launch()
        app.typeKey("?", modifierFlags: .shift)
        waitFor(app.navigationBars["Keyboard shortcuts"])
        waitFor(app.staticTexts["Undo the last action"])
    }

    /// The Roadmap's keys, as the web's map has them: = (or +) closer, the zoom letting go of its scale; T back to today, at
    /// the year. (Esc, which closes the panel, is the app's command: Esc sent from a test never reaches the app as a key
    /// press.)
    func testRoadmapKeysOnIPad() throws {
        try XCTSkipIf(true, "No Roadmap in the app for now (Features.roadmap, 2026-12-17).")
        try XCTSkipUnless(pad, "A hardware keyboard's keys: iPad.")
        app.launch()
        waitForTitle("Today")
        app.typeKey("r", modifierFlags: [])
        let zoom = app.descendants(matching: .any)["zoomSwitch"]
        let year = zoom.buttons["Year"]
        waitFor(year)
        XCTAssertTrue(year.isSelected)
        for _ in 0..<4 where year.isSelected { app.typeKey("=", modifierFlags: []) }
        XCTAssertFalse(year.isSelected)
        app.typeKey("t", modifierFlags: [])
        wait(for: [expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: year)], timeout: 3)
    }

    /// The Roadmap: the next step opens its goal; there, Claude's steps for where the plan runs out and the step round an
    /// obstacle become tasks (one toast each, with Undo), and an obstacle that isn't the person's comes off the map.
    func testRoadmapGoalStepsAndObstacles() throws {
        try XCTSkipIf(true, "No Roadmap in the app for now (Features.roadmap, 2026-12-17).")
        app.launchArguments += ["-tab", "roadmap"]
        app.launch()
        let next = button("roadmap.next")
        waitFor(next, 10)
        next.tap()
        let panel = app.descendants(matching: .any)["roadmap.panel"].firstMatch
        waitFor(panel)
        waitFor(app.staticTexts["Half-marathon in April"])

        // Where the plan runs out, Claude suggests a few steps; taken, they are tasks.
        let plan = button("roadmap.plan")
        waitFor(plan)
        plan.tap()
        let take = app.buttons.matching(NSPredicate(format: "label MATCHES 'Add [0-9]+ steps?'")).firstMatch
        waitFor(take, 10)
        take.tap()
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Added'")).firstMatch)
        XCTAssertFalse(take.exists)

        // The first obstacle isn't the person's: it comes off the map (and the panel).
        let notOne = button("Not an obstacle")
        for _ in 0..<5 where !(notOne.exists && notOne.isHittable) { panel.swipeUp(velocity: .slow) }
        let first = app.staticTexts["Shin splints from a jump in distance"]
        XCTAssertTrue(first.exists)
        notOne.tap()
        waitFor(app.staticTexts["Obstacle removed"])
        wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: first)], timeout: 3)

        // The next one's way round it becomes a task: it says Planned now.
        let add = button("Add step")
        for _ in 0..<5 where !(add.exists && add.isHittable) { panel.swipeUp(velocity: .slow) }
        add.tap()
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Added'")).firstMatch)
        waitFor(app.staticTexts["Planned"])
    }

    // MARK: Tasks

    func testAddATaskAndComplete() {
        app.launch()
        waitForTitle("Today")
        // iPad writes new tasks in the web's row at the top (opened by New task); iPhone in the bar at the bottom.
        let newTask = button("newTask")
        if newTask.waitForExistence(timeout: 2) { newTask.tap() }
        let title = composer
        waitFor(title)
        if !newTask.exists { title.tap() }
        title.typeText("Buy oat milk\n")
        waitFor(button("Mark “Buy oat milk” as done"))
        // The row stays open, with the keyboard, for the next ones: written in one go, they arrive whole.
        waitFor(composer)
        app.typeText("Water the plants\nCall the vet\n")
        waitFor(button("Mark “Water the plants” as done"))
        waitFor(button("Mark “Call the vet” as done"))

        button("Mark “Buy oat milk” as done").tap()
        // The day's count in the bar.
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bar.count' AND label == '3 of 10 done'")).firstMatch)
        // Ticked, it joins Done at the foot of the list: on a small phone with the keyboard up, below what's in view.
        let reopen = button("Mark “Buy oat milk” as open")
        for _ in 0..<3 where !reopen.waitForExistence(timeout: 1) { app.swipeUp() }
        waitFor(reopen)
    }

    /// iPhone's bar at the bottom: Return adds the task wherever the cursor is, tasks typed in one go land one by one,
    /// and Return with nothing written puts the keyboard away.
    func testTheBarAddsOnReturn() throws {
        try XCTSkipIf(pad, "iPad writes new tasks in the row at the top")
        app.launch()
        waitForTitle("Today")
        let field = composer
        waitFor(field)
        field.tap()
        // While a task is being written, Focus steps aside. (A test still finds it: it sees what VoiceOver is told to skip.)
        let focus = button("focus")
        wait(for: "Focus steps aside") { !focus.isHittable }
        field.typeText("Buy oat milk")
        // The cursor goes in among the words: Return still adds them whole.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
        app.typeText("\n")
        waitFor(button("Mark “Buy oat milk” as done"))
        assertEmpty(field)
        // Typed faster than the page keeps up: each Return still ends its own task.
        app.typeText("Second\nThird\n")
        waitFor(button("Mark “Second” as done"))
        waitFor(button("Mark “Third” as done"))
        assertEmpty(field)
        // Return with nothing written: the keyboard goes, and Focus is back.
        app.typeText("\n")
        waitInSight(focus)
    }

    /// iPhone: ten tasks in a row, each in view right above the bar the moment it is added.
    func testARunOfTasksStaysAboveTheBar() throws {
        try XCTSkipIf(pad, "iPad writes new tasks in the row at the top")
        app.launch()
        waitForTitle("Today")
        waitFor(composer)
        composer.tap()
        for n in 1...10 {
            app.typeText("Task number \(n)\n")
            let added = button("Mark “Task number \(n)” as done")
            waitFor(added)
            XCTAssertTrue(added.isHittable, "Task \(n) is out of sight")
            XCTAssertLessThan(added.frame.maxY, composer.frame.minY)
            assertEmpty(composer)
        }
    }

    /// iPhone: a fast hand doesn't wait for the list. Every letter typed right after Return belongs to the next task.
    func testLettersTypedRightAfterReturnStayInPlace() throws {
        try XCTSkipIf(pad, "iPad writes new tasks in the row at the top")
        app.launch()
        waitForTitle("Today")
        waitFor(composer)
        composer.tap()
        waitFor(app.keyboards.firstMatch)
        let titles = ["Buy oat milk", "Water plants", "Book dentist", "Pay rent", "Email Sam"]
        app.typeText(titles.map { $0 + "\n" }.joined())
        for title in titles.reversed() { waitFor(button("Mark “\(title)” as done")) }
        assertEmpty(composer)
    }

    /// iPhone: the bar steps aside while a task's words are edited, and is back every time the edit ends.
    func testTheBarComesBackAfterEveryEdit() throws {
        try XCTSkipIf(pad, "iPad has no bar at the bottom")
        app.launch()
        waitForTitle("Today")
        let field = app.descendants(matching: .any)["task.title.field"].firstMatch
        /// Edits the task (twice over, the second edit shows the first one left nothing behind) and ends it by `end`.
        func edit(_ way: String, _ end: () -> Void) {
            for _ in 0..<2 {
                let row = button("task.Call Mom")
                row.tap()
                if !field.waitForExistence(timeout: 1) { row.tap() }
                waitFor(field)
                waitFor(app.keyboards.firstMatch)
                XCTAssertTrue(composer.waitForNonExistence(timeout: Self.patience), "The bar stays while editing (\(way))")
                end()
                XCTAssertTrue(composer.waitForExistence(timeout: 3), "No bar after \(way)")
                XCTAssertTrue(field.waitForNonExistence(timeout: Self.patience), "Still editing after \(way)")
                XCTAssertTrue(composer.isHittable, "The bar can't be reached after \(way)")
            }
        }
        edit("the check") { button("task.editDone").tap() }
        edit("Return") { app.typeText("\n") }
        edit("another row") { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'task.' AND NOT identifier IN {'task.Call Mom', 'task.editDone', 'task.size'}")).firstMatch.tap() }
        edit("dragging the list") {
            let keys = app.keyboards.firstMatch.frame
            let top = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            top.withOffset(CGVector(dx: 200, dy: keys.minY - 60)).press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 200, dy: keys.maxY - 20)))
        }
        edit("another day") {
            button("Next day").tap()
            waitForTitle("Tomorrow")
            waitFor(composer)
            button("bar.back").tap()
            waitForTitle("Today")
        }
    }

    /// Two quick taps open a task's title, wherever it is listed; one left empty is what it was, and nothing is said about it.
    func testTwoQuickTapsEditATask() {
        for tab in pad ? ["day", "week"] : ["day", "week", "month"] {
            app.launchArguments = Self.arguments + ["-tab", tab]
            app.launch()
            let row = app.descendants(matching: .any)["task.Call Mom"].firstMatch
            waitInSight(row)
            // (past the box, which takes a finger's width at the row's start)
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).doubleTap()
            let field = app.descendants(matching: .any)["task.title.field"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: Self.patience), "Two taps didn't open the title in \(tab)")
            wait(for: "The keyboard didn't come to the title in \(tab)") { self.app.keyboards.firstMatch.exists }
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Call Mom".count))
            // (longer than typing waits to be saved)
            XCTAssertFalse(toast("Couldn’t save").waitForExistence(timeout: 2), "An empty title was sent in \(tab)")
            app.typeText("\n")
            XCTAssertTrue(row.waitForExistence(timeout: Self.patience), "The title didn't come back in \(tab)")
        }
    }

    /// iPhone: whatever else is done to a task while its words are being written ends their edit first. The words are kept,
    /// the bar comes back, and the next edit gets the keyboard.
    func testActingOnATaskEndsItsEdit() throws {
        try XCTSkipIf(pad, "iPad has no bar at the bottom")
        app.launch()
        waitForTitle("Today")
        let field = app.descendants(matching: .any)["task.title.field"].firstMatch
        func edit(_ title: String, adding words: String) {
            let row = button("task.\(title)")
            waitInSight(row)
            row.tap()
            if !field.waitForExistence(timeout: 1) { row.tap() }
            waitFor(field)
            waitFor(app.keyboards.firstMatch)
            app.typeText(words)
            XCTAssertTrue(composer.waitForNonExistence(timeout: Self.patience), "The bar stays while editing")
        }
        func ended(_ way: String) {
            XCTAssertTrue(field.waitForNonExistence(timeout: Self.patience), "Still editing after \(way)")
            XCTAssertTrue(composer.waitForExistence(timeout: Self.patience), "No bar after \(way)")
            waitInSight(composer)
        }
        edit("Call Mom", adding: " today")
        let box = button("Mark “Call Mom today” as done")
        box.tap()
        ended("the tick")
        XCTAssertTrue(box.waitForNonExistence(timeout: Self.patience), "It wasn't ticked")

        edit("30-minute walk", adding: " in the park")
        // The row is swiped away under the keyboard, by the notes' line.
        let line = field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 1.9))
        line.press(forDuration: 0.05, thenDragTo: line.withOffset(CGVector(dx: -300, dy: 0)))
        waitFor(app.staticTexts["Moved to tomorrow"])
        ended("the swipe")
        XCTAssertFalse(button("task.30-minute walk in the park").exists)

        edit("Review the design feedback", adding: " again")
        app.typeText("\n")
        ended("Return")
        waitFor(button("task.Review the design feedback again"))
        button("Next day").tap()
        waitForTitle("Tomorrow")
        waitFor(button("task.30-minute walk in the park"))
    }

    /// iPhone: the same after a part is written, and in Week.
    func testTheBarComesBackAfterAPartAndInWeek() throws {
        try XCTSkipIf(pad, "iPad has no bar at the bottom")
        app.launch()
        waitForTitle("Today")
        button("task.Call Mom").press(forDuration: 1.0)
        waitFor(button("Split into parts"))
        button("Split into parts").tap()
        let part = app.textFields["part.new"]
        waitFor(part)
        waitFor(app.keyboards.firstMatch)
        XCTAssertTrue(composer.waitForNonExistence(timeout: Self.patience))
        // One after another, without waiting: the keyboard stays, and no letter is lost between two parts.
        app.typeText("Find the number\nAsk about Sunday\n")
        waitFor(button("Mark “Find the number” as done"))
        waitFor(button("Mark “Ask about Sunday” as done"))
        // Off to another day with a part half written: it is kept.
        app.typeText("Write it down")
        button("Next day").tap()
        waitForTitle("Tomorrow")
        waitInSight(composer)
        button("bar.back").tap()
        waitForTitle("Today")
        waitFor(button("Mark “Write it down” as done"))
        XCTAssertFalse(part.exists)
        waitInSight(composer)

        segment("Week").tap()
        waitForTitle("This week")
        waitFor(composer)
        composer.tap()
        app.typeText("Water the plants\n")
        let added = button("Mark “Water the plants” as done")
        waitInSight(added)
        assertEmpty(composer)
        app.typeText("\n")
        waitInSight(button("focus"))
        segment("Month").tap()
        waitForTitle("October")
        composer.tap()
        app.typeText("Post the letter\n")
        let posted = button("Mark “Post the letter” as done")
        waitInSight(posted)
    }

    /// iPhone: what's written in the bar and not added yet stays in it from page to page.
    func testWhatIsWrittenStaysFromPageToPage() throws {
        try XCTSkipIf(pad, "iPad writes new tasks in the row at the top")
        app.launch()
        waitForTitle("Today")
        let field = composer
        waitFor(field)
        field.tap()
        field.typeText("Dentist")
        segment("Week").tap()
        waitForTitle("This week")
        XCTAssertEqual(field.value as? String, "Dentist")
        segment("Month").tap()
        waitForTitle("October")
        XCTAssertEqual(field.value as? String, "Dentist")
        page("analytics").tap()
        waitForTitle("Analytics")
        page("tasks").tap()
        waitForTitle("October")
        XCTAssertEqual(field.value as? String, "Dentist")
        segment("Day").tap()
        waitForTitle("Today")
        button("composer.add").tap()
        waitFor(button("Mark “Dentist” as done"))
        assertEmpty(field)
    }

    /// iPad: a new task being written as another page is opened is kept, in its day.
    func testWhatIsWrittenIsKeptOnIPad() throws {
        try XCTSkipUnless(pad, "iPhone's bar keeps it from page to page")
        app.launch()
        waitForTitle("Today")
        app.typeKey("n", modifierFlags: [])
        waitFor(composer)
        composer.typeText("Dentist")
        segment("Week").tap()
        waitForTitle("This week")
        waitFor(button("Mark “Dentist” as done"))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "New task on Thursday")).firstMatch.tap()
        waitFor(composer)
        composer.typeText("Plumber")
        segment("Day").tap()
        waitForTitle("Today")
        waitFor(button("Mark “Plumber” as done"))
        waitFor(button("Mark “Dentist” as done"))
    }

    /// iPad: a new task written at the top of a day in Week — Return adds it once and leaves the field empty for the
    /// next one (with the on-screen keyboard its words used to stay in the field, to be added again).
    func testWeekAddsOnReturnOnIPad() throws {
        try XCTSkipUnless(pad, "iPhone writes new tasks in the bar at the bottom")
        app.launch()
        waitForTitle("Today")
        segment("Week").tap()
        waitForTitle("This week")
        // The board (from a thousand points beside the sidebar, as the web's) names the date; the list of days, as an
        // upright iPad has it, only the day.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "New task on Thursday")).firstMatch.tap()
        let field = composer
        waitFor(field)
        field.typeText("Alpha\n")
        let alpha = app.buttons.matching(NSPredicate(format: "label == %@", "Mark “Alpha” as done"))
        waitFor(alpha.firstMatch)
        assertEmpty(field)
        app.typeText("Beta\n")
        waitFor(button("Mark “Beta” as done"))
        assertEmpty(field)
        // Return with nothing written closes the field, and nothing was added twice on the way.
        app.typeText("\n")
        XCTAssertTrue(field.waitForNonExistence(timeout: Self.patience))
        XCTAssertEqual(alpha.count, 1)
        XCTAssertFalse(button("Mark “AlphaBeta” as done").exists)
    }

    /// Scrolls the page up until `element` is within reach: on iPhone above the bar at the bottom, too. (A test finds a row
    /// behind the bar and taps the bar.)
    private func bringIntoReach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let page = app.windows.firstMatch
        let foot = pad ? page.frame.maxY : composer.frame.minY - 16
        for _ in 0..<6 where !(element.waitForExistence(timeout: 1) && element.isHittable && element.frame.maxY < foot) {
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
        waitInSight(element, file: file, line: line)
    }

    /// What was left open on earlier days, among today's: unfolded, one is brought to today by its own button (Undo sends it
    /// back), and "Move all to today" brings the rest.
    func testFromEarlierDays() {
        app.launch()
        waitForTitle("Today")
        let fold = button("fold.earlier")
        bringIntoReach(fold)
        fold.tap()
        let bring = button("Move “Gym — upper body” to today")
        bringIntoReach(bring)
        bring.tap()
        waitFor(app.staticTexts["Moved to today"])
        XCTAssertTrue(bring.waitForNonExistence(timeout: Self.patience))
        button("toast.action").tap()
        waitFor(bring)
        let all = button("moveToToday")
        bringIntoReach(all)
        all.tap()
        // Nothing is left there: the group is gone, and today has them.
        XCTAssertTrue(fold.waitForNonExistence(timeout: Self.patience))
        bringIntoReach(button("task.Gym — upper body"))
    }

    /// Week as a list opens at today, the days before it above; a day's head leads to the day.
    func testWeekOpensAtTodayAndLeadsToItsDays() throws {
        try XCTSkipIf(pad, "On iPad a week fits, or stands as seven lanes")
        app.launch()
        waitForTitle("Today")
        segment("Week").tap()
        waitForTitle("This week")
        func head(_ start: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == 'week.openDay' AND label BEGINSWITH %@", start)).firstMatch
        }
        waitInSight(head("Today"))
        let monday = head("Monday")
        XCTAssertFalse(monday.exists && monday.isHittable, "The week didn't open at today")
        let friday = head("Friday")
        bringIntoReach(friday)
        friday.tap()
        waitForTitle("Tomorrow")
    }

    /// iPhone: under Month's numbers stands the chosen day, its tasks to edit in place as in Day; its name opens it.
    func testMonthHasTheDayUnderItsNumbers() throws {
        try XCTSkipIf(pad, "iPad opens a day in a window")
        app.launch()
        waitForTitle("Today")
        segment("Month").tap()
        waitForTitle("October")
        button("Friday, October 23").tap()
        let row = button("task.Dentist at 10:00")
        bringIntoReach(row)
        row.tap()
        row.tap()
        waitFor(app.descendants(matching: .any)["task.title.field"].firstMatch)
        app.typeText(" sharp\n")
        waitFor(button("task.Dentist at 10:00 sharp"))
        waitFor(composer)
        bringIntoReach(button("month.openDay"))
        button("month.openDay").tap()
        waitForTitle("Tomorrow")
        waitFor(button("task.Dentist at 10:00 sharp"))
    }

    /// iPad: a day of the month opens in a window; a task is written there, and its words lead to it in its day.
    func testTheDaysWindowInMonthOnIPad() throws {
        try XCTSkipUnless(pad, "iPhone has the day under the numbers")
        app.launch()
        waitForTitle("Today")
        segment("Month").tap()
        waitForTitle("October")
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Friday, October 23'")).firstMatch.tap()
        let line = app.textFields["daysheet.new"].firstMatch
        waitFor(line)
        line.tap()
        line.typeText("Alpha\n")
        waitFor(button("Mark “Alpha” as done"))
        app.popovers.buttons["Alpha"].firstMatch.tap()
        waitForTitle("Tomorrow")
        let row = button("task.Alpha")
        waitFor(row)
        XCTAssertTrue(row.isSelected)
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

    /// Held and dragged, a task takes another place in its day; let go under the open ones, it is the last of them.
    func testDraggingATaskGivesItANewPlace() {
        app.launch()
        let first = app.descendants(matching: .any)["task.Review the design feedback"].firstMatch
        let walk = app.descendants(matching: .any)["task.30-minute walk"].firstMatch
        let last = app.descendants(matching: .any)["task.Write the about page"].firstMatch
        let suggested = app.buttons["fold.suggested"].firstMatch
        waitInSight(walk)
        // Along the right side, past the menu that opens under the row: a finger sliding over the menu picks from it. (On
        // iPad "⋯" stands there, and the menu leaves the middle of the wide row free.)
        let wide = app.windows.firstMatch.frame.width > 700
        func drag(to row: XCUIElement) {
            let right = CGVector(dx: wide ? 0.7 : 0.97, dy: 0.5)
            walk.coordinate(withNormalizedOffset: right).press(forDuration: 0.6, thenDragTo: row.coordinate(withNormalizedOffset: right),
                                                               withVelocity: .default, thenHoldForDuration: 0.6)
        }
        drag(to: first)
        wait(for: "The walk is the first") { walk.frame.minY < first.frame.minY }
        drag(to: suggested)
        wait(for: "The walk is the last, above what is suggested") {
            walk.frame.minY > last.frame.minY && walk.frame.minY < suggested.frame.minY
        }
    }

    func testMoveToTomorrowFromTheMenu() {
        app.launch()
        let row = button("30-minute walk")
        waitFor(row)
        row.press(forDuration: 1.0)
        button("Tomorrow").tap()
        waitFor(app.staticTexts["Moved to tomorrow"])
        XCTAssertFalse(button("30-minute walk").exists)
        button("Next day").tap()
        waitForTitle("Tomorrow")
        waitFor(button("30-minute walk"))
    }

    func testAGoalFromTheMenu() {
        app.launch()
        let row = button("task.Call Mom")
        waitFor(row)
        row.press(forDuration: 1.0)
        // (the menu's line; the page is "Goals")
        button("Goal").tap()
        let goal = button("taskGoal.Half-marathon in April")
        waitFor(goal)
        XCTAssertTrue(button("taskGoal.No goal").isSelected)
        goal.tap()
        // One tap ties the task and closes the sheet.
        XCTAssertTrue(goal.waitForNonExistence(timeout: 5))
        waitFor(app.buttons.matching(NSPredicate(format: "identifier == 'task.Call Mom' AND label CONTAINS 'Half-marathon in April'")).firstMatch)
    }

    func testFocusOneThingAtATime() {
        app.launch()
        button("focus").tap()
        waitFor(button("focus.done"))
        button("focus.exit").tap()
        waitForTitle("Today")
    }

    /// The timer shows the length picked at once; "Custom…" opens the dial, where + is a minute and the tape turns by the
    /// finger, and Start begins the round.
    func testFocusTimerOfAnyLength() {
        func timer(_ label: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier == 'focus.timer' AND label == %@", label)).firstMatch
        }
        app.launch()
        button("focus").tap()
        waitFor(timer("Start the timer: 25 minutes"))
        button("focus.timerLength").tap()
        waitFor(button("45 min"))
        sleep(1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the menu brings no keyboard")
        button("45 min").tap()
        waitFor(timer("Start the timer: 45 minutes"))
        button("focus.timerLength").tap()
        button("Custom…").tap()
        let length = app.descendants(matching: .any)["focus.length"].firstMatch
        waitFor(length)
        XCTAssertEqual(length.value as? String, "45 minutes")
        length.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.25)).tap()
        XCTAssertEqual(length.value as? String, "46 minutes")
        let needle = length.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        needle.press(forDuration: 0.05, thenDragTo: needle.withOffset(CGVector(dx: 100, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        // Ten points a minute, less the little way a finger goes before it counts as a drag.
        let minutes = Int((length.value as? String ?? "").prefix { $0.isNumber }) ?? 0
        XCTAssertTrue((35...38).contains(minutes), "the tape follows the finger: \(minutes)")
        button("focus.length.start").tap()
        waitFor(timer("Stop the timer, \(minutes) minutes left"))
        timer("Stop the timer, \(minutes) minutes left").tap()
        waitFor(timer("Start the timer: \(minutes) minutes"))
        button("focus.timerLength").tap()
        waitFor(button("Custom: \(minutes) min"))
    }

    /// A task ticked by mistake comes back without leaving: the last action is undone in focus as on the page. The message
    /// that says so (in large text, so its words wrap) lies within the screen, above Later and Done.
    func testFocusTakesATickBack() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        button("focus").tap()
        let box = button("focus.checkbox")
        waitFor(box)
        let first = box.label
        button("focus.done").tap()
        wait(for: [expectation(for: NSPredicate(format: "label != %@ AND label BEGINSWITH 'Mark'", first), evaluatedWith: box)], timeout: 5)
        let message = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'is open again'")).firstMatch
        // (the simulator can lose the first key it is given: then once more)
        for _ in 0..<3 where !message.exists {
            app.typeKey("z", modifierFlags: .command)
            _ = message.waitForExistence(timeout: 2)
        }
        waitFor(message)
        sleep(1)
        XCTAssertGreaterThan(message.frame.minX, 16)
        XCTAssertLessThan(message.frame.maxX, app.frame.maxX - 16)
        // Above what stands at the foot: the buttons on iPhone, the line for a thought on iPad.
        let foot = pad ? app.descendants(matching: .any)["focus.capture"].firstMatch : button("focus.done")
        XCTAssertLessThan(message.frame.maxY, foot.frame.minY)
        wait(for: [expectation(for: NSPredicate(format: "label == %@", first), evaluatedWith: box)], timeout: 5)
        button("focus.exit").tap()
        waitForTitle("Today")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'done in focus.'")).firstMatch.exists, "nothing stayed done")
    }

    /// The last task done: the closing words, the way back at the foot, and how many were done said on the page.
    func testFocusToTheLastOne() {
        app.launch()
        button("focus").tap()
        let done = button("focus.done")
        let back = button("focus.back")
        waitFor(done)
        for _ in 0..<12 where !back.exists {
            if done.exists, done.isHittable { done.tap() }
            _ = back.waitForExistence(timeout: 1.5)
        }
        waitFor(app.staticTexts["That was the last one."])
        // It takes its first moment to answer: a second tap meant for Done stays here.
        sleep(1)
        back.tap()
        waitForTitle("Today")
        waitFor(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'done in focus.'")).firstMatch)
    }

    // MARK: Voice

    /// The line over Speak's buttons.
    private func speakLine(_ words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'speak.note' AND label == %@", words)).firstMatch
    }

    private func toast(_ start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// Speaking, with the simulated voice of `-uitest`: the tasks go into the list while it talks, behind a screen that
    /// counts them. After Done they lead the day's list, with nothing to look over or approve, and one Undo for all of
    /// them; the next day has its own.
    func testSpeakAddsWhatIsSaidWhileItIsSaid() {
        app.launch()
        waitForTitle("Today")
        button("speak").tap()
        waitFor(button("speak.done"))
        waitFor(speakLine("1 task in your list"), 30)
        XCTAssertFalse(button("Mark “Call Mom” as done").isHittable, "the page behind it is out of reach")
        waitFor(speakLine("3 tasks in your list"), 30)
        button("speak.done").tap()
        waitFor(toast("Added 3 tasks for tomorrow"), 30)
        waitFor(button("toast.action"))
        XCTAssertFalse(button("speak.cancel").exists, "the screen has gone by itself")
        // (in the iPhone's closed menu)
        if button("menu").exists { XCTAssertFalse(button("page.goals").exists, "what the page hides itself stays hidden") }
        let dentist = button("Mark “Call the dentist about the crown” as done")
        waitInSight(dentist)
        XCTAssertLessThan(dentist.frame.minY, button("Mark “Call Mom” as done").frame.minY, "what was said comes first")
        button("Next day").tap()
        waitForTitle("Tomorrow")
        waitFor(button("Mark “Call the dentist about the crown” as done"))
        waitFor(button("Mark “Buy oat milk” as done"))
        // Back again, today's list is its own.
        button("Previous day").tap()
        waitForTitle("Today")
        waitFor(button("Mark “Call Mom” as done"))
        XCTAssertFalse(button("Mark “Buy oat milk” as done").exists)
    }

    /// Cancel leaves the list as it was, and says how to have the tasks after all.
    func testSpeakCanceledAddsNothing() {
        app.launch()
        waitForTitle("Today")
        button("speak").tap()
        waitFor(speakLine("1 task in your list"), 30)
        button("speak.cancel").tap()
        waitFor(toast("Canceled. Nothing was added."))
        let dentist = button("Mark “Call the dentist about the crown” as done")
        XCTAssertFalse(dentist.exists)
        button("toast.action").tap()
        waitFor(dentist)
        waitFor(toast("Added"))
    }

    /// Typed instead of spoken, it goes the same way (after what was heard before that, if anything was).
    func testTypingWhereSpeakWouldListen() {
        app.launch()
        waitForTitle("Today")
        button("speak").tap()
        waitInSight(button("speak.type"))
        button("speak.type").tap()
        let field = app.descendants(matching: .any)["speak.field"].firstMatch
        waitInSight(field)
        field.typeText("Tomorrow call the bank. Water the plants")
        button("speak.sort").tap()
        waitFor(toast("Added"), 30)
        waitFor(button("Mark “Call the bank” as done"))
        waitFor(button("Mark “Water the plants” as done"))
    }

    // MARK: The AI question

    /// `-aiConsent ask`: the question comes up as the app opens, and Not now keeps the AI off: a task being written gets
    /// no size guess.
    func testNotNowKeepsTheAIOff() {
        app.launchArguments += ["-aiConsent", "ask"]
        app.launch()
        let question = app.staticTexts["Allow AI features?"]
        waitFor(question, 10)
        button("ai.notNow").tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: Self.patience))
        waitForTitle("Today")
        let newTask = button("newTask")
        if newTask.waitForExistence(timeout: 2) { newTask.tap() }
        let title = composer
        waitFor(title)
        if !newTask.exists { title.tap() }
        title.typeText("Water the plants")
        XCTAssertFalse(app.buttons["composer.size"].waitForExistence(timeout: 2.5))
        XCTAssertFalse(question.exists)
    }

    /// Declined before: the app opens without the question, and Speak asks it; Allow opens Speak.
    func testSpeakAsksFirst() {
        app.launchArguments += ["-aiConsent", "no"]
        app.launch()
        waitForTitle("Today")
        XCTAssertFalse(button("ai.allow").exists)
        button("speak").tap()
        waitFor(app.staticTexts["Allow AI features?"])
        button("ai.allow").tap()
        waitFor(button("speak.cancel"))
    }

    /// Settings → AI features: turning it on asks first, and the size guesses and obstacles show only while it is on;
    /// off applies at once.
    func testAIFeaturesInSettings() {
        app.launchArguments += ["-aiConsent", "no"]
        app.launch()
        openSettings()
        let sizes = app.switches["settings.sizeGuesses"]
        XCTAssertFalse(sizes.exists)
        let ai = app.switches["settings.ai"]
        ai.tap()
        waitFor(app.staticTexts["Allow AI features?"])
        button("ai.allow").tap()
        waitFor(sizes)
        // No Roadmap in the app for now, so no obstacles to mark (Features.roadmap).
        XCTAssertFalse(app.switches["settings.obstacles"].exists)
        XCTAssertEqual(ai.value as? String, "1")
        ai.tap()
        XCTAssertTrue(sizes.waitForNonExistence(timeout: Self.patience))
        XCTAssertFalse(app.staticTexts["Allow AI features?"].exists)
    }

    /// Settings → Hyperanchor in Claude: the apps connected, and Disconnect taking one off at once.
    func testDisconnectingAppsFromClaude() {
        app.launchArguments += ["-connected", "claude,cursor"]
        app.launch()
        openSettings()
        button("settings.claude").tap()
        waitFor(app.staticTexts["Hyperanchor is connected to Claude"])
        XCTAssertFalse(app.staticTexts["How to connect"].exists)
        button("Disconnect Cursor").tap()
        XCTAssertTrue(app.buttons["Disconnect Cursor"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Hyperanchor is connected to Claude"].exists)
        button("Disconnect Claude").tap()
        waitFor(app.staticTexts["Use Hyperanchor in Claude"])
        waitFor(app.staticTexts["How to connect"])
    }

    // MARK: Agent

    /// Whether the app shows the Agent (`Features.agent` in the app): off for now, so its checks wait for it.
    private static let agentInApp = false
    private func skipUnlessAgent() throws {
        try XCTSkipUnless(Self.agentInApp, "The Agent is off in the app for now (Features.agent).")
    }

    /// A text on screen that starts with `start`.
    private func text(startingWith start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// The Agent page from the side panel or the sidebar: the morning goes through the day; the question is answered and
    /// becomes things to ask, one ticked off; a task given to the agent comes back as a draft; its settings open from the
    /// bar.
    func testAgentGoesThroughTheDay() throws {
        try skipUnlessAgent()
        app.launch()
        page("agent").tap()
        waitForTitle("Agent")
        waitFor(text(startingWith: "Let the agent start your day"))
        button("agent.go").tap()
        waitFor(text(startingWith: "This morning the agent started 2 of your 5 tasks"), 15)
        // The question waits open, with its field.
        let answer = app.textFields["agent.answer"]
        waitFor(answer)
        answer.tap()
        answer.typeText("The trip in May")
        button("agent.answer.send").tap()
        waitFor(app.buttons["Tick off: The trip in May?"], 10)
        app.buttons["Tick off: The trip in May?"].tap()
        XCTAssertTrue(app.buttons["Tick off: The trip in May?"].isSelected)
        // A task given to the agent: added to the day, and its draft opens.
        let give = app.textFields["agent.give"]
        waitFor(give)
        give.tap()
        give.typeText("Email Priya about the launch\n")
        waitFor(app.descendants(matching: .any)["agent.text"], 10)
        waitFor(button("agent.copy"))
        // Every letter of it, the last one too.
        XCTAssertTrue(button("Mark “Email Priya about the launch” as done").exists)
        // Its settings, from the bar (iPhone: back at the top, where the bar's second row is).
        if !pad { app.scrollViews["agent.page"].swipeDown(velocity: .fast) }
        button("agent.settings").tap()
        waitFor(app.switches["agent.settings.auto"])
        XCTAssertEqual(app.switches["agent.settings.auto"].value as? String, "1")
        button("agent.settings.close").tap()
        XCTAssertTrue(app.switches["agent.settings.auto"].waitForNonExistence(timeout: Self.patience))
        // The parts it suggests become the task's own: Split, then ticked off as in Tasks.
        app.buttons.matching(NSPredicate(format: "identifier == 'agent.row' AND label BEGINSWITH 'Review the design feedback'")).firstMatch.tap()
        button("agent.split").tap()
        waitFor(app.staticTexts["Split into 4 parts"])
        let part = app.buttons.matching(identifier: "agent.part").firstMatch
        waitFor(part)
        part.tap()
        waitFor(app.staticTexts.matching(NSPredicate(format: "identifier == 'agent.label' AND label == '1 of 4'")).firstMatch)
    }

    /// The AI not allowed: the morning asks first, and Allow starts it.
    func testAgentAsksBeforeTheAI() throws {
        try skipUnlessAgent()
        app.launchArguments += ["-aiConsent", "no", "-tab", "agent"]
        app.launch()
        waitForTitle("Agent")
        button("agent.go").tap()
        waitFor(app.staticTexts["Allow AI features?"])
        button("ai.allow").tap()
        waitFor(text(startingWith: "This morning the agent"), 15)
    }

    /// Too few of today's tokens for a morning: the button is off, and the page says when the agent is back.
    func testAgentOutOfTokens() throws {
        try skipUnlessAgent()
        app.launchArguments += ["-tab", "agent", "-aiLeft", "500"]
        app.launch()
        waitForTitle("Agent")
        waitFor(text(startingWith: "Not enough AI tokens left today."))
        XCTAssertFalse(button("agent.go").isEnabled)
        waitFor(app.staticTexts["agent.tokens"].exists ? app.staticTexts["agent.tokens"] : app.descendants(matching: .any)["agent.tokens"])
    }

    // MARK: Goals

    /// A card of a goal in progress, or a tile of one reached, by its title.
    private func goal(_ kind: String, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", kind, title)).firstMatch
    }

    /// Opens a card or a tile (iPhone: the row swipes along to a card further on; the page up to a tile below).
    private func openGoal(_ element: XCUIElement) {
        waitFor(element)
        // Wholly on screen (a card of the row further on, a tile under the page's foot, are not).
        let screen = app.windows.firstMatch.frame
        for _ in 0..<4 where !screen.contains(element.frame) {
            let row = app.scrollViews["goals.row"].firstMatch
            if element.identifier == "goals.tile" { app.swipeUp() } else if element.frame.minX < 0 { row.swipeRight() } else { row.swipeLeft() }
            sleep(1)
        }
        element.tap()
        waitFor(button("goal.close"))
    }

    /// The bar's More, then Mark as reached or Mark as not reached.
    private func mark(_ action: String) {
        button("goal.more").tap()
        button(action).tap()
    }

    /// Close leaves a goal at once when nothing was written, and asks first when something was; a swipe that sets off up
    /// or down on the deadline's line scrolls the page and leaves the deadline as it is.
    func testLeavingAGoalAsksOnlyWhenSomethingWasWritten() {
        let title = "Half-marathon in April"
        app.launchArguments += ["-tab", "goals"]
        app.launch()
        openGoal(goal("goals.card", title))
        let line = app.descendants(matching: .any)["goal.byWhen"].firstMatch
        waitFor(line)
        let due = line.value as? String
        let from = line.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 6, dy: -160)))
        XCTAssertEqual(line.value as? String, due, "a scroll that starts on the line changes nothing")
        button("goal.close").tap()
        XCTAssertTrue(button("goal.close").waitForNonExistence(timeout: Self.patience), "nothing was written: it closes at once")

        openGoal(goal("goals.card", title))
        let notes = app.descendants(matching: .any)["goal.notes"].firstMatch
        waitFor(notes)
        notes.tap()
        app.typeText("With friends")
        button("goal.close").tap()
        waitFor(button("Discard changes"))
        button("Discard changes").tap()
        XCTAssertTrue(button("goal.close").waitForNonExistence(timeout: Self.patience))
    }

    /// The goals in progress on the grid (or the row), the ones reached on the shelf under it; New goal in the bar; a
    /// goal reached goes from its card to a tile, a tile opens its goal, and Mark as not reached brings the card back;
    /// past a row of them, Show all and Show less.
    func testGoalsInProgressAndReachedOnTheShelf() {
        app.launchArguments += ["-tab", "goals"]
        app.launch()
        waitFor(goal("goals.card", "Half-marathon in April"))
        XCTAssertEqual(app.buttons.matching(identifier: "goals.card").count, 3)
        XCTAssertTrue(goal("goals.tile", "Read 12 books this year").exists, "the goal reached is on the shelf")
        XCTAssertFalse(button("goals.new").exists, "no empty card while goals are in progress")

        // New goal, from the bar.
        button("goals.newGoal").tap()
        waitFor(app.navigationBars["New goal"])
        app.typeText("Learn to swim a kilometre")
        button("goal.save").tap()
        waitFor(goal("goals.card", "Learn to swim a kilometre"))
        XCTAssertEqual(app.buttons.matching(identifier: "goals.card").count, 4)

        // Reached: from the grid to the shelf.
        openGoal(goal("goals.card", "Portfolio site"))
        mark("Mark as reached")
        waitFor(goal("goals.tile", "Portfolio site"), 6)
        XCTAssertFalse(goal("goals.card", "Portfolio site").exists)

        // A tile opens its goal; not reached brings its card back.
        openGoal(goal("goals.tile", "Portfolio site"))
        mark("Mark as not reached")
        waitFor(goal("goals.card", "Portfolio site"), 6)
        XCTAssertFalse(goal("goals.tile", "Portfolio site").exists)

        // Four reached: more than a row of the shelf (three on iPhone; a row of the grid's columns on iPad).
        for title in ["Portfolio site", "Speak Polish at the market", "Learn to swim a kilometre"] {
            openGoal(goal("goals.card", title))
            mark("Mark as reached")
            waitFor(goal("goals.tile", title), 6)
        }
        let shown = app.buttons.matching(identifier: "goals.tile").count
        XCTAssertLessThan(shown, 4)
        // Once the last tile has landed.
        sleep(1)
        button("goals.showAll").tap()
        XCTAssertTrue(goal("goals.tile", "Read 12 books this year").waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(identifier: "goals.tile").count, 4)
        XCTAssertTrue(button("Show less").exists)
        button("goals.showAll").tap()
        XCTAssertTrue(goal("goals.tile", "Read 12 books this year").waitForNonExistence(timeout: Self.patience))
    }
}
