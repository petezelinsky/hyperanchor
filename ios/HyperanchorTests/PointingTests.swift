import XCTest
@testable import Hyperanchor

/// Pointing at a chart's marks (Pointed.tsx): what a tap, a finger that slides and the iPad's pointer show and open.
final class PointingTests: XCTestCase {
    func testAFingersFirstTapShowsAndTheSecondOpens() {
        var pointing = Pointing()
        XCTAssertNil(pointing.by)
        XCTAssertFalse(pointing.tap(3, opens: true))
        XCTAssertEqual(pointing.mark, 3)
        XCTAssertEqual(pointing.by, .finger)
        // Another mark is shown first, too.
        XCTAssertFalse(pointing.tap(5, opens: true))
        XCTAssertEqual(pointing.mark, 5)
        XCTAssertTrue(pointing.tap(5, opens: true))
    }

    func testWhereNothingOpensTheSecondTapPutsTheCardAway() {
        var pointing = Pointing()
        XCTAssertFalse(pointing.tap(2, opens: false))
        XCTAssertEqual(pointing.by, .finger)
        XCTAssertFalse(pointing.tap(2, opens: false))
        XCTAssertNil(pointing.by)
        // (The mark stays, for its card to leave from its place.)
        XCTAssertEqual(pointing.mark, 2)
    }

    func testAClickOpensAtOnce() {
        var pointing = Pointing()
        pointing.point(at: 4, by: .pointer)
        XCTAssertTrue(pointing.tap(4, opens: true))
        XCTAssertFalse(pointing.tap(4, opens: false))
        XCTAssertEqual(pointing.by, .pointer)
    }

    func testTheCardGlidesBetweenMarksButNotFromNowhere() {
        var pointing = Pointing()
        pointing.point(at: 6, by: .finger)
        XCTAssertFalse(pointing.glides)
        pointing.point(at: 7, by: .finger)
        XCTAssertTrue(pointing.glides)
        pointing.leave()
        pointing.point(at: 1, by: .finger)
        XCTAssertFalse(pointing.glides)
    }
}
