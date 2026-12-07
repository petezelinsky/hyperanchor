import XCTest

/// Not a check of behavior: the Roadmap in screenshots, in light and dark, for design review. Skipped unless asked for:
///   TEST_RUNNER_SCREENSHOTS=1 xcodebuild test … -only-testing:HyperanchorUITests/RoadmapTour -resultBundlePath Roadmap.xcresult
///   xcrun xcresulttool export attachments --path Roadmap.xcresult --output-path Screenshots
@MainActor
final class RoadmapTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SCREENSHOTS"] != nil, "Set TEST_RUNNER_SCREENSHOTS=1 to take screenshots.")
        continueAfterFailure = true
    }

    func testLight() { tour("light") }
    func testDark() { tour("dark") }

    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// The map, as VoiceOver has it.
    private var map: XCUIElement { app.otherElements["Roadmap"].firstMatch }

    private func tour(_ appearance: String) {
        self.appearance = appearance

        launch()
        snap("01 Year")

        // A goal, tapped where its ring is: its panel opens (a sheet on iPhone, the map's side on iPad).
        let goal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Half-marathon")).firstMatch
        if goal.waitForExistence(timeout: 3) {
            goal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            snap("02 Goal picked")
            if !pad, app.staticTexts["Goal"].waitForExistence(timeout: 2) {
                // pulled up: the whole of it
                let head = app.staticTexts["Goal"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                head.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)), withVelocity: .slow,
                           thenHoldForDuration: 0.3)
                snap("03 Goal panel, pulled up")
            }
        }

        // The week, from the bar's switch; then today, tapped on the road just under where you stand.
        launch()
        app.buttons["Week"].firstMatch.tap()
        snap("04 Week")
        if map.waitForExistence(timeout: 3) {
            let width = map.frame.width
            let x = (width * 0.485).rounded() / width
            map.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.66)).withOffset(CGVector(dx: 0, dy: 30)).tap()
            snap("05 Today picked")
        }

        // The month; then two steps earlier with the bar's arrow, and the way back to today in the bar.
        launch()
        app.buttons["Month"].firstMatch.tap()
        sleep(1)
        snap("06 Month")
        app.buttons["Earlier"].firstMatch.tap()
        app.buttons["Earlier"].firstMatch.tap()
        sleep(1)
        snap("07 Month, two steps earlier")

        // Pinched closer from the year: the switch follows the zoom.
        launch()
        if map.waitForExistence(timeout: 3) {
            map.pinch(withScale: 6, velocity: 3)
            sleep(1)
            snap("08 Pinched closer")
        }
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-12-07", "-tab", "roadmap", "-appearance", appearance] + arguments
        app.launch()
        sleep(3) // the road grows up from you
    }

    private func snap(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name) (\(appearance))"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
