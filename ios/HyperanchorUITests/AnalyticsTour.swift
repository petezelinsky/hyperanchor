import XCTest

/// Not a check of behavior: walks through Analytics — the week, the month and the year; pointing at a bar and at a day
/// of Rhythm; the summary (a sheet on iPhone, the sidebar on iPad) waiting, written, pulled up or dragged wider, and its
/// history; large text — and attaches a screenshot of each, for design review. Skipped unless asked for:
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
            let edge = app.descendants(matching: .any)["summary.edge"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            edge.press(forDuration: 0.1, thenDragTo: edge.withOffset(CGVector(dx: -120, dy: 0)))
            sleep(1)
            snap("Landscape \(appearance) 3 summary dragged wider")
            tap(app.buttons["Year"].firstMatch)
            sleep(2)
            snap("Landscape \(appearance) 4 year")
        }
    }

    private func launch(_ appearance: String, today: String = "2026-12-07", extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", today, "-tab", "analytics", "-appearance", appearance] + extra
        app.launch()
        _ = app.buttons["Previous week"].firstMatch.waitForExistence(timeout: 8)
        sleep(1)
    }

    /// Opens the summary from the bar's button, unless it is open already (the iPad keeps its sidebar open).
    private func openSummary() {
        guard !app.descendants(matching: .any)["summary.panel"].exists else { return }
        tap(app.buttons["summary.toggle"].firstMatch)
        sleep(1)
    }

    /// iPhone: closes the summary's sheet (the iPad's sidebar stays).
    private func closeSummary() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        tap(app.buttons["Close"].firstMatch)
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

    /// Opens the summary, presses Summarize, and waits for the summary to come into focus.
    private func summarize() {
        openSummary()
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
        // The summary waits for more done, and says how much.
        app.swipeDown()
        app.swipeDown()
        openSummary()
        snap("\(appearance) 05 summary waits")
        closeSummary()

        // Last week: written, its sheet pulled up to the whole screen (iPhone), and the bar's button filled.
        launch(appearance)
        tap(app.buttons["Previous week"].firstMatch)
        sleep(2)
        snap("\(appearance) 06 last week")
        summarize()
        snap("\(appearance) 07 last week, written")
        if UIDevice.current.userInterfaceIdiom == .phone {
            // By its head (the words scroll under it): up to the whole screen.
            let head = app.staticTexts["AI summary"].firstMatch
            head.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
            sleep(1)
            snap("\(appearance) 08 last week, summary pulled up")
        }
        closeSummary()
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
        tap(app.buttons["Summary history"].firstMatch)
        sleep(2)
        snap("\(appearance) 11 history")
        // (Its row: the bar behind the sheet says the same words.)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Nov 30 – Dec 6")).firstMatch)
        sleep(1)
        snap("\(appearance) 12 history, one open")
        tap(app.buttons["summary.delete"].firstMatch)
        sleep(1)
        snap("\(appearance) 13 history, delete asks")
        // The question stands beside the button with no Cancel: a tap away from it lets it go.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        sleep(1)
        tap(app.buttons["Close"].firstMatch)
        sleep(1)
        closeSummary()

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
    }
}
