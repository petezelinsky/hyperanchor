import XCTest
@testable import Hyperanchor

/// The views the Roadmap moves between and the words the bar says for them, against the board's `Component` run in
/// node on `RoadmapFixture` in its own map (1192 × 844: the web's 1440 × 900 without the sidebar and the bar).
final class RoadmapCameraTests: XCTestCase {
    private let W = RoadmapFixture.world()
    private lazy var C = RoadmapCamera(world: W, vh: 844)

    private func check(_ v: RoadmapView, _ z: Double, _ cy: Double, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.z, z, accuracy: 1e-5, name, file: file, line: line)
        XCTAssertEqual(v.cy, cy, accuracy: 1e-5, name, file: file, line: line)
    }

    func testTheFrames() {
        check(C.frame(.year), 2.368943, -136.000462, "year")
        check(C.frame(.week), 144, -64.416131, "week")
        check(C.frame(.month), 26, -68.588077, "month")
        check(C.frame(.all), 2.527197, -142.450331, "all")
        check(C.frame(.day), 520, -63.653923, "day")
        XCTAssertEqual(C.zMin, 2.527197, accuracy: 1e-5)
    }

    func testMomentsAndHeights() {
        let year = C.frame(.year)
        XCTAssertEqual(C.y(W.nowT, in: year), 594, accuracy: 1e-4)
        XCTAssertEqual(C.y(Double(W.T0), in: year), 744.1773, accuracy: 1e-4)
        XCTAssertEqual(C.t(atY: 400, in: year), 20876.287306, accuracy: 1e-5)
        XCTAssertEqual(C.seesNow(year)!, 594, accuracy: 1e-4)
        let week = C.frame(.week)
        XCTAssertEqual(C.y(W.nowT, in: week), 557.04, accuracy: 1e-4)
        XCTAssertEqual(C.t(atY: 300, in: week), 20796.049969, accuracy: 1e-5)
        XCTAssertEqual(C.y(Double(W.NOW + 1), in: week), 451.1956, accuracy: 1e-4)
        XCTAssertEqual(C.y(C.t(atY: 123, in: week), in: week), 123, accuracy: 1e-6)
    }

    func testSteppingMovesByWhatTheZoomShows() {
        let year = C.frame(.year)
        let later = C.step(1, from: year)
        check(later, 2.368943, -227.000462, "a quarter later")
        check(C.step(-1, from: C.step(-1, from: later)), 2.368943, -45.000462, "two quarters earlier")
        let week = C.preset(.week, from: year)
        check(week, 144, -64.416131, "Week")
        check(C.step(1, from: week), 144, -71.416131, "a week later")
        check(C.preset(.month, from: year), 26, -68.588077, "Month")
        check(C.preset(.year, from: week), 2.368943, -136.000462, "Year")
    }

    func testZoomingKeepsTheMomentUnderTheFingersAndThePathInView() {
        let year = C.frame(.year)
        check(C.zoom(to: 40, atY: 300, from: year), 40, -184.450231, "closer")
        check(C.zoom(to: 0.1, atY: 300, from: year), 2.527197, -139.225397, "as far as it goes")
        check(C.hold(RoadmapView(z: 3, cy: 1000)), 3, 118.16, "held above")
        check(C.hold(RoadmapView(z: 3, cy: -1000)), 3, -385.16, "held below")
        let high = RoadmapView(z: 3, cy: 60)
        XCTAssertEqual(C.seesNow(high)!, 51.817308, accuracy: 1e-5)
        XCTAssertEqual(C.focus(high), W.nowT, accuracy: 1e-9)
        XCTAssertNil(C.seesNow(RoadmapView(z: 3, cy: 200)))
    }

    func testAFlightEasesOutAndZoomsEvenly() {
        let a = C.frame(.year), b = C.frame(.week)
        XCTAssertEqual(RoadmapCamera.flight(from: a, to: b, k: 0), a)
        XCTAssertEqual(RoadmapCamera.flight(from: a, to: b, k: 1), b)
        let mid = RoadmapCamera.flight(from: a, to: b, k: 0.5)
        // Eased: 87.5% of the way in scale, and the moment aimed at moves with 1/z.
        XCTAssertEqual(mid.z, a.z * pow(b.z / a.z, 0.875), accuracy: 1e-9)
        let u = (1 / a.z - 1 / mid.z) / (1 / a.z - 1 / b.z)
        XCTAssertEqual(mid.cy, a.cy + (b.cy - a.cy) * u, accuracy: 1e-9)
    }

    func testThePeriodsBands() {
        XCTAssertEqual([520, 300, 144, 60, 26, 9, 2.4].map(RoadmapCamera.band), [0, 0, 1, 1, 2, 2, 3])
    }

    func testTheWordsForTheDaysInView() {
        let today = W.NOW
        XCTAssertEqual(RoadmapWords.range(20791, 20804, today: today), "Dec 4 – 16")
        XCTAssertEqual(RoadmapWords.range(20814, 20844, today: today), "Dec 27 – Jan 25, 2027")
        XCTAssertEqual(RoadmapWords.range(20594, 20944, today: today), "May 2026 – May 2027")
        XCTAssertEqual(RoadmapWords.range(20727, 20818, today: today), "Oct – Dec 2026")
        XCTAssertEqual(RoadmapWords.range(20788, 20819, today: today), "Dec 1 – 31")
        XCTAssertEqual(RoadmapWords.range(20788, 20807, today: today), "Dec 1 – 19")
        XCTAssertEqual(RoadmapWords.range(20794.3, 20794.3, today: today), "")
        XCTAssertEqual([0, 1, -1, 9, -12].map { RoadmapWords.relDay(today + $0, today: today) }, ["Today", "Tomorrow", "Yesterday", "In 9 days", "12 days ago"])
        let iso = [(2026, 12, 7), (2027, 1, 1), (2026, 12, 31), (2027, 1, 4), (2026, 1, 1)].map { RoadmapWords.isoWeek(DayKey(year: $0.0, month: $0.1, day: $0.2).ordinal) }
        XCTAssertEqual(iso, [50, 53, 53, 1, 1])
        XCTAssertEqual(RoadmapWords.span(DayKey(year: 2026, month: 11, day: 30).ordinal, DayKey(year: 2026, month: 12, day: 6).ordinal), "Nov 30 – Dec 6")
        XCTAssertEqual(RoadmapWords.span(DayKey(year: 2026, month: 12, day: 28).ordinal, DayKey(year: 2027, month: 1, day: 3).ordinal), "Dec 28 – Jan 3")
    }
}
