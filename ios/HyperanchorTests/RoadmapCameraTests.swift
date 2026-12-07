import XCTest
@testable import Hyperanchor

/// Where the Roadmap's moments stand and where the map moves to, as the web's engine moves it (src/components/roadmap/
/// engine.ts, run in node on RoadmapFixture with reduced motion, so every move lands at once): on a phone 393 × 700
/// with the next step over the top 120 points tall, and on an iPad 820 × 1100.
final class RoadmapCameraTests: XCTestCase {
    private typealias Frame = RoadmapCamera.Frame
    private let W = RoadmapFixture.A

    override func setUp() {
        super.setUp()
        DayKey.weekStart = 1
    }

    private func near(_ v: RoadmapView, _ z: Double, _ cy: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.z, z, accuracy: 1e-4, "z", file: file, line: line)
        XCTAssertEqual(v.cy, cy, accuracy: 1e-3, "cy", file: file, line: line)
    }

    /// A phone: the year's frame, the week's with today taller, steps, scales, zooms and what opens.
    func testAPhone() throws {
        let C = RoadmapCamera(world: W, vh: 700, top: 160)
        var v = C.frame(Frame.year)
        near(v, 1.7405, -142.833)
        XCTAssertEqual(C.zMin, 1.6, accuracy: 1e-4)
        near(C.frame(Frame.week), 144, -63.2561)
        near(C.frame(Frame.month), 26, -66.7019)
        near(C.frame(Frame.all), 1.8968, -151.8326)
        XCTAssertEqual(C.y(W.nowT, in: v), 490, accuracy: 1e-3)
        XCTAssertEqual(C.t(atY: 300, in: v), 20903.5612, accuracy: 1e-4)
        XCTAssertEqual(C.seesNow(v) ?? -1, 490, accuracy: 1e-3)

        // the week: today taller than the other days
        v = C.preset(.week, from: v)
        near(v, 144, -63.2561)
        XCTAssertEqual(C.y(W.nowT, in: v), 462, accuracy: 1e-3)
        XCTAssertEqual(C.y(20795, in: v), 356.1556, accuracy: 1e-3)
        XCTAssertEqual(C.y(20796, in: v), 212.1556, accuracy: 1e-3)
        XCTAssertEqual(C.y(20793, in: v), 674.8829, accuracy: 1e-3)
        XCTAssertEqual(C.t(atY: 100, in: v), 20796.7789, accuracy: 1e-4)
        XCTAssertEqual(C.t(atY: 502, in: v), 20794.1653, accuracy: 1e-4)

        // a week later and back, then today again
        v = C.step(1, from: v)
        near(v, 144, -70.2561)
        v = C.step(-1, from: v)
        near(v, 144, -63.2561)
        v = C.today(from: v)
        near(v, 144, -63.2561)

        // weeks back, you out of sight: a scale picked now is about the middle of the map
        for _ in 0..<4 { v = C.step(-1, from: v) }
        near(v, 144, -35.0427)
        XCTAssertNil(C.seesNow(v))
        v = C.preset(.month, from: v)
        near(v, 26, -35.0427)

        // out, step by step, to the whole road; in again; as close as it goes
        v = C.zoom(by: 0.5, from: v)
        near(v, 13, -35.0427)
        v = C.zoom(by: 0.5, from: v)
        near(v, 6.5, -35.0427)
        v = C.zoom(by: 0.5, from: v)
        near(v, 3.25, -7.6913)
        v = C.zoom(by: 0.5, from: v)
        near(v, 1.8968, -151.8326)
        v = C.zoom(by: 2, from: v)
        near(v, 3.7937, -107.1134)
        v = C.zoom(to: 400, atY: 300, from: v)
        near(v, 230, -120.076)

        // what opens shows: the map moves only as far as it takes
        v = C.preset(.year, from: v)
        near(v, 1.7405, -142.833)
        XCTAssertNil(C.reveal(.goal("g1"), from: v, top: 140, bottom: 630))
        v = C.preset(.week, from: v)
        near(v, 144, -63.2561)
        v = C.hold(try XCTUnwrap(C.reveal(.goal("g1"), from: v, top: 140, bottom: 630)))
        near(v, 144, -205.7551)
        v = C.hold(try XCTUnwrap(C.reveal(.stretch(.day(20774)), from: v, top: 140, bottom: 630)))
        near(v, 144, -43.9444)
        XCTAssertNil(C.reveal(.stretch(.day(20775)), from: v, top: 140, bottom: 630))
        v = C.hold(try XCTUnwrap(C.reveal(.stretch(.init(kind: .month, a: 20788, b: 20819)), from: v, top: 140, bottom: 630)))
        near(v, 144, -71.8497)
        v = C.hold(try XCTUnwrap(C.reveal(.goal("g4"), from: v, top: 140, bottom: 630)))
        near(v, 144, -55.9444)
    }

    /// An iPad: the same, on a taller map.
    func testAnIPad() throws {
        let C = RoadmapCamera(world: W, vh: 1100, top: 184)
        var v = C.frame(Frame.year)
        near(v, 3.5126, -147.8022)
        XCTAssertEqual(C.zMin, 1.6, accuracy: 1e-4)
        near(C.frame(Frame.week), 144, -63.7006)
        near(C.frame(Frame.month), 26, -69.1635)
        near(C.frame(Frame.all), 3.3889, -144)
        XCTAssertEqual(C.y(W.nowT, in: v), 850, accuracy: 1e-3)
        XCTAssertEqual(C.t(atY: 300, in: v), 20950.9756, accuracy: 1e-4)
        XCTAssertEqual(C.seesNow(v) ?? -1, 850, accuracy: 1e-3)

        // the week: today taller than the other days
        v = C.preset(.week, from: v)
        near(v, 144, -63.7006)
        XCTAssertEqual(C.y(W.nowT, in: v), 726, accuracy: 1e-3)
        XCTAssertEqual(C.y(20795, in: v), 620.1556, accuracy: 1e-3)
        XCTAssertEqual(C.y(20796, in: v), 476.1556, accuracy: 1e-3)
        XCTAssertEqual(C.y(20793, in: v), 938.8829, accuracy: 1e-3)
        XCTAssertEqual(C.t(atY: 100, in: v), 20798.6122, accuracy: 1e-4)
        XCTAssertEqual(C.t(atY: 766, in: v), 20794.1653, accuracy: 1e-4)

        // a week later and back, then today again
        v = C.step(1, from: v)
        near(v, 144, -70.7006)
        v = C.step(-1, from: v)
        near(v, 144, -63.7006)
        v = C.today(from: v)
        near(v, 144, -63.7006)

        // weeks back, you out of sight: a scale picked now is about the middle of the map
        for _ in 0..<4 { v = C.step(-1, from: v) }
        near(v, 144, -35.4872)
        XCTAssertNil(C.seesNow(v))
        v = C.preset(.month, from: v)
        near(v, 26, -35.4872)

        // out, step by step, to the whole road; in again; as close as it goes
        v = C.zoom(by: 0.5, from: v)
        near(v, 13, -35.4872)
        v = C.zoom(by: 0.5, from: v)
        near(v, 6.5, -8.5802)
        v = C.zoom(by: 0.5, from: v)
        near(v, 3.25, 45.2339)
        v = C.zoom(by: 0.5, from: v)
        near(v, 3.3889, -144)
        v = C.zoom(by: 2, from: v)
        near(v, 6.7778, -103.1971)
        v = C.zoom(to: 400, atY: 300, from: v)
        near(v, 230, -138.9954)

        // what opens shows: the map moves only as far as it takes
        v = C.preset(.year, from: v)
        near(v, 3.5126, -147.8022)
        XCTAssertNil(C.reveal(.goal("g1"), from: v, top: 164, bottom: 1030))
        v = C.preset(.week, from: v)
        near(v, 144, -63.7006)
        v = C.hold(try XCTUnwrap(C.reveal(.goal("g1"), from: v, top: 164, bottom: 1030)))
        near(v, 144, -204.5328)
        v = C.hold(try XCTUnwrap(C.reveal(.stretch(.day(20774)), from: v, top: 164, bottom: 1030)))
        near(v, 144, -45.3333)
        XCTAssertNil(C.reveal(.stretch(.day(20775)), from: v, top: 164, bottom: 1030))
        v = C.hold(try XCTUnwrap(C.reveal(.stretch(.init(kind: .month, a: 20788, b: 20819)), from: v, top: 164, bottom: 1030)))
        near(v, 144, -71.9331)
        v = C.hold(try XCTUnwrap(C.reveal(.goal("g4"), from: v, top: 164, bottom: 1030)))
        near(v, 144, -57.3333)
    }

    /// The first look takes in every goal ahead; with no goals, two months ahead at the closest a year's view goes.
    func testTheYearsFrameTakesInTheGoalsAhead() {
        near(RoadmapCamera(world: RoadmapFixture.MANY, vh: 700, top: 160).frame(Frame.year), 2.6064, -84.102)
        near(RoadmapCamera(world: RoadmapFixture.MANY, vh: 1100, top: 184).frame(Frame.year), 4.4, -98.5696)
        near(RoadmapCamera(world: RoadmapFixture.NONE, vh: 700, top: 160).frame(Frame.year), 4.4, -94.2124)
        near(RoadmapCamera(world: RoadmapFixture.NONE, vh: 1100, top: 184).frame(Frame.year), 4.4, -130.576)
    }

    func testTheScaleAZoomIsNearest() {
        XCTAssertEqual([0.3, 4.4, 8.99, 9, 26, 59.9, 60, 144, 230].map(RoadmapCamera.Scale.of), [.year, .year, .year, .month, .month, .month, .week, .week, .week])
    }

    /// On the way from one view to another: eased out, the zoom even in scale, where you stand moving straight across.
    func testAFlight() {
        let a = RoadmapView(z: 2, cy: -60), b = RoadmapView(z: 144, cy: -62.5)
        near(RoadmapCamera.flight(from: a, to: b, k: 0), 2, -60)
        near(RoadmapCamera.flight(from: a, to: b, k: 1), 144, -62.5)
        let mid = RoadmapCamera.flight(from: a, to: b, k: 0.5)
        XCTAssertEqual(mid.z, 2 * pow(72, 0.875), accuracy: 1e-6)
        XCTAssertEqual(mid.cy, -60 + -2.5 * (1 / 2 - 1 / mid.z) / (1 / 2 - 1 / 144), accuracy: 1e-6)
        // no zoom: straight, eased out
        near(RoadmapCamera.flight(from: a, to: RoadmapView(z: 2, cy: -70), k: 0.5), 2, -68.75)
    }
}
