import XCTest

/// Not a check of behavior: walks through the Goals page — the cards in progress and the shelf of goals reached, a goal
/// open with its menu and calendar, a step taken, a goal reached, a new goal, the page offline and with no goals — and
/// attaches a screenshot of each, in light and dark, for design review. Skipped unless asked for:
///   TEST_RUNNER_SCREENSHOTS=1 xcodebuild test … -only-testing:HyperanchorUITests/GoalsTour -resultBundlePath Goals.xcresult
///   xcrun xcresulttool export attachments --path Goals.xcresult --output-path Screenshots
@MainActor
final class GoalsTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"
    private var extra: [String] = []
    private let run = "Half-marathon in April"

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCREENSHOTS"] != nil, "Set TEST_RUNNER_SCREENSHOTS=1 to take screenshots.")
        continueAfterFailure = true
    }

    func testLight() { tour("light") }
    func testDark() { tour("dark") }

    /// The largest text the cards follow (XXL); the open goal keeps growing with it.
    func testLargeText() {
        appearance = "light"
        extra = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"]
        launch()
        snap("30 Goals, XXL")
        open(run)
        snap("31 Goal, XXL")
        app.swipeUp()
        snap("32 Goal, XXL, scrolled")
    }

    /// Four goals reached: the shelf shows a row of the latest (three on iPhone), Show all the rest.
    func testReachedPile() {
        appearance = "light"
        launch()
        reach(run)
        create("Learn to swim a kilometre")
        reach("Learn to swim a kilometre")
        create("Bake a loaf of sourdough")
        reach("Bake a loaf of sourdough")
        snap("40 Four reached")
        app.buttons["goals.showAll"].firstMatch.tap()
        app.swipeUp()
        snap("41 All reached")
        open("Read 12 books this year")
        snap("42 A goal reached, open")
    }

    /// Eight goals in the works: every card still within a finger's reach.
    func testManyGoals() {
        appearance = "light"
        launch()
        for title in ["Learn to swim a kilometre", "Bake a loaf of sourdough", "Read Anna Karenina", "Plant a herb garden", "Sleep by eleven"] {
            create(title)
        }
        snap("50 Eight goals")
        app.swipeUp()
        snap("51 Eight goals, scrolled")
    }

    /// A hardware keyboard on iPad, the keys of the web's Goals: ← → ↑ ↓ go through the cards and on to the tiles (the
    /// one the keyboard is on lifts), Space (or ↵) opens it, ↓ in it what was done, N a new goal; the app's own keys
    /// stand aside while a goal is open. (Return and Esc sent from a test never reach the app as key presses, so ↵, Esc
    /// and ⌘↵ aren't checked here.)
    func testKeys() {
        guard pad else { return }
        appearance = "light"
        launch()
        app.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
        sleep(1)
        snap("70 Keys, the second card")
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        sleep(1)
        snap("71 Keys, down to the shelf")
        app.typeKey(XCUIKeyboardKey.space, modifierFlags: [])
        XCTAssertTrue(app.buttons["goal.close"].waitForExistence(timeout: 3), "Space opens the goal")
        sleep(1)
        snap("72 Keys, goal open")
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        snap("72b Keys, what was done")
        app.typeKey("d", modifierFlags: [])
        sleep(1)
        XCTAssertTrue(app.buttons["goal.close"].exists, "D doesn't take the page away from a goal open")
        app.buttons["goal.close"].firstMatch.tap()
        sleep(1)
        app.typeKey("n", modifierFlags: [])
        XCTAssertTrue(app.navigationBars["New goal"].waitForExistence(timeout: 3), "N writes a new goal")
        sleep(1)
        snap("73 Keys, new goal")
    }

    /// iPad on its side: more cards to a row.
    func testLandscape() {
        guard pad else { return }
        appearance = "light"
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        launch()
        snap("60 Goals, landscape")
        open(run)
        snap("61 Goal, landscape")
        launch()
        for title in ["Learn to swim a kilometre", "Bake a loaf of sourdough", "Read Anna Karenina", "Plant a herb garden", "Sleep by eleven"] {
            create(title)
        }
        snap("62 Eight goals, landscape")
    }

    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func tour(_ appearance: String) {
        self.appearance = appearance

        launch()
        snap("01 Goals")
        // iPhone: the next card along the row. iPad: the page to its foot.
        if pad { app.swipeUp() } else { card(run).swipeLeft() }
        snap("02 Another goal")

        launch()
        open(run)
        snap("03 Goal")
        app.swipeUp()
        snap("04 Goal, scrolled")
        app.swipeUp()
        snap("05 Goal, scrolled to the end")

        launch()
        open(run)
        app.buttons["goal.more"].firstMatch.tap()
        snap("06 Goal menu")
        app.buttons["Delete goal"].firstMatch.tap()
        snap("07 Delete this goal")
        // iOS 26 shows the question beside the button, without Cancel: a tap elsewhere is the cancel.
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists { cancel.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)).tap() }
        sleep(1)

        app.buttons["goal.calendar"].firstMatch.tap()
        snap("08 Pick a day")
        let day = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "April 16", "16 April")).firstMatch
        if day.waitForExistence(timeout: 3) { day.tap() }
        snap("09 A day picked")

        let step = app.buttons["Add “Easy 4 km before breakfast” to Tasks"].firstMatch
        if step.waitForExistence(timeout: 3) { step.press(forDuration: 0.1) }
        snap("10 Step taken")
        app.swipeUp()
        let own = app.textFields["goal.step"].firstMatch
        if own.waitForExistence(timeout: 3) {
            own.press(forDuration: 0.1)
            own.typeText("Buy running socks")
            snap("11 Writing a step")
            own.typeText("\n")
            snap("12 Step written")
        }

        launch()
        open(run)
        app.buttons["goal.more"].firstMatch.tap()
        app.buttons["Mark as reached"].firstMatch.tap()
        usleep(600_000)
        snap("13 Reaching", settle: false)
        usleep(800_000)
        snap("13b On its way to the shelf", settle: false)
        sleep(2)
        snap("14 Reached")
        open(run)
        app.buttons["goal.more"].firstMatch.tap()
        app.buttons["Mark as not reached"].firstMatch.tap()
        usleep(900_000)
        snap("14b Coming back", settle: false)
        sleep(2)
        snap("14c Back on the grid")

        newGoal()
        snap("15 New goal")
        app.typeText("Learn to swim a kilometre")
        snap("16 New goal, written")
        app.buttons["goal.save"].firstMatch.tap()
        sleep(1)
        snap("17 New goal kept")

        launch()
        open(run, toDone: true)
        snap("18 Goal from its weeks")

        launch("-offline")
        snap("19 Offline")

        launch()
        for title in ["Read 12 books this year", run, "Portfolio site", "Speak Polish at the market"] { delete(title) }
        snap("20 No goals")
    }

    // MARK: Moves

    private func card(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// iPhone: swipes the row along until the card is on screen; a tile below, the page up.
    private func show(_ element: XCUIElement) {
        // Wholly on screen (a card of the row further on, a tile under the page's foot, are not).
        let screen = app.windows.firstMatch.frame
        for _ in 0..<5 where !screen.contains(element.frame) {
            let row = app.scrollViews["goals.row"].firstMatch
            if element.identifier == "goals.tile" { app.swipeUp() } else if element.frame.minX < 0 { row.swipeRight() } else { row.swipeLeft() }
            sleep(1)
        }
    }

    private func open(_ title: String, toDone: Bool = false) {
        let card = card(title)
        guard card.waitForExistence(timeout: 4) else { return }
        show(card)
        if toDone {
            // Its weeks, at the foot of the card.
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).press(forDuration: 0.1)
        } else {
            card.press(forDuration: 0.1)
        }
        _ = app.buttons["goal.close"].waitForExistence(timeout: 4)
        sleep(1)
    }

    private func newGoal() {
        let new = app.buttons["goals.newGoal"].firstMatch
        guard new.waitForExistence(timeout: 4) else { return }
        new.tap()
        _ = app.buttons["goal.save"].waitForExistence(timeout: 4)
        sleep(1)
    }

    private func create(_ title: String) {
        newGoal()
        app.typeText(title)
        app.buttons["goal.save"].firstMatch.tap()
        sleep(1)
    }

    private func reach(_ title: String) {
        open(title)
        app.buttons["goal.more"].firstMatch.tap()
        app.buttons["Mark as reached"].firstMatch.tap()
        sleep(2)
    }

    private func delete(_ title: String) {
        open(title)
        app.buttons["goal.more"].firstMatch.tap()
        app.buttons["Delete goal"].firstMatch.tap()
        let delete = app.buttons["Delete"].firstMatch
        if delete.waitForExistence(timeout: 3) { delete.tap() }
        sleep(1)
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-12-07", "-tab", "goals", "-appearance", appearance] + extra + arguments
        app.launch()
        sleep(2)
    }

    private func snap(_ name: String, settle: Bool = true) {
        if settle { sleep(1) }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name) (\(appearance))"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
