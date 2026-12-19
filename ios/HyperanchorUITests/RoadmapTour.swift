import XCTest

/// Not a check of behavior: the Roadmap in screenshots, in light and dark, for design review. Skipped unless asked for:
///   TEST_RUNNER_SCREENSHOTS=1 xcodebuild test … -only-testing:HyperanchorUITests/RoadmapTour -resultBundlePath Roadmap.xcresult
///   xcrun xcresulttool export attachments --path Roadmap.xcresult --output-path Screenshots
@MainActor
final class RoadmapTour: XCTestCase {
    private var app: XCUIApplication!
    private var appearance = "light"

    override func setUpWithError() throws {
        try XCTSkipIf(true, "No Roadmap in the app for now (Features.roadmap, 2026-12-17).")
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

        // A goal, tapped where its name is: its panel opens (a sheet on iPhone, the map's side on iPad).
        let goal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Half-marathon")).firstMatch
        if goal.waitForExistence(timeout: 3) {
            goal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            snap("02 Goal open")
            let panel = app.descendants(matching: .any)["roadmap.panel"].firstMatch
            if panel.waitForExistence(timeout: 2) {
                if !pad {
                    // pulled up: the whole of it
                    panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
                        .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)),
                               withVelocity: .slow, thenHoldForDuration: 0.3)
                    snap("03 Goal panel, pulled up")
                }
                let obstacle = app.buttons["Not an obstacle"].firstMatch
                if obstacle.waitForExistence(timeout: 2) {
                    for _ in 0..<4 where !obstacle.isHittable { panel.swipeUp(velocity: .slow) }
                    snap("04 Obstacles in the panel")
                }
            }
        }

        // The next step, tapped: its goal opens at it.
        launch()
        let next = app.buttons["roadmap.next"].firstMatch
        if next.waitForExistence(timeout: 3) {
            next.tap()
            snap("05 The next step's goal")
        }

        // The week, from the zoom; then the month, and two steps earlier with the bar's arrow.
        launch()
        app.buttons["Week"].firstMatch.tap()
        snap("06 Week")
        app.buttons["Month"].firstMatch.tap()
        snap("07 Month")
        app.buttons["Earlier"].firstMatch.tap()
        app.buttons["Earlier"].firstMatch.tap()
        snap("08 Month, two steps earlier")

        // A week behind you, tapped below today's line: what got done that week.
        launch()
        app.buttons["Month"].firstMatch.tap()
        if map.waitForExistence(timeout: 3) {
            map.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: pad ? 0.8 : 0.68)).tap()
            snap("09 A week behind you")
        }

        // Pinched closer from the year: the zoom lets go of its scale.
        launch()
        if map.waitForExistence(timeout: 3) {
            map.pinch(withScale: 4, velocity: 3)
            snap("10 Pinched closer")
        }
    }

    private func launch(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-12-07", "-tab", "roadmap", "-appearance", appearance] + arguments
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
