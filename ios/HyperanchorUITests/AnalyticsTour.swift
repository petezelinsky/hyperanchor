import XCTest

/// Not a check of behavior: walks through Analytics — the week, the month and the year; pointing at a bar and at a day
/// of Rhythm; the summary waiting, written, hidden, and its history; a year before the first day; large text — and
/// attaches a screenshot of each, for design review. Skipped unless asked for:
///   TEST_RUNNER_ANALYTICS_TOUR=1 xcodebuild test … -only-testing:HyperanchorUITests/AnalyticsTour -resultBundlePath Tour.xcresult
///   xcrun xcresulttool export attachments --path Tour.xcresult --output-path Screenshots
@MainActor
final class AnalyticsTour: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ANALYTICS_TOUR"] != nil, "Set TEST_RUNNER_ANALYTICS_TOUR=1 to take screenshots.")
        continueAfterFailure = true
    }

    func testLight() { tour("light") }
    func testDark() { tour("dark") }

    /// The largest text the page is checked at (Dynamic Type XXL).
    func testLargeText() {
        launch("light", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"])
        snap("XXL 1 week")
        app.swipeUp()
        snap("XXL 2 scrolled")
        app.swipeUp()
        snap("XXL 3 bottom")
        launch("light", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"])
        tap(app.buttons["Previous week"].firstMatch)
        sleep(1)
        summarize()
        snap("XXL 4 last week, written")
    }

    /// iPad on its side: one screen, before and after a summary.
    func testLandscape() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for appearance in ["light", "dark"] {
            launch(appearance)
            snap("Landscape \(appearance) 1 week")
            tap(app.buttons["Previous week"].firstMatch)
            sleep(1)
            summarize()
            snap("Landscape \(appearance) 2 last week, written")
            tap(app.buttons["Year"].firstMatch)
            sleep(2)
            snap("Landscape \(appearance) 3 year")
        }
    }

    private func launch(_ appearance: String, today: String = "2026-12-07", extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", today, "-tab", "analytics", "-appearance", appearance] + extra
        app.launch()
        _ = app.staticTexts["AI summary"].waitForExistence(timeout: 8)
        sleep(1)
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func element(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    private func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 4) else { return }
        element.press(forDuration: 0.1)
    }

    /// Summarize, and wait for the summary to come into focus.
    private func summarize() {
        let button = app.buttons["Summarize"].firstMatch
        guard button.waitForExistence(timeout: 4) else { return }
        button.press(forDuration: 0.1)
        sleep(4)
    }

    private func tour(_ appearance: String) {
        launch(appearance)
        snap("\(appearance) 01 week")
        // Point at today's bar.
        element("Today:").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 0.1)
        sleep(1)
        snap("\(appearance) 02 week, today pointed at")
        app.swipeUp()
        sleep(1)
        snap("\(appearance) 03 week, scrolled")
        // A day of Rhythm, held and slid along.
        let rhythm = element("Tasks done each day")
        rhythm.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
            .press(forDuration: 0.4, thenDragTo: rhythm.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3)))
        sleep(1)
        snap("\(appearance) 04 rhythm, a day pointed at")
        // The summary waits for more done: a tap on its button says why.
        app.swipeDown()
        app.swipeDown()
        tap(app.buttons["Summarize"].firstMatch)
        sleep(1)
        snap("\(appearance) 05 summary waits")

        // Last week: written, then folded away and back.
        launch(appearance)
        tap(app.buttons["Previous week"].firstMatch)
        sleep(2)
        snap("\(appearance) 06 last week")
        summarize()
        snap("\(appearance) 07 last week, written")
        tap(app.buttons["Hide"].firstMatch)
        sleep(1)
        snap("\(appearance) 08 last week, summary hidden")
        tap(app.buttons["Show"].firstMatch)
        sleep(1)
        // Hold a bar and slide along to another (the chart in sight first).
        let monday = element("Monday, Nov 30")
        if monday.frame.maxY > app.frame.maxY - 120 {
            app.swipeUp()
            sleep(1)
        }
        monday.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            .press(forDuration: 0.5, thenDragTo: element("Wednesday, Dec 2").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        sleep(1)
        snap("\(appearance) 09 last week, a bar held")
        // The week before: a second summary, and the history of both.
        app.swipeDown()
        tap(app.buttons["Previous week"].firstMatch)
        sleep(2)
        summarize()
        snap("\(appearance) 10 two weeks ago, written")
        tap(app.buttons["History"].firstMatch)
        sleep(2)
        snap("\(appearance) 11 history")
        tap(element("Week, Nov 30"))
        sleep(1)
        snap("\(appearance) 12 history, one open")
        tap(element("Delete the summary of Nov 23"))
        sleep(1)
        snap("\(appearance) 13 history, delete asks")
        tap(app.buttons["Close"].firstMatch)
        sleep(1)

        // The month and the year.
        launch(appearance)
        tap(app.buttons["Month"].firstMatch)
        sleep(2)
        snap("\(appearance) 14 month")
        element("Today:").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 0.1)
        sleep(1)
        snap("\(appearance) 15 month, today pointed at")
        app.swipeUp()
        sleep(1)
        snap("\(appearance) 16 month, scrolled")
        app.swipeDown()
        tap(app.buttons["Year"].firstMatch)
        sleep(2)
        snap("\(appearance) 17 year")
        element("November").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 0.1)
        sleep(1)
        snap("\(appearance) 18 year, November pointed at")
        app.swipeUp()
        sleep(1)
        snap("\(appearance) 19 year, scrolled")
        // The year before the first day: nothing planned, and the way back.
        app.swipeDown()
        tap(app.buttons["Previous year"].firstMatch)
        sleep(2)
        snap("\(appearance) 20 last year, before the first day")
    }
}
