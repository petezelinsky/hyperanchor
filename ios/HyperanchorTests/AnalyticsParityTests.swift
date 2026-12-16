import XCTest
@testable import Hyperanchor

/// Analytics' numbers (`Analytics.page`, the port of src/components/analytics/numbers.ts) must agree with the web's
/// exactly: the result, the comparison, the four numbers, every bar and every star, for weeks starting on Monday and on
/// Sunday. Expected values come from running the web code: `node scripts/ios-fixtures.mjs`.
final class AnalyticsParityTests: XCTestCase {
    struct Fixtures: Decodable {
        struct Section: Decodable {
            /// Sizes given to the shared tasks for these pages: id → [size, "me" | "ai"].
            let sizes: [String: [Value]]
            let pages: [PageJSON]
            /// [most, top, step]
            let niceScale: [[Int]]
        }
        struct PageJSON: Decodable {
            struct Week: Decodable { let month: Int?; let cells: [[Value]] }
            let weekStart: Int, today: String, view: String, offset: Int, firstDay: String?
            let range: [String]
            let start: String, end: String, current: Bool
            let total: [Int]
            let versus: [Value]
            let pace: Double?
            let leftOpen: Int
            let units: [[Value]]
            let scale: [Int]
            let avg: Double
            let rhythm: [Week]
        }
        enum Value: Decodable {
            case number(Double), string(String), bool(Bool), null
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if c.decodeNil() { self = .null } else if let b = try? c.decode(Bool.self) { self = .bool(b) } else if let d = try? c.decode(Double.self) { self = .number(d) } else { self = .string(try c.decode(String.self)) }
            }
            var int: Int? { if case .number(let d) = self { Int(d) } else { nil } }
            var string: String { if case .string(let s) = self { s } else { "" } }
            var bool: Bool { if case .bool(let b) = self { b } else { false } }
        }
        let tasks: [TaskItem]
        let analytics: Section
    }

    private static let fixtures: Fixtures = {
        let url = Bundle(for: AnalyticsParityTests.self).url(forResource: "web-fixtures", withExtension: "json")!
        return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }()

    private func key(_ s: String) -> DayKey { DayKey(s)! }

    private func tally(_ t: Analytics.Tally) -> [Int] {
        [t.done, t.open, t.planned, t.effort, t.sized, t.byAI] + t.levels + [t.days, t.active]
    }

    func testNiceScale() {
        for c in Self.fixtures.analytics.niceScale {
            let s = Analytics.niceScale(c[0])
            XCTAssertEqual([s.top, s.step], [c[1], c[2]], "niceScale \(c[0])")
        }
    }

    func testPagesMatchTheWeb() {
        let section = Self.fixtures.analytics
        let sized = Self.fixtures.tasks.map { t in
            guard let s = section.sizes[t.id], let size = s.first?.int else { return t }
            var t = t
            t.size = size
            t.sizeBy = s.last?.string == "ai" ? .ai : .me
            return t
        }
        let byDateMap = Dictionary(grouping: TaskSorting.sorted(sized, by: TaskSort(key: .added, ascending: true)), by: \.date)
        let byDate = { (d: DayKey) in byDateMap[d] ?? [] }
        XCTAssertFalse(section.pages.isEmpty)
        XCTAssertTrue(sized.contains { $0.sizeBy == .ai }, "some tasks sized by Claude")
        defer { DayKey.weekStart = 1 }
        for p in section.pages {
            DayKey.weekStart = p.weekStart
            let name = "\(p.view) \(p.offset) @ \(p.today), first \(p.firstDay ?? "none"), week from \(p.weekStart)"
            let view = Stats.Period(rawValue: p.view)!
            let today = key(p.today)
            let range = Analytics.range(view, offset: p.offset, today: today)
            XCTAssertEqual([range.lowerBound.description, range.upperBound.description], p.range, name)
            let page = Analytics.page(view, offset: p.offset, today: today, firstDay: p.firstDay.map(key), byDate: byDate)
            XCTAssertEqual(page.start, key(p.start), name)
            XCTAssertEqual(page.end, key(p.end), name)
            XCTAssertEqual(page.current, p.current, name)
            XCTAssertEqual(tally(page.total), p.total, "total, \(name)")
            let versus: [String] = switch page.versus {
            case .early: ["early", "0"]
            case .first: ["first", "0"]
            case .now(let d): ["now", "\(d)"]
            case .before(let d): ["before", "\(d)"]
            }
            XCTAssertEqual(versus, [p.versus[0].string, "\(p.versus[1].int ?? -999)"], "versus, \(name)")
            XCTAssertEqual(page.pace, p.pace, "pace, \(name)")
            XCTAssertEqual(page.leftOpen, p.leftOpen, "left open, \(name)")
            XCTAssertEqual([page.scale.top, page.scale.step], p.scale, "scale, \(name)")
            XCTAssertEqual(page.avg, p.avg, "avg, \(name)")
            XCTAssertEqual(page.units.count, p.units.count, "bars, \(name)")
            for (u, e) in zip(page.units, p.units) {
                XCTAssertEqual(u.start.description, e[0].string, name)
                XCTAssertEqual(u.end.description, e[1].string, name)
                XCTAssertEqual([u.now, u.past, u.future, u.before], [e[2].bool, e[3].bool, e[4].bool, e[5].bool], "\(u.start), \(name)")
                XCTAssertEqual(tally(u.tally), e.dropFirst(6).compactMap(\.int), "\(u.start), \(name)")
            }
            XCTAssertEqual(page.rhythm.count, p.rhythm.count, "rhythm, \(name)")
            for (w, e) in zip(page.rhythm, p.rhythm) {
                XCTAssertEqual(w.month, e.month, "rhythm month, \(name)")
                for (c, ec) in zip(w.cells, e.cells) {
                    XCTAssertEqual(c.key.description, ec[0].string, name)
                    XCTAssertEqual(c.done, ec[1].int, "\(c.key), \(name)")
                    XCTAssertEqual(c.level, ec[2].int, "\(c.key), \(name)")
                    XCTAssertEqual([c.ahead, c.today], [ec[3].bool, ec[4].bool], "\(c.key), \(name)")
                }
            }
        }
    }
}
