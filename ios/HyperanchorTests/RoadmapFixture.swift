import CoreGraphics
import XCTest
@testable import Hyperanchor

// The expected values in the Roadmap tests come from the web's own Roadmap (src/components/roadmap): `node
// scripts/ios-fixtures.mjs` runs it in node on the data in scripts/ios-fixtures-roadmap.mjs and writes
// Fixtures/web-roadmap.json. Re-run it after changing either side.

/// The data the Roadmap tests share, read from Fixtures/web-roadmap.json: ten weeks of done tasks and two hundred days of
/// planned ones around Monday, December 7, 2026, with six goals (one reached, one overdue, one with no date), obstacles and
/// Claude's ideas (A); a road crowded with eight goals (MANY); plans that say themselves what is in their way (OWN); A's
/// tasks with no goals (NONE); and nothing at all (NEW).
enum RoadmapFixture {
    private final class Marker {}

    private static let json: Data = {
        guard let url = Bundle(for: Marker.self).url(forResource: "web-roadmap", withExtension: "json"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { fatalError("No Fixtures/web-roadmap.json: run node scripts/ios-fixtures.mjs") }
        // (The app names no AI by its maker, as the web does.)
        return Data(text.replacingOccurrences(of: "Claude suggests", with: "AI suggests").utf8)
    }()

    /// The parts of the file a test reads (JSON keys it doesn't name are passed over).
    static func read<Part: Decodable>(_: Part.Type) -> Part {
        do { return try JSONDecoder().decode(Part.self, from: json) } catch {
            fatalError("Fixtures/web-roadmap.json doesn't read as the tests expect: \(error)")
        }
    }

    /// The tasks, goals, obstacles and ideas of a world, as the API sends them.
    private struct Source: Decodable {
        let tasks: [TaskItem]
        let goals: [Goal]
        let obstacles: [Obstacle]
        let ideas: [String: [PlanIdea]]
        let hidden: [String]
    }

    private struct Base: Decodable {
        let today: DayKey
        let weekStart: Int
        let worlds: [String: Source]
    }

    private static let base = read(Base.self)
    static let today = base.today
    static let now = today.ordinal
    /// The first day of the week the web's numbers were made with (1: Monday).
    static let weekStart = base.weekStart

    private static let worlds = base.worlds.mapValues {
        RoadmapWorld(.init(today: today, tasks: $0.tasks, goals: $0.goals, obstacles: $0.obstacles, ideas: $0.ideas, own: true,
                           hidden: Set($0.hidden)))
    }

    static func world(_ name: String) -> RoadmapWorld {
        guard let W = worlds[name] else { fatalError("Fixtures/web-roadmap.json has no world \(name)") }
        return W
    }

    /// The web's measure in node: so much a character.
    static func measure(_ text: String, _ size: Double, _ weight: Int) -> Double { Double(text.count) * size * (weight >= 600 ? 0.56 : 0.5) }

    /// What stands on a world's road, placed on a map of that size (names in lines as close as the web's).
    static func plan(_ name: String, only: String?, _ W: Double, _ H: Double) -> (cast: RoadmapCast, plan: RoadmapLayout.Plan) {
        let world = world(name)
        let cast = RoadmapCast(world, weeks: RoadmapCast.weeks(world).count, only: only)
        return (cast, RoadmapLayout.plan(RoadmapLayout.frame(W, H, lead: 1.12), ahead: cast.ahead, behind: cast.behind, lines: cast.lines,
                                         last: cast.last, weeks: cast.weeks, measure))
    }

    /// Numbers that are the same to within `by` (the file keeps 3 decimals).
    static func assertClose(_ a: [Double], _ b: [Double], by: Double = 2e-3, _ at: @autoclosure () -> String, file: StaticString = #filePath,
                            line: UInt = #line) {
        guard a.count == b.count else { return XCTFail("\(at()): \(a.count) numbers, not \(b.count)", file: file, line: line) }
        if let i = zip(a, b).enumerated().first(where: { abs($1.0 - $1.1) > by })?.offset {
            XCTFail("\(at()): the \(i + 1). number is \(a[i]), not \(b[i])", file: file, line: line)
        }
    }
}

extension RoadmapLayout.Three {
    var list: [Double] { [far, near, close] }
}
