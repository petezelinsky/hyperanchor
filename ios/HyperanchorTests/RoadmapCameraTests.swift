import XCTest
@testable import Hyperanchor

/// Where the Roadmap's moments stand and where the map moves to, as the web's engine moves it (src/components/roadmap/
/// engine.ts, run in node with reduced motion, so every move lands at once): on a phone 393 × 700 with the next step over
/// the top 120 points tall, and on an iPad 820 × 1100.
final class RoadmapCameraTests: XCTestCase {
    private typealias Frame = RoadmapCamera.Frame
    private typealias View = RoadmapFixture.View

    private struct Fixture: Decodable {
        let cameras: [Camera]
        let frames: [YearFrame]
        let scales: [ScaleCase]
        let flights: [Flight]
    }

    /// A map of a size and what it does, move by move, from the year's first look.
    private struct Camera: Decodable {
        let name: String
        let world: String
        let height: Double
        let top: Double
        let ops: [Op]
    }

    /// A move or a question, with what the web says after it: "start", "frame", "preset", "step", "today", "zoomBy",
    /// "zoomAt", "reveal" (`view`: where the map is after it; for reveal, none when the map stays), "zMin", "y", "t",
    /// "seesNow" (`want`; for seesNow, none when you are out of sight).
    private struct Op: Decodable {
        let op: String
        let scale: String?
        let frame: String?
        let t: Double?
        let y: Double?
        let z: Double?
        let by: Double?
        let pick: RoadmapFixture.Pick?
        let top: Double?
        let bottom: Double?
        let want: Double?
        let view: View?
    }

    private struct YearFrame: Decodable {
        let world: String
        let height: Double
        let top: Double
        let view: View
    }

    private struct ScaleCase: Decodable {
        let z: Double
        let scale: String
    }

    private struct Flight: Decodable {
        let from: View
        let to: View
        let k: Double
        let view: View
    }

    private static let F = RoadmapFixture.read(Fixture.self)

    override func setUp() {
        super.setUp()
        DayKey.weekStart = RoadmapFixture.weekStart
    }

    private func near(_ v: RoadmapView, _ want: View?, _ at: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let want else { return XCTFail("\(at): no view to compare with", file: file, line: line) }
        XCTAssertEqual(v.z, want.z, accuracy: 1e-4, at + " z", file: file, line: line)
        XCTAssertEqual(v.cy, want.cy, accuracy: 1e-3, at + " cy", file: file, line: line)
    }

    private func frame(_ name: String?) throws -> Frame {
        let frames: [String: Frame] = ["week": .week, "month": .month, "year": .year, "all": .all]
        return try XCTUnwrap(name.flatMap { frames[$0] }, "No frame is a \(name ?? "nil")")
    }

    private func scale(_ name: String?) throws -> RoadmapCamera.Scale {
        try XCTUnwrap(name.flatMap(RoadmapCamera.Scale.init(rawValue:)), "No scale is a \(name ?? "nil")")
    }

    /// Plays a map's moves, checking where each lands and what each question gets.
    private func play(_ c: Camera) throws {
        let C = RoadmapCamera(world: RoadmapFixture.world(c.world), vh: c.height, top: c.top)
        var v = RoadmapView(z: 0, cy: 0)
        XCTAssertEqual(c.ops.first?.op, "start", c.name)
        for (i, o) in c.ops.enumerated() {
            let at = "\(c.name), move \(i) (\(o.op))"
            switch o.op {
            case "start":
                v = C.frame(try frame(o.scale))
                near(v, o.view, at)
            case "frame": near(C.frame(try frame(o.frame)), o.view, at)
            case "preset":
                v = C.preset(try scale(o.scale), from: v)
                near(v, o.view, at)
            case "step":
                v = C.step(Int(try XCTUnwrap(o.by, at)), from: v)
                near(v, o.view, at)
            case "today":
                v = C.today(from: v)
                near(v, o.view, at)
            case "zoomBy":
                v = C.zoom(by: try XCTUnwrap(o.by, at), from: v)
                near(v, o.view, at)
            case "zoomAt":
                v = C.zoom(to: try XCTUnwrap(o.z, at), atY: try XCTUnwrap(o.y, at), from: v)
                near(v, o.view, at)
            case "reveal":
                let to = C.reveal(try XCTUnwrap(o.pick, at).pick, from: v, top: try XCTUnwrap(o.top, at), bottom: try XCTUnwrap(o.bottom, at))
                if o.view == nil { XCTAssertNil(to, at) } else {
                    v = C.hold(try XCTUnwrap(to, at))
                    near(v, o.view, at)
                }
            case "zMin": XCTAssertEqual(C.zMin, try XCTUnwrap(o.want, at), accuracy: 1e-4, at)
            case "y": XCTAssertEqual(C.y(try XCTUnwrap(o.t, at), in: v), try XCTUnwrap(o.want, at), accuracy: 1e-3, at)
            case "t": XCTAssertEqual(C.t(atY: try XCTUnwrap(o.y, at), in: v), try XCTUnwrap(o.want, at), accuracy: 1e-4, at)
            case "seesNow":
                if let want = o.want { XCTAssertEqual(try XCTUnwrap(C.seesNow(v), at), want, accuracy: 1e-3, at) } else { XCTAssertNil(C.seesNow(v), at) }
            default: XCTFail("\(at): a move the tests don't know")
            }
        }
    }

    /// A phone, then an iPad: the year's frame, the week's with today taller, steps a week at a time, weeks back with you
    /// out of sight (a scale picked now is about the middle of the map), out step by step to the whole road and in again,
    /// as close as it goes, and what opens shows (the map moves only as far as it takes).
    func testAPhoneAndAnIPad() throws {
        XCTAssertFalse(Self.F.cameras.isEmpty)
        for c in Self.F.cameras { try play(c) }
    }

    /// The first look takes in every goal ahead; with no goals, two months ahead at the closest a year's view goes.
    func testTheYearsFrameTakesInTheGoalsAhead() {
        XCTAssertFalse(Self.F.frames.isEmpty)
        for f in Self.F.frames {
            near(RoadmapCamera(world: RoadmapFixture.world(f.world), vh: f.height, top: f.top).frame(Frame.year), f.view, "\(f.world), \(f.height) tall")
        }
    }

    func testTheScaleAZoomIsNearest() {
        XCTAssertFalse(Self.F.scales.isEmpty)
        for c in Self.F.scales { XCTAssertEqual(RoadmapCamera.Scale.of(c.z).rawValue, c.scale, "zoom \(c.z)") }
    }

    /// On the way from one view to another, as the web's engine flies it frame by frame: eased out, the zoom even in
    /// scale, where you stand moving straight across; with no zoom, straight.
    func testAFlight() {
        XCTAssertFalse(Self.F.flights.isEmpty)
        for f in Self.F.flights {
            let v = RoadmapCamera.flight(from: f.from.view, to: f.to.view, k: f.k)
            let at = "(\(f.from.z), \(f.from.cy)) → (\(f.to.z), \(f.to.cy)) at \(f.k)"
            XCTAssertEqual(v.z, f.view.z, accuracy: 1e-6, at + " z")
            XCTAssertEqual(v.cy, f.view.cy, accuracy: 1e-6, at + " cy")
        }
    }
}
