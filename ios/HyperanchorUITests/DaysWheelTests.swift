import XCTest

/// The wheel of days in a goal: Custom stands at its left end, and there a number of one's own is written at once.
@MainActor
final class DaysWheelTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-today", "2026-11-13", "-tab", "goals"]
        app.launch()
        XCTAssertTrue(any("goals.newGoal").waitForExistence(timeout: 20))
        any("goals.newGoal").tap()
        XCTAssertTrue(any("goal.title").waitForExistence(timeout: 10))
        app.typeText("Swim")
        any("Every day").tap()
        XCTAssertTrue(any("run.count").waitForExistence(timeout: 5))
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private var days: String { any("run.count").value as? String ?? "" }

    /// (On iPad the keyboard has a return key of its own, and Save stands at the foot all the time.)
    private func done() { if UIDevice.current.userInterfaceIdiom == .pad { app.typeText("\n") } else { app.buttons["Done"].firstMatch.tap() } }

    /// Along to the left end; there the field is open by itself.
    private func toCustom() {
        for _ in 0..<6 where !any("run.own").exists { any("run.count").swipeRight(velocity: .fast); usleep(700_000) }
        XCTAssertTrue(any("run.own").waitForExistence(timeout: 3), "at Custom a number is written at once")
    }

    func testANumberOfOnesOwnIsWrittenAtTheLeftEnd() {
        XCTAssertTrue(days.hasPrefix("30 days"), days)
        toCustom()
        app.typeText("45")
        done()
        XCTAssertTrue(any("run.count").waitForExistence(timeout: 3))
        XCTAssertTrue(days.hasPrefix("45 days"), "it is what was written: \(days)")
        any("goal.save").tap()
        XCTAssertTrue(app.staticTexts["of 45 days"].exists || app.buttons.matching(NSPredicate(format: "label == 'Swim'")).firstMatch.waitForExistence(timeout: 6))
    }

    func testWithNothingWrittenItGoesBack() {
        toCustom()
        done()
        XCTAssertTrue(any("run.count").waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertTrue(days.hasPrefix("30 days"), "nothing was written, it is what it was: \(days)")
    }

    /// Pushed on while the field is open: the keyboard goes, and what stands in the middle is what it is.
    func testPushedOnFromCustom() {
        toCustom()
        let field = any("run.own")
        let from = field.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        from.press(forDuration: 0.02, thenDragTo: field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)))
        XCTAssertTrue(any("run.count").waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertFalse(days.isEmpty)
    }
}
