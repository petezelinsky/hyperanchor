import XCTest

/// The main flows, against the in-memory demo backend (`-uitest`): signing in; the bar (the view switch, the arrows,
/// the way back, the month to pick a day from); the pages from the row at the foot (iPhone) or the sidebar (iPad);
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

    /// Waits for a row to be there and within reach: on a busy Mac the list may still be moving up. (Its box is never "hittable" to a
    /// test on iOS 27, though a finger and VoiceOver find it: ask about the row's words.)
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

    /// The page's name on top — on iPad with its date ("Today, Thursday, October 22") — once it starts with `title`.
    private func waitForTitle(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'bar.title', 'page.name'} AND label BEGINSWITH %@", title)).firstMatch
        waitFor(match, file: file, line: line)
    }

    /// The month running now, as the page of it is named.
    private var thisMonth: String { pad ? "October" : "This month" }

    /// Day, Week or Month: a segment of iPad's bar, or a line of the menu under the page's name on iPhone.
    private func show(_ view: String) {
        guard !pad else { return segment(view).tap() }
        button("page.name").tap()
        waitFor(button(view))
        button(view).tap()
    }

    /// A segment of iPad's bar (Day / Week / Month, or Analytics' periods).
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

    /// iPad lists the pages in the sidebar; iPhone has them in a row at the foot, the Roadmap beside the goals' own name.
    private func page(_ name: String) -> XCUIElement {
        guard !pad, name == "roadmap" else { return button("page.\(name)") }
        button("page.goals").tap()
        waitForTitle("Goals")
        return button("goals.roadmap")
    }

    /// iPhone: from its card on the person's own page; iPad: the account's panel has the line.
    private func openSettings() {
        if pad {
            button("account").tap()
            button("settings").tap()
        } else {
            page("analytics").tap()
            button("profile.settings").tap()
        }
        waitFor(app.navigationBars["Settings"])
    }

    /// A long press on a row, and one line after another of its menu (what is needed once in a while is one level in, under More).
    private func pick(_ lines: String..., from row: XCUIElement) {
        OpenMenu.act {
            row.press(forDuration: 1.0)
            for line in lines {
                waitInSight(button(line))
                button(line).tap()
            }
        }
    }

    /// Into Focus: iPad has it in the bar; on iPhone it starts from a task that is opened.
    private func startFocus(from task: String = "Review the design feedback") {
        guard !pad else { return button("focus").tap() }
        let row = button("task.\(task)")
        waitInSight(row)
        row.tap()
        waitInSight(button("task.focus"))
        button("task.focus").tap()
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
        show("Week")
        waitForTitle("This week")
        button("Next week").tap()
        waitForTitle("Next week")
        button("bar.back").tap()
        waitForTitle("This week")
        show("Month")
        waitForTitle(thisMonth)
        show("Day")
        waitForTitle("Today")
        button("Next day").tap()
        waitForTitle("Tomorrow")
        button("bar.back").tap()
        waitForTitle("Today")
        XCTAssertFalse(button("bar.back").exists)
    }

    func testPickADayFromTheTitle() {
        app.launch()
        button(pad ? "bar.title" : "bar.dates").tap()
        let saturday = button("day.2026-10-24")
        waitFor(saturday)
        saturday.tap()
        waitForTitle("Saturday")
        XCTAssertFalse(saturday.exists)
    }

    /// iPhone: the pages in a row at the foot. Each is as it was left, and its sign, tapped again, goes back to where it begins.
    func testThePhonesRowOfPages() throws {
        try XCTSkipIf(pad, "iPad has the sidebar")
        app.launch()
        waitForTitle("Today")
        XCTAssertTrue(page("tasks").isSelected)
        button("Next day").tap()
        waitForTitle("Tomorrow")
        page("goals").tap()
        waitForTitle("Goals")
        page("agent").tap()
        waitForTitle("Agent")
        page("tasks").tap()
        waitForTitle("Tomorrow")
        page("tasks").tap()
        waitForTitle("Today")
        // The account is on the person's own page.
        openSettings()
    }

    func testThePagesAndAnalytics() {
        app.launch()
        page("analytics").tap()
        if pad {
            waitForTitle("Analytics")
            segment("Month").tap()
            waitForTitle("Analytics, October 2026")
        } else {
            // The week's card opens all of it, by the week, the month or the year.
            waitForTitle("Profile")
            button("profile.analytics").tap()
            waitFor(app.navigationBars["Analytics"])
            button("This week").tap()
            button("Month").tap()
            waitFor(button("This month"))
            app.navigationBars["Analytics"].buttons["Close"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Analytics"].waitForNonExistence(timeout: Self.patience))
        }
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
        let week = app.descendants(matching: .any)["settings.weekStart"].firstMatch
        week.tap()
        button("Sunday").tap()
        wait(for: "The week begins on Sunday") { "\(week.label) \(week.value as? String ?? "")".contains("Sunday") }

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

    /// A big task in parts (the sample's "Launch the new website", 1 of 4 done): closed it is one line, opened its parts are there.
    /// A tap on a part's box ticks it, the last part ticks the task itself, and a part's words are edited on the picked task.
    /// The AI's offer shows beside another big task's words.
    func testABigTaskInParts() {
        app.launch()
        waitForTitle("Today")
        // (The row is tapped on its words' start: in its middle, on a wide iPhone, sits the "2 of 4" chip that folds the parts.)
        waitInSight(button("task.Launch the new website"))
        let website = button("task.Launch the new website").coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        website.tap()
        let photos = button("Mark “Pick the photos” as done")
        waitInSight(photos)
        photos.tap()
        waitFor(button("Mark “Pick the photos” as open"))
        // On the picked task a part's words are a field away; cleared words take the part out ("Part removed").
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
        // The last part done: the task ticked itself, and joins Done.
        waitForDone("Launch the new website")
        // The AI's offer, beside the words of a big task in one piece.
        let about = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Write the about page, Split into 4 parts: an AI idea")).firstMatch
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
        if !pad { page("tasks").tap() }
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

    // MARK: Roadmap

    private var panel: XCUIElement { app.descendants(matching: .any)["roadmap.panel"].firstMatch }

    /// The goal open in the panel, once it is that one.
    private func waitForGoal(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'roadmap.panel.title' AND label == %@", name)).firstMatch
        waitFor(title, file: file, line: line)
    }

    /// Something in the panel, scrolled to if need be (on iPhone the first pull brings the sheet up).
    private func inPanel(_ id: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = button(id)
        for _ in 0..<6 where !(element.exists && element.isHittable) { panel.swipeUp(velocity: .slow) }
        waitInSight(element, file: file, line: line)
        return element
    }

    private func waitForToast(_ start: String, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch, file: file, line: line)
    }

    /// The Roadmap's keys, as on the web: + comes nearer, 0 shows all of it from afar; ↑ opens the goal you are on the way to
    /// (as Return does), then goes on to the next one, and ↓ back. (Return, and Esc, which closes the panel: sent from a test
    /// they never reach the app as a key press.)
    func testRoadmapKeysOnIPad() throws {
        try XCTSkipUnless(pad, "A hardware keyboard's keys: iPad.")
        app.launch()
        waitForTitle("Today")
        app.typeKey("r", modifierFlags: [])
        let further = button("roadmap.zoomOut")
        waitFor(further)
        XCTAssertFalse(further.isEnabled, "It opens from afar.")
        app.typeKey("=", modifierFlags: [])
        wait(for: "Nearer") { further.isEnabled }
        app.typeKey("0", modifierFlags: [])
        wait(for: "All of it again") { !further.isEnabled }
        app.typeKey(.upArrow, modifierFlags: [])
        waitForGoal("Half-marathon in April")
        app.typeKey(.upArrow, modifierFlags: [])
        waitForGoal("Speak Polish at the market")
        app.typeKey(.downArrow, modifierFlags: [])
        waitForGoal("Half-marathon in April")
    }

    /// On the road: the next step's ring ticks it off and the one after it is next, until Undo; nearer, the steps stand on the
    /// road, and a tap on one opens its goal at it.
    func testRoadmapStepsOnTheRoad() {
        app.launchArguments += ["-tab", "roadmap"]
        app.launch()
        let next = button("roadmap.next")
        waitFor(next)
        XCTAssertTrue(next.label.hasPrefix("Long run, 12 km"), next.label)
        button("Mark “Long run, 12 km” as done").tap()
        waitForToast("“Long run, 12 km” is done")
        wait(for: "Another step is next") { next.exists && !next.label.hasPrefix("Long run, 12 km") }
        button("Undo").tap()
        wait(for: "It is next again") { next.exists && next.label.hasPrefix("Long run, 12 km") }

        button("roadmap.zoomIn").tap()
        let step = app.buttons.matching(NSPredicate(format: "identifier == 'roadmap.step' AND label BEGINSWITH 'Sign up for the April race'")).firstMatch
        waitInSight(step)
        step.tap()
        waitFor(panel)
        // It stands open among its goal's steps, with the other days it could be done on.
        waitInSight(button("Open in Tasks"))
        button("roadmap.panel.close").tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: Self.patience))
    }

    /// The next step opens its goal; there, Claude's steps for where the plan runs out and the step round an obstacle become
    /// tasks (one toast each, with Undo), and an obstacle that isn't the person's comes off the map.
    func testRoadmapGoalStepsAndObstacles() {
        app.launchArguments += ["-tab", "roadmap"]
        app.launch()
        let next = button("roadmap.next")
        waitFor(next)
        next.tap()
        waitFor(panel)
        waitForGoal("Half-marathon in April")

        // What is in the way is a closed line each. The first isn't the person's: opened, it comes off the map (and the panel).
        let first = inPanel("Shin splints from a jump in distance")
        first.tap()
        inPanel("roadmap.panel.notAnObstacle").tap()
        waitForToast("Obstacle removed")
        XCTAssertTrue(first.waitForNonExistence(timeout: Self.patience))

        // The way round the next one becomes a task: it is planned now.
        let nerves = inPanel("Race-week nerves")
        nerves.tap()
        inPanel("roadmap.panel.remedy").tap()
        waitForToast("Added")
        wait(for: "A step is planned for it") { (nerves.value as? String)?.contains("A step is planned for it") == true }

        // Where the plan runs out, Claude suggests a few steps; taken, they are tasks.
        inPanel("roadmap.panel.plan").tap()
        let take = button("roadmap.panel.take")
        waitInSight(take)
        take.tap()
        waitForToast("Added 3 steps")
        XCTAssertTrue(take.waitForNonExistence(timeout: Self.patience))
    }

    /// Allowed before the app's question spoke of the obstacles, the AI asks about them on the Roadmap, once; Not now turns
    /// them off and leaves the rest as it is.
    func testTheObstaclesAreAskedAboutOnce() {
        app.launchArguments += ["-aiConsent", "early", "-tab", "roadmap"]
        app.launch()
        waitFor(app.staticTexts["Mark obstacles on the Roadmap?"])
        waitInSight(button("Not now"))
        button("Not now").tap()
        XCTAssertTrue(app.staticTexts["Mark obstacles on the Roadmap?"].waitForNonExistence(timeout: Self.patience))
        page("goals").tap()
        waitForTitle("Goals")
        page("roadmap").tap()
        waitFor(button("roadmap.next"))
        XCTAssertFalse(app.staticTexts["Mark obstacles on the Roadmap?"].waitForExistence(timeout: 3))
        openSettings()
        XCTAssertEqual(app.switches["settings.ai"].value as? String, "1")
        XCTAssertEqual(app.switches["settings.obstacles"].value as? String, "0")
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
        // The day's count, in iPad's bar.
        if pad { waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'bar.count' AND label == '3 of 10 done'")).firstMatch) }
        // Ticked, it joins Done under the list, which opens at a tap.
        let done = button("fold.done"), reopen = button("Mark “Buy oat milk” as open")
        wait(for: "It joins Done") { done.exists && done.label.hasPrefix("Done, 3") }
        bringIntoReach(done)
        done.tap()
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
        // While a task is being written, the row of pages lies under the keyboard.
        let pages = page("goals")
        wait(for: "The pages step aside") { !pages.isHittable }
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
        // Return with nothing written: the keyboard goes, and the pages are back.
        app.typeText("\n")
        waitInSight(pages)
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
            let added = button("task.Task number \(n)")
            waitInSight(added)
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
        waitFor(box)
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
        waitInSight(button("task.Call Mom"))
        pick("More", "Split into parts", from: button("task.Call Mom"))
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
        // (Closed, the task is one line again.)
        waitInSight(button("task.Call Mom"))
        button("task.Call Mom").tap()
        waitFor(button("Mark “Write it down” as done"))
        XCTAssertFalse(part.exists)
        waitInSight(composer)

        show("Week")
        waitForTitle("This week")
        waitFor(composer)
        composer.tap()
        app.typeText("Water the plants\n")
        let added = button("Mark “Water the plants” as done")
        waitInSight(added)
        assertEmpty(composer)
        app.typeText("\n")
        waitInSight(page("goals"))
        show("Month")
        waitForTitle(thisMonth)
        composer.tap()
        app.typeText("Post the letter\n")
        let posted = button("task.Post the letter")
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
        show("Week")
        waitForTitle("This week")
        XCTAssertEqual(field.value as? String, "Dentist")
        show("Month")
        waitForTitle(thisMonth)
        XCTAssertEqual(field.value as? String, "Dentist")
        // (the pages' row lies under the keyboard)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        waitInSight(page("analytics"))
        page("analytics").tap()
        waitForTitle("Profile")
        page("tasks").tap()
        waitForTitle(thisMonth)
        XCTAssertEqual(field.value as? String, "Dentist")
        show("Day")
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
        show("Week")
        waitForTitle("This week")
        waitFor(button("Mark “Dentist” as done"))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "New task on Thursday")).firstMatch.tap()
        waitFor(composer)
        composer.typeText("Plumber")
        show("Day")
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
        show("Week")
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

    /// A task that was ticked joins Done under the list, which opens at a tap.
    private func waitForDone(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = button("Mark “\(title)” as open"), fold = button("fold.done")
        for _ in 0..<3 where !row.waitForExistence(timeout: 2) {
            bringIntoReach(fold, file: file, line: line)
            fold.tap()
        }
        waitFor(row, file: file, line: line)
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
        show("Week")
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
        show("Month")
        waitForTitle(thisMonth)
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
        show("Month")
        waitForTitle(thisMonth)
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
        pick("Delete", from: row)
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
        pick("Tomorrow", from: row)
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
        pick("More", "Goal", from: row)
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
        startFocus()
        waitFor(button("focus.done"))
        button("focus.exit").tap()
        waitForTitle("Today")
    }

    /// A tap on the clock in the bar opens the timer: a finger pulls the length up or down in steps of five minutes, a tap on the number
    /// writes one's own, Start begins the round, and while it runs the same tap shows what is left and stops it.
    func testFocusTimerOfAnyLength() {
        app.launch()
        startFocus()
        button("focus.timer").tap()
        let length = app.descendants(matching: .any)["focus.length"].firstMatch
        waitFor(length)
        XCTAssertEqual(length.value as? String, "25 minutes")
        sleep(1)
        // The same wheel as a goal's days: pushed along, and a tap on the number writes one's own.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: length.frame.midY)).tap()
        let own = app.textFields["focus.own"]
        waitFor(own)
        own.typeText("37")
        button("focus.length.done").tap()
        waitFor(length)
        XCTAssertEqual(length.value as? String, "37 minutes")
        button("focus.timer.start").tap()
        waitFor(button("focus.done"))
        XCTAssertEqual(button("focus.timer").label, "Timer, 37 minutes left")
        button("focus.timer").tap()
        button("focus.timer.longer").tap()
        XCTAssertEqual(button("focus.timer").label, "Timer, 42 minutes left")
        button("focus.timer.stop").tap()
        waitFor(button("focus.done"))
        XCTAssertEqual(button("focus.timer").label, "Set the timer")
        // The length used last is there again, and the cross leaves the timer, not focus.
        button("focus.timer").tap()
        XCTAssertEqual(length.value as? String, "37 minutes")
        button("focus.exit").tap()
        waitFor(button("focus.done"))
    }

    /// A task ticked by mistake comes back without leaving: the last action is undone in focus as on the page. The message
    /// that says so (in large text, so its words wrap) lies within the screen, clear of Later and Done.
    func testFocusTakesATickBack() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        startFocus()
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
        // At the foot, under the card and its buttons.
        XCTAssertGreaterThan(message.frame.minY, button("focus.done").frame.maxY)
        XCTAssertLessThan(message.frame.maxY, app.frame.maxY)
        wait(for: [expectation(for: NSPredicate(format: "label == %@", first), evaluatedWith: box)], timeout: 5)
        button("focus.exit").tap()
        waitForTitle("Today")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'done in focus.'")).firstMatch.exists, "nothing stayed done")
    }

    /// The last task done: the closing words, the way back at the foot, and how many were done said on the page.
    func testFocusToTheLastOne() {
        app.launch()
        startFocus()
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
        XCTAssertFalse(button("task.Call Mom").isHittable, "the page behind it is out of reach")
        waitFor(speakLine("3 tasks in your list"), 30)
        button("speak.done").tap()
        waitFor(toast("Added 3 tasks for tomorrow"), 30)
        waitFor(button("toast.action"))
        XCTAssertFalse(button("speak.cancel").exists, "the screen has gone by itself")
        let dentist = button("task.Call the dentist about the crown")
        waitInSight(dentist)
        XCTAssertLessThan(dentist.frame.minY, button("task.Call Mom").frame.minY, "what was said comes first")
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

    // MARK: The AI question

    /// `-aiConsent ask`: the question comes up as the app opens, and Not now keeps the AI off: a task being written gets
    /// no size guess.
    func testNotNowKeepsTheAIOff() {
        app.launchArguments += ["-aiConsent", "ask"]
        app.launch()
        let question = app.staticTexts["Allow AI features?"]
        waitFor(question, 10)
        waitInSight(button("Not now"))
        button("Not now").tap()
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
        XCTAssertFalse(button("Allow").exists)
        button("speak").tap()
        waitFor(app.staticTexts["Allow AI features?"])
        waitInSight(button("Allow"))
        button("Allow").tap()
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
        waitInSight(button("Allow"))
        button("Allow").tap()
        waitFor(sizes)
        XCTAssertTrue(app.switches["settings.obstacles"].exists)
        XCTAssertEqual(ai.value as? String, "1")
        ai.tap()
        XCTAssertTrue(sizes.waitForNonExistence(timeout: Self.patience))
        XCTAssertFalse(app.switches["settings.obstacles"].exists)
        XCTAssertFalse(app.staticTexts["Allow AI features?"].exists)
    }

    /// Settings → Hyperanchor in Claude: the apps connected, and Disconnect taking one off at once.
    func testDisconnectingAppsFromClaude() {
        app.launchArguments += ["-connected", "claude,cursor"]
        app.launch()
        openSettings()
        button("settings.claude").tap()
        waitFor(app.staticTexts["Hyperanchor is connected to your AI chat"])
        XCTAssertFalse(app.staticTexts["How to connect"].exists)
        button("Disconnect Cursor").tap()
        XCTAssertTrue(app.buttons["Disconnect Cursor"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Hyperanchor is connected to your AI chat"].exists)
        button("Disconnect Claude").tap()
        waitFor(app.staticTexts["Use Hyperanchor in your AI chat"])
        waitFor(app.staticTexts["How to connect"])
    }

    // MARK: Agent

    /// A text on screen that starts with `start`.
    private func text(startingWith start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// The Agent speaks first: what it noticed, and what it would do. Said yes to, it is done there and then; Not now lets it go, and
    /// with nothing more to say it offers to look deeper.
    func testAgentNoticesByItself() {
        app.launch()
        waitForTitle("Today")
        page("agent").tap()
        waitForTitle("Agent")
        let take = button("agent.take"), notNow = button("agent.notNow")
        waitInSight(take)
        take.tap()
        waitFor(button("toast.action"))
        let deeper = button("What am I missing?")
        for _ in 0..<12 where !deeper.exists {
            if notNow.waitForExistence(timeout: 3), notNow.isHittable { notNow.tap() }
            _ = deeper.waitForExistence(timeout: 1.5)
        }
        waitFor(deeper)
        wait(for: "Nothing is left to answer") { !(notNow.exists && notNow.isHittable) }
    }

    /// Asked for a plan, it offers tasks: one is left out with a tap, the rest are added, and one Undo takes them back.
    func testAgentPlansWhatItIsAsked() {
        app.launch()
        page("agent").tap()
        let field = app.descendants(matching: .any)["agent.field"].firstMatch
        waitInSight(field)
        field.tap()
        app.typeText("Plan tomorrow")
        button("agent.send").tap()
        let offers = app.buttons.matching(identifier: "agent.offer")
        waitFor(offers.firstMatch, 30)
        let add = button("agent.add")
        waitInSight(add)
        let count = offers.count
        offers.firstMatch.tap()
        add.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: Self.patience))
        XCTAssertGreaterThan(count, 1)
        waitInSight(button("agent.undo"))
        button("agent.undo").tap()
    }

    /// The AI not allowed: a wish that needs it asks first.
    func testAgentAsksBeforeTheAI() {
        app.launchArguments += ["-aiConsent", "no", "-tab", "agent"]
        app.launch()
        waitForTitle("Agent")
        let field = app.descendants(matching: .any)["agent.field"].firstMatch
        waitInSight(field)
        field.tap()
        app.typeText("Find time for a trip to the sea")
        button("agent.send").tap()
        waitFor(app.staticTexts["Allow AI features?"])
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
            let row = app.descendants(matching: .any)["goals.row"].firstMatch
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

    /// The bar's More, then Edit.
    private func editGoal() {
        mark("Edit")
        waitFor(app.navigationBars["Edit goal"])
    }

    /// A goal opens to be looked at: nothing of it changes until Edit is picked. Cancel leaves the editing at once when nothing was
    /// written, and asks first when something was; Save keeps it, and the goal is there again. A swipe that sets off up or down on the
    /// deadline's line scrolls the page and leaves the deadline as it is.
    func testAGoalIsEditedOnlyAfterEdit() {
        let title = "Half-marathon in April"
        func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        app.launchArguments += ["-tab", "goals"]
        app.launch()
        openGoal(goal("goals.card", title))
        for field in ["goal.title", "goal.notes", "goal.byWhen", "goal.save"] { XCTAssertFalse(any(field).exists, "\(field): it is there to be looked at") }

        editGoal()
        let line = any("goal.byWhen")
        waitFor(line)
        let due = line.value as? String
        let from = line.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 6, dy: -160)))
        XCTAssertEqual(line.value as? String, due, "a scroll that starts on the line changes nothing")
        button("goal.cancel").tap()
        waitFor(button("goal.close"))
        XCTAssertFalse(any("goal.notes").exists, "nothing was written: it is there to be looked at again")

        editGoal()
        waitFor(any("goal.notes"))
        any("goal.notes").tap()
        app.typeText(" With friends")
        button("goal.cancel").tap()
        waitFor(button("Discard changes"))
        button("Discard changes").tap()
        waitFor(button("goal.close"))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'With friends'")).firstMatch.exists)

        editGoal()
        waitFor(any("goal.title"))
        any("goal.title").tap()
        app.typeText(" again")
        button("goal.save").tap()
        waitFor(button("goal.close"))
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'again'")).firstMatch)
        button("goal.close").tap()
        XCTAssertTrue(button("goal.close").waitForNonExistence(timeout: Self.patience), "it closes at once")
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

        // Four reached: more than a row of the grid's columns on iPad, which has the rest under Show all; iPhone has them all in one row.
        for title in ["Portfolio site", "Speak Polish at the market", "Learn to swim a kilometre"] {
            openGoal(goal("goals.card", title))
            mark("Mark as reached")
            waitFor(goal("goals.tile", title), 6)
        }
        guard pad else {
            XCTAssertFalse(button("goals.showAll").exists)
            return XCTAssertEqual(app.buttons.matching(identifier: "goals.tile").count, 4)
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
