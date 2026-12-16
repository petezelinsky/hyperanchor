import XCTest

/// Not a check of behavior: walks through the Agent page — before the first morning, the morning under way, its report
/// with a question open, a letter, a prompt for Claude, the parts it suggests, a change being asked for, its settings,
/// out of tokens, the AI question first, and the sidebar or side panel with its mark — and attaches a screenshot of each,
/// in light and dark, for design review. Skipped unless asked for:
///   TEST_RUNNER_SCREENSHOTS=1 xcodebuild test … -only-testing:HyperanchorUITests/AgentTour -resultBundlePath Agent.xcresult
///   xcrun xcresulttool export attachments --path Agent.xcresult --output-path Screenshots
@MainActor
final class AgentTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCREENSHOTS"] != nil, "Set TEST_RUNNER_SCREENSHOTS=1 to take screenshots.")
        continueAfterFailure = true
    }

    func testLight() { tour("light") }
    func testDark() { tour("dark") }

    /// Out of tokens, and the AI not allowed yet.
    func testEdges() {
        launch("-aiLeft", "500")
        snap("20 Out of tokens")
        launch("-aiConsent", "no")
        app.buttons["agent.go"].firstMatch.tap()
        snap("21 The AI question first")
    }

    private func tour(_ appearance: String) {
        self.appearance = appearance
        launch()
        snap("01 Before the first morning")
        app.buttons["agent.go"].firstMatch.tap()
        snap("02 Going through the day", settle: false)
        sleep(3)
        snap("03 The morning's report, a question open")
        let answer = app.textFields["agent.answer"].firstMatch
        answer.tap()
        answer.typeText("The trip in May")
        app.buttons["agent.answer.send"].firstMatch.tap()
        sleep(2)
        snap("04 Things to ask")
        give("Email Priya about the launch")
        snap("05 A letter")
        give("Find a hotel in Lisbon for March")
        snap("06 A prompt for Claude")
        // The keyboard goes, and the page back to its top.
        app.scrollViews["agent.page"].firstMatch.swipeDown(velocity: .fast)
        app.scrollViews["agent.page"].firstMatch.swipeDown(velocity: .fast)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Review the design feedback'")).firstMatch.tap()
        sleep(1)
        snap("07 Parts")
        app.buttons["agent.change"].firstMatch.tap()
        snap("08 Changing")
        app.textFields["agent.changeWords"].firstMatch.typeText("fewer parts\n")
        sleep(2)
        snap("09 Changed, Undo")
        app.scrollViews["agent.page"].firstMatch.swipeDown(velocity: .fast)
        app.buttons["agent.settings"].firstMatch.tap()
        snap("10 Settings")
        app.buttons["agent.settings.close"].firstMatch.tap()
        if app.buttons["menu"].exists {
            app.buttons["menu"].firstMatch.tap()
            snap("11 The side panel")
        } else {
            snap("11 The sidebar")
        }
    }

    private func give(_ title: String) {
        let field = app.textFields["agent.give"].firstMatch
        if !field.isHittable { app.swipeUp() }
        field.tap()
        field.typeText(title + "\n")
        sleep(2)
    }

    private func launch(_ arguments: String...) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-12-16", "-tab", "agent", "-appearance", appearance] + arguments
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
