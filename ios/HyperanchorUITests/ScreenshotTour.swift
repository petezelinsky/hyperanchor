import XCTest

/// Not a check of behavior: walks through every screen and attaches a screenshot of each, in light and dark, for
/// design review and the App Store. Skipped unless asked for:
///   TEST_RUNNER_SCREENSHOTS=1 xcodebuild test … -only-testing:HyperanchorUITests/ScreenshotTour -resultBundlePath Tour.xcresult
///   xcrun xcresulttool export attachments --path Tour.xcresult --output-path Screenshots
@MainActor
final class ScreenshotTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCREENSHOTS"] != nil, "Set TEST_RUNNER_SCREENSHOTS=1 to take screenshots.")
        continueAfterFailure = true
    }

    func testLight() { tour("light") }
    func testDark() { tour("dark") }

    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func tour(_ appearance: String) {
        self.appearance = appearance

        launch("-signedOut")
        sleep(4) // the headline goes once around day / week / month
        snap("01 Sign in")

        launch()
        snap("02 Today")
        // iPad: "New task" at the top of the day; iPhone: the bar at the bottom is the field itself.
        if pad { app.buttons["newTask"].firstMatch.tap() } else { app.textFields["composer.title"].firstMatch.tap() }
        if app.textFields["composer.title"].waitForExistence(timeout: 3) {
            app.textFields["composer.title"].typeText("Book a table for Friday")
        }
        snap("03 New task")

        launch()
        app.buttons["Call Mom"].firstMatch.press(forDuration: 1)
        snap("04 Task menu")

        launch()
        app.buttons["Call Mom"].firstMatch.swipeLeft()
        snap("05 Swipe")

        launch()
        app.buttons["bar.title"].firstMatch.tap()
        snap("06 Pick a day")

        launch("-tab", "week")
        snap("07 Week")
        app.swipeUp()
        snap("08 Week, scrolled")

        launch("-tab", "month")
        snap("09 Month")

        launch("-tab", "analytics")
        snap("10 Analytics, week")
        app.swipeUp()
        snap("11 Analytics, week, scrolled")
        launch("-tab", "analytics")
        app.buttons["Month"].firstMatch.tap()
        snap("12 Analytics, month")
        app.buttons["Year"].firstMatch.tap()
        snap("13 Analytics, year")

        launch("-tab", "goals")
        snap("14 Goals")
        launch("-tab", "roadmap")
        snap("15 Roadmap")

        launch()
        app.buttons["account"].firstMatch.tap()
        snap("16 Account menu")
        app.buttons["account.usage"].firstMatch.tap()
        sleep(1)
        snap("17 Usage")

        launch()
        app.buttons["account"].firstMatch.tap()
        app.buttons["settings"].firstMatch.tap()
        sleep(1)
        snap("18 Settings")
        app.swipeUp()
        snap("19 Settings, scrolled")
        app.buttons["settings.account"].firstMatch.tap()
        sleep(1)
        snap("20 Settings, account")
        app.navigationBars["Account"].buttons.firstMatch.tap()
        sleep(1)
        app.buttons["settings.claude"].firstMatch.tap()
        sleep(1)
        snap("21 Settings, Claude")

        launch()
        app.typeKey("k", modifierFlags: .command)
        if app.textFields["search.field"].waitForExistence(timeout: 3) {
            app.textFields["search.field"].typeText("plan")
        }
        sleep(1)
        snap("22 Search")

        if pad {
            launch()
            app.typeKey("?", modifierFlags: .shift)
            snap("23 Keyboard shortcuts")
            launch()
            app.buttons["sidebar.hide"].firstMatch.tap()
            snap("24 Sidebar hidden")
        }

        launch()
        app.buttons["focus"].firstMatch.tap()
        sleep(1)
        snap("25 Focus")
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-10-22", "-appearance", appearance] + arguments
        app.launch()
        sleep(2)
    }

    private func snap(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name) (\(appearance))"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
