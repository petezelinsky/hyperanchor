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

    private func tour(_ appearance: String) {
        self.appearance = appearance

        // All of it, from afar; then nearer, where the steps stand on the road.
        launch()
        snap("01 From afar")
        let nearer = app.buttons["roadmap.zoomIn"].firstMatch
        if nearer.waitForExistence(timeout: 3) {
            nearer.tap()
            snap("02 Nearer")
            for _ in 0..<4 where nearer.isEnabled { nearer.tap() }
            snap("03 Every step")
        }

        // A goal, tapped where its name is: its panel opens (a sheet on iPhone, the map's side on iPad).
        launch()
        let goal = app.buttons.matching(NSPredicate(format: "identifier == 'roadmap.goal' AND label BEGINSWITH 'Half-marathon'")).firstMatch
        if goal.waitForExistence(timeout: 3) {
            goal.tap()
            snap("04 Goal open")
            let panel = app.descendants(matching: .any)["roadmap.panel"].firstMatch
            if panel.waitForExistence(timeout: 2) {
                let obstacle = app.buttons["roadmap.panel.notAnObstacle"].firstMatch
                for _ in 0..<4 where !(obstacle.exists && obstacle.isHittable) { panel.swipeUp(velocity: .slow) }
                snap("05 In the way")
                let plan = app.buttons["roadmap.panel.plan"].firstMatch
                for _ in 0..<4 where !(plan.exists && plan.isHittable) { panel.swipeUp(velocity: .slow) }
                if plan.exists {
                    plan.tap()
                    _ = app.buttons["roadmap.panel.take"].firstMatch.waitForExistence(timeout: 5)
                    snap("06 Claude suggests")
                }
            }
        }

        // The next step, tapped: its goal opens at it.
        launch()
        let next = app.buttons["roadmap.next"].firstMatch
        if next.waitForExistence(timeout: 3) {
            next.tap()
            snap("07 The next step's goal")
        }

        // The rich sample: a step left behind, goals reached, obstacles.
        launch(sample: "-demo")
        snap("08 A step left behind")

        // Nothing yet.
        launch("-newcomer")
        snap("09 No goals yet")
    }

    private func launch(sample: String = "-uitest", _ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = [sample, "-today", "2026-12-07", "-tab", "roadmap", "-appearance", appearance] + arguments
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
