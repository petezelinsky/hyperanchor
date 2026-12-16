import XCTest
@testable import Hyperanchor

/// The starry sky's helpers (the colors, the arithmetic, the acted-out voice) and the plan of the words said becoming
/// the tasks must give the web's answers. Expected values come from running the web code:
/// `node scripts/ios-sky-fixtures.mjs`.
final class SkyParityTests: XCTestCase {
    struct Fixtures: Decodable {
        struct Theme: Decodable { let night: Bool; let colors: [[Int]] }
        struct Hash: Decodable { let ijk: [Int]; let value: Double }
        struct Noise: Decodable { let xyz: [Double]; let value: Double }
        struct Curve: Decodable { let points: [Double]; let x: Double; let value: Double }
        struct Smooth: Decodable { let abx: [Double]; let smooth: Double; let smoother: Double }
        struct Murmur: Decodable { let t: Double; let bands: [Double] }
        struct LandingCase: Decodable {
            struct Task: Decodable { let title: String; let day: String }
            struct Source: Decodable {
                struct Title: Decodable { let from: Int; let at: Int; let words: [Int] }
                let title: Title?
                let day: Int?
            }
            let said: String
            let spoken: [String]
            let tasks: [Task]
            let landings: [Source]
        }
        let light: Theme
        let dark: Theme
        let hash: [Hash]
        let gnoise: [Noise]
        let curves: [Curve]
        let smooth: [Smooth]
        let murmur: [Murmur]
        let landing: [LandingCase]
    }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: SkyParityTests.self).url(forResource: "sky-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    func testThePalettesAreTheWebs() {
        for (name, palette, web) in [("light", SkyPalette.light, Self.fixtures.light), ("dark", SkyPalette.dark, Self.fixtures.dark)] {
            XCTAssertEqual(palette.colors.count, web.colors.count, name)
            for (i, (rgb, expected)) in zip(palette.colors, web.colors).enumerated() {
                XCTAssertEqual([Int(rgb.r), Int(rgb.g), Int(rgb.b)], expected, "\(name) color \(i)")
            }
            // a light star means a night sky: fainter quiet stars, light that comes to solid sooner
            XCTAssertEqual(palette.inkA, web.night ? 0.24 : 0.3, name)
            XCTAssertEqual(palette.litA, web.night ? 1.6 : 1.25, name)
        }
    }

    func testTheArithmeticIsTheWebs() {
        for c in Self.fixtures.hash {
            XCTAssertEqual(SkyMath.hash3(c.ijk[0], c.ijk[1], c.ijk[2]), c.value, "hash3\(c.ijk)")
        }
        for c in Self.fixtures.gnoise {
            XCTAssertEqual(SkyNoise.shared(c.xyz[0], c.xyz[1], c.xyz[2]), c.value, accuracy: 1e-12, "gnoise\(c.xyz)")
        }
        for c in Self.fixtures.curves {
            let ease = SkyBezier(c.points[0], c.points[1], c.points[2], c.points[3])
            XCTAssertEqual(ease(c.x), c.value, accuracy: 1e-12, "bezier\(c.points) at \(c.x)")
        }
        for c in Self.fixtures.smooth {
            XCTAssertEqual(SkyMath.smooth(c.abx[0], c.abx[1], c.abx[2]), c.smooth, accuracy: 1e-12)
            XCTAssertEqual(SkyMath.smoother(c.abx[0], c.abx[1], c.abx[2]), c.smoother, accuracy: 1e-12)
        }
    }

    func testTheActedOutVoiceIsTheWebs() {
        for c in Self.fixtures.murmur {
            let bands = Murmur.bands(at: c.t)
            for b in 0..<16 {
                XCTAssertEqual(Double(bands[b]), c.bands[b], accuracy: 1e-6, "murmur at \(c.t), band \(b)")
            }
        }
    }

    func testTheWordsSaidBecomeTheTasksAsOnTheWeb() {
        for c in Self.fixtures.landing {
            XCTAssertEqual(Landing.words(c.said), c.spoken, "the words of “\(c.said)”")
            let plan = Landing.plan(spoken: c.spoken, tasks: c.tasks.map { (title: $0.title, day: $0.day) })
            XCTAssertEqual(plan.count, c.landings.count, c.said)
            for (i, (got, web)) in zip(plan, c.landings).enumerated() {
                let what = "“\(c.said)”, task \(i) “\(c.tasks[i].title)”"
                XCTAssertEqual(got.day, web.day, "day of \(what)")
                XCTAssertEqual(got.title?.from, web.title?.from, "title of \(what)")
                XCTAssertEqual(got.title?.at, web.title?.at, "title of \(what)")
                XCTAssertEqual(got.title?.words, web.title?.words, "title of \(what)")
            }
        }
    }

    /// The title's words before the ones said stay where they are as it lands: the split counts as the web does.
    func testATitleSplitsWhereItsSpokenWordsStart() {
        XCTAssertEqual(Landing.split("Pay the rent again", at: 4).before, "Pay ")
        XCTAssertEqual(Landing.split("Pay the rent again", at: 4).rest, "the rent again")
        XCTAssertEqual(Landing.split("Call Mom", at: 0).rest, "Call Mom")
        XCTAssertEqual(Landing.split("📞 Call Mom", at: 3).before, "📞 ")
        XCTAssertEqual(Landing.split("Short", at: 40).rest, "Short")
    }
}
