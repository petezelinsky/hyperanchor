import XCTest

/// Not a check of behavior: walks through focus — a card at rest, the timer's lengths and its dial, a round running and
/// out of time, a long thought and the word that it is kept, a tick taken back, everything done and the page it leads
/// back to — and attaches a screenshot of each, in light and dark and at the largest text, for design review. Skipped
/// unless asked for:
///   TEST_RUNNER_SCREENSHOTS=1 xcodebuild test … -only-testing:HyperanchorUITests/FocusTour -resultBundlePath Focus.xcresult
///   xcrun xcresulttool export attachments --path Focus.xcresult --output-path Screenshots
@MainActor
final class FocusTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"
    private var extra: [String] = []

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCREENSHOTS"] != nil, "Set TEST_RUNNER_SCREENSHOTS=1 to take screenshots.")
        continueAfterFailure = true
    }

    func testLight() { tour("light") }
    func testDark() { tour("dark") }

    func testLargestText() {
        extra = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        tour("light")
    }

    private func tour(_ appearance: String) {
        self.appearance = appearance
        launch()
        button("focus").tap()
        snap("01 Focus")

        // A minute lasts a second here.
        button("focus.timerLength").tap()
        snap("02 Lengths")
        // (the last line of a menu that scrolls at the largest text)
        if !button("Custom…").waitForExistence(timeout: 1) { app.swipeUp() }
        button("Custom…").tap()
        snap("03 Dial")
        button("focus.length.start").tap()
        sleep(8)
        snap("04 A round runs")
        button("focus.timer").tap()
        sleep(1)
        button("focus.timerLength").tap()
        button("5 min").tap()
        button("focus.timer").tap()
        sleep(5)
        snap("05 Time is up")

        let line = app.descendants(matching: .any)["focus.capture"].firstMatch
        line.tap()
        line.typeText("Ask Dana whether the new photos can go on the home page before Friday")
        snap("06 A long thought")
        line.typeText("\n")
        snap("07 Kept for later")
        line.typeText("\n")
        sleep(3)

        button("focus.done").tap()
        sleep(2)
        app.typeKey("z", modifierFlags: .command)
        snap("08 A tick taken back")

        let back = button("focus.back")
        for _ in 0..<14 where !back.exists {
            if button("focus.done").exists { button("focus.done").tap() }
            _ = back.waitForExistence(timeout: 1.5)
        }
        snap("09 All done")
        back.tap()
        snap("10 Back on the page")
    }

    // MARK: Helpers

    private func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-quickFocus", "-today", "2026-10-22", "-appearance", appearance] + extra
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
