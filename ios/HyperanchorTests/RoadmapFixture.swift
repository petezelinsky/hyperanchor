import CoreGraphics
import XCTest
@testable import Hyperanchor

// The expected values in the Roadmap tests come from the web's own Roadmap (src/components/roadmap/world.ts,
// geometry.ts, words.ts, panelWords.ts and draw.ts): `node scripts/ios-fixtures.mjs` runs it in node on the data in
// Fixtures/web-roadmap.json and writes what the web makes of that data next to it. Re-run it after changing the web's
// Roadmap.

/// The data the Roadmap tests share, read from Fixtures/web-roadmap.json: ten weeks of done tasks and two hundred days
/// of planned ones around Monday, December 7, 2026, with six goals (one reached, one overdue, one with no date),
/// obstacles and Claude's ideas (A); a road crowded with eight goals (MANY); and A's tasks with no goals (NONE).
enum RoadmapFixture {
    private final class Marker {}

    private static let json: Data = {
        guard let url = Bundle(for: Marker.self).url(forResource: "web-roadmap", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { fatalError("No Fixtures/web-roadmap.json: run node scripts/ios-fixtures.mjs") }
        return data
    }()

    /// The parts of the file a test reads (JSON keys it doesn't name are passed over).
    static func read<Part: Decodable>(_: Part.Type) -> Part {
        do { return try JSONDecoder().decode(Part.self, from: json) } catch {
            fatalError("Fixtures/web-roadmap.json doesn't read as the tests expect (run node scripts/ios-fixtures.mjs): \(error)")
        }
    }

    /// The tasks, goals, obstacles and ideas of a world, as the API sends them.
    private struct Source: Decodable {
        let tasks: [TaskItem]
        let goals: [Goal]
        let obstacles: [Obstacle]
        let ideas: [String: [PlanIdea]]
    }

    private struct Base: Decodable {
        let today: DayKey
        let weekStart: Int
        let worlds: [String: Source]
    }

    private static let base = read(Base.self)
    static let today = base.today
    static let TODAY = today.ordinal
    /// The first day of the week the web's numbers were made with (1: Monday).
    static let weekStart = base.weekStart

    private static let worlds = base.worlds.mapValues {
        RoadmapWorld(.init(today: today, tasks: $0.tasks, goals: $0.goals, obstacles: $0.obstacles, ideas: $0.ideas))
    }

    static func world(_ name: String) -> RoadmapWorld {
        guard let W = worlds[name] else { fatalError("Fixtures/web-roadmap.json has no world \(name)") }
        return W
    }

    static let A = world("A")

    /// The web's measure in node: 7.5 points a character, whatever the font.
    static func measure(_ s: String, _ font: RoadmapScene.Font) -> Double { Double(s.count) * 7.5 }

    /// A view as the file writes it.
    struct View: Decodable, Equatable {
        let z: Double
        let t0: Double

        var view: RoadmapGeometry.Viewport { .init(z: z, t0: t0) }
    }

    /// What can be opened, as the file writes it: {"kind": "goal", "id": "g1"} or {"kind": "week", "a": 20780}.
    struct Sel: Decodable {
        let kind: String
        let id: String?
        let a: Int?

        var sel: RoadmapGeometry.Sel { kind == "week" ? .week(a!) : .goal(id!) }
    }

    /// A mark as the file writes it (`markOf` in ios-fixtures-roadmap.mjs).
    struct Mark: Decodable, Equatable {
        let kind: String
        let g: String?
        let at: String?
        let s: String?
        let h: String?
        let a: Int?
        let u: Double?
        let w: Double?

        /// The mark in a world: its step or obstacle found by key.
        func mark(in W: RoadmapWorld) -> RoadmapMark {
            let u = u ?? 0, w = w ?? 0
            switch kind {
            case "week": return .week(a!, u: u)
            case "step":
                let line = W.by[g!]!
                let all = line.done + (line.ahead?.ahead ?? []) + (line.ahead?.ideas ?? [])
                return .step(g!, all.first { $0.key == s! }!, u: u, w: w)
            case "obstacle": return .obstacle(g!, W.ahead(g!)!.hurdles.first { $0.id == h! }!, u: u, w: w)
            case "reached": return .reached(g!, at: RoadmapMark.At(rawValue: at!)!, u: u, w: w)
            default: return .goal(g!, at: RoadmapMark.At(rawValue: at!)!, u: u, w: w)
            }
        }

        /// Whether a Swift mark is this one, its numbers within `by`.
        func matches(_ m: RoadmapMark?, by: Double = 2e-3) -> Bool {
            guard let m else { return false }
            let close = { (x: Double?, y: Double) in x.map { abs($0 - y) <= by } ?? true }
            switch m {
            case .week(let a, let u): return kind == "week" && self.a == a && close(self.u, u)
            case .step(let g, let s, let u, let w): return kind == "step" && self.g == g && self.s == s.key && close(self.u, u) && close(self.w, w)
            case .obstacle(let g, let h, let u, let w): return kind == "obstacle" && self.g == g && self.h == h.id && close(self.u, u) && close(self.w, w)
            case .goal(let g, let at, let u, let w): return kind == "goal" && self.g == g && self.at == at.rawValue && close(self.u, u) && close(self.w, w)
            case .reached(let g, let at, let u, let w): return kind == "reached" && self.g == g && self.at == at.rawValue && close(self.u, u) && close(self.w, w)
            }
        }
    }

    /// Two of the web's numbers are the same to within `by` (the file keeps 4 decimals).
    static func close(_ a: Double?, _ b: Double?, by: Double = 2e-3) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (x?, y?): abs(x - y) <= by
        default: false
        }
    }

    /// Two records written as "g1:12.5:40:-" are the same: words alike, numbers within `by`.
    static func same(_ a: String, _ b: String, by: Double = 2e-3) -> Bool {
        let x = a.split(separator: ":", omittingEmptySubsequences: false), y = b.split(separator: ":", omittingEmptySubsequences: false)
        guard x.count == y.count else { return false }
        return zip(x, y).allSatisfy { p, q in p == q || (Double(p).flatMap { d in Double(q).map { abs(d - $0) <= by } } ?? false) }
    }

    static func r4(_ x: Double) -> String {
        let v = (x * 1e4).rounded() / 1e4
        return v == v.rounded() ? String(Int(v)) : String(v)
    }
}
