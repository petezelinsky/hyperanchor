import XCTest
@testable import Hyperanchor

/// The Analytics page against the web's own code (src/components/analytics), which `node scripts/ios-fixtures.mjs` runs on
/// the tasks of Fixtures/web-analytics.json: every page there number for number, and for some of them every word of its
/// blocks and what the AI summary is written from.
final class AnalyticsPageTests: XCTestCase {
    override func tearDown() {
        DayKey.weekStart = 1
        super.tearDown()
    }

    // MARK: The web's pages

    struct Fixture: Decodable {
        let tasks: [Row]
        let pages: [PageCase]
        /// [most, top, step]
        let scale: [[Int]]
        let paces: [Pace]
    }

    /// A task: its day, done or not, its size (-1: none).
    struct Row: Decodable {
        let date: DayKey
        let done: Bool
        let size: TaskSize?

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            date = try c.decode(DayKey.self)
            done = try c.decode(Int.self) == 1
            size = TaskSize(rawValue: try c.decode(Int.self))
        }
    }

    struct Pace: Decodable {
        let number: Double
        let text: String

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            number = try c.decode(Double.self)
            text = try c.decode(String.self)
        }
    }

    /// A tally here is [done, open, planned, effort, sized, days, active, XS … XXL].
    struct PageCase: Decodable {
        let weekStart: Int
        let today: DayKey
        let view: Stats.Period
        let offset: Int
        let first: DayKey?
        let range: [DayKey]
        let start: DayKey
        let end: DayKey
        let current: Bool
        let total: [Int]
        let previous: [Int]
        let versus: Versus
        let pace: Double?
        let leftOpen: Int
        let scale: [Int]
        let units: [UnitCase]
        let rhythm: RhythmCase
        /// Its dates, the same for a phone's bar, and its name.
        let names: [String]
        let words: Words?

        var name: String { "\(view) \(offset) on \(today) (first day \(first?.description ?? "none"), weeks from \(weekStart))" }
    }

    struct Versus: Decodable, Equatable {
        let kind: String
        let diff: Int

        init(_ v: Stats.Versus) {
            (kind, diff) = switch v {
            case .early: ("early", 0)
            case .first: ("first", 0)
            case .whole: ("whole", 0)
            case .new: ("new", 0)
            case .now(let diff): ("now", diff)
            case .before(let diff): ("before", diff)
            }
        }

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            kind = try c.decode(String.self)
            diff = try c.decode(Int.self)
        }
    }

    struct UnitCase: Decodable {
        let start: DayKey
        let end: DayKey
        let when: String
        let tally: [Int]

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            start = try c.decode(DayKey.self)
            end = try c.decode(DayKey.self)
            when = try c.decode(String.self)
            var tally: [Int] = []
            while !c.isAtEnd { tally.append(try c.decode(Int.self)) }
            self.tally = tally
        }
    }

    /// The first day, the month over each week (0 January … 11 December, as JavaScript counts), each day's step ("x": none)
    /// and its tasks done.
    struct RhythmCase: Decodable {
        let from: DayKey
        let months: [Int?]
        let levels: String
        let done: [Int]
    }

    /// The page as the web writes it: every text of its blocks in order, and what it says of them to a screen reader.
    struct Words: Decodable {
        /// A bar each: its name when pointed at, under the chart, there on a phone, and what it holds.
        let bars: [[String]]
        let stars: [[String]]
        let head: [String]
        let tips: [String]
        let chart: [String]
        let chartLabel: String
        let effort: [String]
        let effortLabel: String
        let rhythm: [String]
        let input: SummaryInput
    }

    static let fixture: Fixture = {
        let url = Bundle(for: AnalyticsPageTests.self).url(forResource: "web-analytics", withExtension: "json")!
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()

    static let days: [DayKey: [TaskItem]] = Dictionary(grouping: fixture.tasks.enumerated().map { i, row in
        TaskItem(id: "t\(i)", date: row.date, title: "Task \(i)", notes: "", done: row.done, size: row.size, createdAt: "", updatedAt: "")
    }, by: \.date)

    static func page(_ c: PageCase) -> Stats.Page {
        DayKey.weekStart = c.weekStart
        return Stats.analytics(c.view, offset: c.offset, today: c.today, firstDay: c.first) { days[$0] ?? [] }
    }

    static func tally(_ t: Stats.Tally) -> [Int] { [t.done, t.open, t.planned, t.effort, t.sized, t.days, t.active] + t.levels }

    static func task(_ id: String, _ date: DayKey, done: Bool = true, size: TaskSize? = nil) -> TaskItem {
        TaskItem(id: id, date: date, title: id, notes: "", done: done, size: size, createdAt: "", updatedAt: "")
    }

    // MARK: Number for number

    func testTheWebsPagesCoverWhatThereIs() {
        let pages = Self.fixture.pages
        XCTAssertEqual(Set(pages.map(\.view)), Set(Stats.Period.allCases))
        XCTAssertEqual(Set(pages.map(\.versus.kind)), ["early", "first", "whole", "new", "now", "before"])
        XCTAssertEqual(Set(pages.map(\.weekStart)), [0, 1])
        XCTAssertTrue(pages.contains { $0.first == nil })
        XCTAssertTrue(pages.contains { $0.pace == nil } && pages.contains { $0.pace != nil })
        XCTAssertGreaterThan(pages.count { $0.words != nil }, 8)
    }

    func testEveryPageIsCountedAsOnTheWeb() {
        for c in Self.fixture.pages {
            let page = Self.page(c)
            let at = c.name
            let range = Stats.analyticsRange(c.view, offset: c.offset, today: c.today)
            XCTAssertEqual([range.lowerBound, range.upperBound], c.range, at)
            XCTAssertEqual([page.start, page.end], [c.start, c.end], at)
            XCTAssertEqual(page.current, c.current, at)
            XCTAssertEqual(Self.tally(page.total), c.total, at)
            XCTAssertEqual(Self.tally(page.previous), c.previous, at)
            XCTAssertEqual(Versus(page.versus), c.versus, at)
            XCTAssertEqual(page.pace == nil, c.pace == nil, at)
            XCTAssertEqual(page.pace ?? 0, c.pace ?? 0, accuracy: 1e-9, at)
            XCTAssertEqual(page.leftOpen, c.leftOpen, at)
            XCTAssertEqual([page.scale.top, page.scale.step], c.scale, at)

            XCTAssertEqual(page.units.map(\.start), c.units.map(\.start), at)
            XCTAssertEqual(page.units.map(\.end), c.units.map(\.end), at)
            XCTAssertEqual(page.units.map { "\($0.when)" }, c.units.map(\.when), at)
            XCTAssertEqual(page.units.map { Self.tally($0.tally) }, c.units.map(\.tally), at)

            let stars = page.rhythm.flatMap(\.days)
            XCTAssertEqual(page.rhythm.count, Stats.rhythmWeeks, at)
            XCTAssertEqual(stars.first?.start, c.rhythm.from, at)
            XCTAssertEqual(page.rhythm.map(\.month), c.rhythm.months.map { $0.map { $0 + 1 } }, at)
            XCTAssertEqual(stars.map { $0.level.map(String.init) ?? "x" }.joined(), c.rhythm.levels, at)
            XCTAssertEqual(stars.map(\.tally.done), c.rhythm.done, at)
        }
    }

    func testTheScale() {
        for row in Self.fixture.scale {
            XCTAssertEqual(Stats.chartScale(row[0]), Stats.Scale(top: row[1], step: row[2]), "most \(row[0])")
        }
    }

    /// Only done tasks with a size count in Effort; XS counts 0 and XXL 5.
    func testWhatEffortCounts() {
        let today = DayKey("2026-12-07")!
        let tasks = [Self.task("a", today, size: .xl), Self.task("b", today, size: .xs), Self.task("c", today),
                     Self.task("d", today, done: false, size: .xxl)]
        let page = Stats.analytics(.week, offset: 0, today: today, firstDay: today) { $0 == today ? tasks : [] }
        XCTAssertEqual(Self.tally(page.total), [3, 1, 0, 4, 2, 1, 1, 1, 0, 0, 0, 1, 0])
        XCTAssertEqual(AnalyticsWords.effortNote(page.total), "Done tasks by size")
        // None of the tasks done has a size: there is no effort to speak of.
        let unsized = Stats.analytics(.week, offset: 0, today: today, firstDay: today) { $0 == today ? [Self.task("a", today)] : [] }
        XCTAssertEqual(AnalyticsWords.figures(unsized)[2].value, "–")
        XCTAssertEqual(AnalyticsWords.figures(unsized)[2].spoken, "None yet")
        XCTAssertEqual(AnalyticsWords.effortNote(unsized.total), "The tasks done have no sizes yet")
    }

    // MARK: Word for word

    func testThePeriodsNames() {
        for c in Self.fixture.pages {
            DayKey.weekStart = c.weekStart
            let words = AnalyticsWords.period(c.view, offset: c.offset, today: c.today)
            XCTAssertEqual([words.dates, words.short, words.name], c.names, c.name)
        }
    }

    func testSoManyADay() {
        for pace in Self.fixture.paces { XCTAssertEqual(AnalyticsWords.often(pace.number), pace.text) }
    }

    /// Every text of the page's blocks, in the order the web draws them.
    func testTheBlocksSayWhatTheWebsDo() {
        for c in Self.fixture.pages {
            guard let words = c.words else { continue }
            let (page, today, at) = (Self.page(c), c.today, c.name)

            let figures = AnalyticsWords.figures(page)
            XCTAssertEqual([c.names[2], Stats.num(page.total.done), AnalyticsWords.done(page.total.done)]
                + [AnalyticsWords.versus(page)?.text].compactMap(\.self)
                + figures.flatMap { [$0.name, $0.value] + [$0.of].compactMap(\.self) }, words.head, at)
            XCTAssertEqual(figures.map(\.tip), words.tips, at)

            let lines = AnalyticsWords.lines(page)
            let bars = page.units.map { ($0, AnalyticsWords.told($0, today: today, month: c.view == .year), AnalyticsWords.axis($0, c.view, today: today)) }
            XCTAssertEqual(bars.map { [$1.name, $2.wide, $2.short] + $1.lines }, words.bars, at)
            let numbers = lines.isEmpty ? page.units.compactMap { AnalyticsWords.number($0, c.view) }.flatMap { [$0.done, $0.all] } : lines.map(Stats.num)
            let empty = AnalyticsWords.empty(page)
            XCTAssertEqual(([AnalyticsWords.chartTitle(c.view)] + AnalyticsWords.legend(page).map(\.rawValue)
                + numbers + bars.map { $2.wide } + [empty?.sentence, empty?.action].compactMap(\.self)).filter { !$0.isEmpty }, words.chart, at)
            XCTAssertEqual(AnalyticsWords.chartSummary(page, today: today), words.chartLabel, at)

            XCTAssertEqual(["Effort", AnalyticsWords.effortNote(page.total)] + page.total.levels.filter { $0 > 0 }.map(Stats.num)
                + TaskSize.allCases.map(\.tag), words.effort, at)
            XCTAssertEqual(AnalyticsWords.effortSummary(page.total), words.effortLabel, at)

            XCTAssertEqual(["Rhythm", AnalyticsWords.rhythmNote(page)] + page.rhythm.compactMap(\.month).map { Dates.monthsShort[$0 - 1] }
                + Dates.weekdayNames(.letter), words.rhythm, at)
            XCTAssertEqual(page.rhythm.flatMap(\.days).map { AnalyticsWords.told($0, today: today) }.map { [$0.name] + $0.lines }, words.stars, at)
        }
    }

    /// Nothing in the period: a sentence over the empty chart. It doesn't lead to another page, only from a period gone by
    /// back to now.
    func testNothingPlannedYet() {
        let today = DayKey("2026-12-07")!
        for (period, sentence, back) in [(Stats.Period.week, "Nothing planned this week yet.", "Back to this week"),
                                         (.month, "Nothing planned this month yet.", "Back to this month"),
                                         (.year, "Nothing planned this year yet.", "Back to this year")] {
            let empty = { offset in AnalyticsWords.empty(Stats.analytics(period, offset: offset, today: today, firstDay: nil) { _ in [] }) }
            XCTAssertEqual(empty(0)?.sentence, sentence)
            XCTAssertNil(empty(0)?.action)
            XCTAssertEqual(empty(-1)?.sentence, "Nothing was planned then.")
            XCTAssertEqual(empty(-1)?.action, back)
        }
    }

    /// A day pointed at: what VoiceOver says of it.
    func testWhatAMarkSays() {
        let today = DayKey("2026-12-07")!
        let tasks = [Self.task("a", today), Self.task("b", today, done: false)]
        let page = Stats.analytics(.week, offset: 0, today: today, firstDay: today) { $0 == today ? tasks : [] }
        XCTAssertEqual(AnalyticsWords.told(page.units[0], today: today).spoken, "Today: 1 of 2 done")
        XCTAssertEqual(AnalyticsWords.told(page.units[1], today: today).spoken, "Tomorrow: Nothing planned yet")
        XCTAssertEqual(AnalyticsWords.told(.m, count: 1).spoken, "Some effort: 1 task done")
    }

    // MARK: What the summary is written from

    func testTheSummaryIsWrittenFromWhatTheWebSends() {
        for c in Self.fixture.pages {
            guard let words = c.words else { continue }
            DayKey.weekStart = c.weekStart
            let input = Stats.summaryInput(c.view, offset: c.offset, today: c.today, firstDay: c.first) { Self.days[$0] ?? [] }
            XCTAssertEqual(input, words.input, c.name)
        }
    }

    /// The request carries the period's days as the server reads them; a big task in parts counts as one.
    func testTheRequestForASummary() throws {
        let today = DayKey("2026-11-13")!
        let byDate = Dictionary(grouping: DemoBackend.sample(today: today), by: \.date).mapValues { TaskSorting.inOrder($0) }
        let input = Stats.summaryInput(.week, offset: 0, today: today, firstDay: byDate.keys.min()) { byDate[$0] ?? [] }
        XCTAssertEqual([input.done, input.planned, input.upcoming, input.activeDays, input.elapsedDays], [10, 19, 3, 5, 5])
        XCTAssertEqual(input.series.map(\.planned), [4, 2, 3, 3, 7, 2, 1])
        XCTAssertEqual(input.openTitles.first, .init(title: "Write the about page", date: "Nov 13"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(input)) as? [String: Any])
        XCTAssertEqual(json["period"] as? String, "week")
        XCTAssertEqual(json["start"] as? String, "2026-11-09")
        XCTAssertEqual(json["end"] as? String, "2026-11-15")
    }
}
