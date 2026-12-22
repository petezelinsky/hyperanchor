import XCTest
@testable import Hyperanchor

/// The Analytics page against the web's own code. Its numbers (`Stats.analytics`, a port of
/// src/components/analytics/numbers.ts) on the tasks of Fixtures/web-analytics.json, which `node scripts/ios-fixtures.mjs`
/// writes by running numbers.ts on them: every page there, number for number. Its words (`AnalyticsWords`) as the web's
/// blocks (AnalyticsView's Head, DoneChart, Effort, Rhythm) render them for some of those pages, word for word. And the
/// AI summary: when it unlocks, what it is written from, what its card says, and how the demo server keeps it.
@MainActor
final class AnalyticsPageTests: XCTestCase {
    override func tearDown() {
        DayKey.weekStart = 1
        super.tearDown()
    }

    // MARK: The fixture

    struct Fixture: Decodable {
        let tasks: [Row]
        let pages: [PageCase]
        /// [most, top, step]
        let scale: [[Int]]
    }

    /// A task: its day, done or not, its size (none: nil) and who sized it.
    struct Row: Decodable {
        let date: DayKey
        let done: Bool
        let size: TaskSize?
        let by: SizeBy?

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            date = try c.decode(DayKey.self)
            done = try c.decode(Int.self) == 1
            size = TaskSize(rawValue: try c.decode(Int.self))
            let by = try c.decode(Int.self)
            self.by = by == 2 ? .ai : by == 1 ? .me : nil
        }
    }

    /// A page as numbers.ts works it out. Tallies are [done, open, planned, effort, sized, byAi, days, active, XS … XXL].
    struct PageCase: Decodable {
        let weekStart: Int
        let today: DayKey
        let view: String
        let offset: Int
        let first: DayKey?
        let range: [DayKey]
        let start: DayKey
        let end: DayKey
        let current: Bool
        let total: [Int]
        let versus: Versus
        let pace: Double?
        let leftOpen: Int
        let scale: [Int]
        let avg: Double
        let units: [UnitCase]
        let rhythm: RhythmCase

        var period: Stats.Period { Stats.Period(rawValue: view)! }
        var name: String { "\(view) \(offset) on \(today) (first day \(first?.description ?? "none"), weeks from \(weekStart))" }
    }

    struct Versus: Decodable, Equatable {
        let kind: String
        let diff: Int

        init(kind: String, diff: Int) {
            self.kind = kind
            self.diff = diff
        }

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            kind = try c.decode(String.self)
            diff = try c.decode(Int.self)
        }
    }

    /// A bar: its first and last day, whether it's now, past, future or before the first day ("0110"), its tally.
    struct UnitCase: Decodable {
        let start: DayKey
        let end: DayKey
        let bits: String
        let tally: [Int]

        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            start = try c.decode(DayKey.self)
            end = try c.decode(DayKey.self)
            bits = try c.decode(String.self)
            var tally: [Int] = []
            while !c.isAtEnd { tally.append(try c.decode(Int.self)) }
            self.tally = tally
        }
    }

    /// Rhythm: its first day, the month over each week (0 January … 11 December, as JavaScript counts), each day's step
    /// of gray ("x": outlined) and its tasks done.
    struct RhythmCase: Decodable {
        let from: DayKey
        let months: [Int?]
        let levels: String
        let done: [Int]
    }

    static let fixture: Fixture = {
        let url = Bundle(for: AnalyticsPageTests.self).url(forResource: "web-analytics", withExtension: "json")!
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()

    /// The fixture's tasks by day, as the web hands them to numbers.ts.
    static let days: [DayKey: [TaskItem]] = {
        var days: [DayKey: [TaskItem]] = [:]
        for (i, row) in fixture.tasks.enumerated() {
            let task = TaskItem(id: "t\(i)", date: row.date, title: "Task \(i)", notes: "", done: row.done, size: row.size, sizeBy: row.by,
                                createdAt: "2025-01-01T00:00:00.000Z", updatedAt: "2025-01-01T00:00:00.000Z")
            days[row.date, default: []].append(task)
        }
        return days
    }()

    static func page(_ c: PageCase) -> Stats.Page {
        DayKey.weekStart = c.weekStart
        return Stats.analytics(c.period, offset: c.offset, today: c.today, firstDay: c.first) { days[$0] ?? [] }
    }

    static func tally(_ t: Stats.Tally) -> [Int] {
        [t.done, t.open, t.planned, t.effort, t.sized, t.byAi, t.days, t.active] + t.levels
    }

    static func versus(_ v: Stats.Versus) -> Versus {
        switch v {
        case .early: Versus(kind: "early", diff: 0)
        case .first: Versus(kind: "first", diff: 0)
        case .now(let d): Versus(kind: "now", diff: d)
        case .before(let d): Versus(kind: "before", diff: d)
        }
    }

    /// One of the fixture's pages, by what it shows.
    static func pageCase(_ view: String, _ offset: Int, on today: String, first: String? = "2025-01-06", weekStart: Int = 1) -> PageCase {
        fixture.pages.first {
            $0.view == view && $0.offset == offset && $0.today == DayKey(today)! && $0.first == first.flatMap(DayKey.init) && $0.weekStart == weekStart
        }!
    }

    // MARK: The numbers

    func testTheFixtureCoversWhatThePageShows() {
        let pages = Self.fixture.pages
        XCTAssertEqual(Set(pages.map(\.view)), ["week", "month", "year"])
        XCTAssertEqual(Set(pages.map(\.versus.kind)), ["early", "first", "now", "before"])
        XCTAssertEqual(Set(pages.map(\.weekStart)), [0, 1])
        XCTAssertTrue(pages.contains { $0.first == nil })
        XCTAssertTrue(pages.contains { $0.pace == nil } && pages.contains { $0.pace != nil })
        XCTAssertTrue(Self.fixture.tasks.contains { $0.by == .ai } && Self.fixture.tasks.contains { $0.by == .me })
    }

    /// Every page of the fixture, as numbers.ts counts it: the period, the result and how it compares, the four numbers,
    /// each bar, the scale and the average, and the rhythm's sixteen weeks.
    func testEveryPageAsTheWebCountsIt() {
        for c in Self.fixture.pages {
            let page = Self.page(c)
            let at = c.name
            let range = Stats.analyticsRange(c.period, offset: c.offset, today: c.today)
            XCTAssertEqual([range.lowerBound, range.upperBound], c.range, at)
            XCTAssertEqual([page.start, page.end], [c.start, c.end], at)
            XCTAssertEqual(page.current, c.current, at)
            XCTAssertEqual(Self.tally(page.total), c.total, at)
            XCTAssertEqual(Self.versus(page.versus), c.versus, at)
            XCTAssertEqual(page.pace == nil, c.pace == nil, at)
            if let pace = page.pace, let expected = c.pace { XCTAssertEqual(pace, expected, accuracy: 1e-9, at) }
            XCTAssertEqual(page.leftOpen, c.leftOpen, at)
            XCTAssertEqual([page.scale.top, page.scale.step], c.scale, at)
            XCTAssertEqual(page.avg, c.avg, accuracy: 1e-9, at)

            XCTAssertEqual(page.units.count, c.units.count, at)
            for (u, e) in zip(page.units, c.units) {
                XCTAssertEqual([u.start, u.end], [e.start, e.end], at)
                XCTAssertEqual([u.now, u.past, u.future, u.before].map { $0 ? "1" : "0" }.joined(), e.bits, "\(at), \(u.start)")
                XCTAssertEqual(Self.tally(u.tally), e.tally, "\(at), \(u.start)")
            }

            let cells = page.rhythm.flatMap(\.cells)
            XCTAssertEqual(page.rhythm.count, Stats.rhythmWeeks, at)
            XCTAssertEqual(cells.count, Stats.rhythmWeeks * 7, at)
            XCTAssertEqual(cells.first?.day, c.rhythm.from, at)
            XCTAssertEqual(page.rhythm.map(\.month), c.rhythm.months.map { $0.map { $0 + 1 } }, at)
            XCTAssertEqual(cells.map { $0.level.map(String.init) ?? "x" }.joined(), c.rhythm.levels, at)
            XCTAssertEqual(cells.map(\.done), c.rhythm.done, at)
            XCTAssertEqual(cells.filter(\.today).map(\.day), cells.contains { $0.day == c.today } ? [c.today] : [], at)
        }
    }

    /// Three or four lines up the chart, whatever the most in a bar.
    func testTheScale() {
        for row in Self.fixture.scale {
            XCTAssertEqual(Stats.niceScale(row[0]), Stats.Scale(top: row[1], step: row[2]), "most \(row[0])")
        }
    }

    /// Only done tasks with a size count in Effort (an unsized one is counted as done, and named in the line under it);
    /// XS counts 0 and XXL 5; Claude's sizes are told apart from the person's.
    func testWhatEffortCounts() {
        let today = DayKey("2026-12-07")!
        let tasks = [
            TaskItem(id: "a", date: today, title: "A", notes: "", done: true, size: .xl, sizeBy: .ai, createdAt: "x", updatedAt: "x"),
            TaskItem(id: "b", date: today, title: "B", notes: "", done: true, size: .xs, sizeBy: .me, createdAt: "x", updatedAt: "x"),
            TaskItem(id: "c", date: today, title: "C", notes: "", done: true, createdAt: "x", updatedAt: "x"),
            TaskItem(id: "d", date: today, title: "D", notes: "", done: false, size: .xxl, createdAt: "x", updatedAt: "x"),
        ]
        let page = Stats.analytics(.week, offset: 0, today: today, firstDay: today) { $0 == today ? tasks : [] }
        XCTAssertEqual(Self.tally(page.total), [3, 1, 0, 4, 2, 1, 1, 1, 1, 0, 0, 0, 1, 0])
        XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: true), "2 of 3 tasks done have a size")
    }

    // MARK: The words

    /// This week, on the fixture's Monday, December 7, 2026: the result, its comparison and four numbers; each bar of the
    /// chart (today's done of all, the days ahead planned); Effort's line and columns; Rhythm's months and squares.
    func testTheWordsOfThisWeek() {
        let c = Self.pageCase("week", 0, on: "2026-12-07")
        let page = Self.page(c)
        let today = c.today
        let label = AnalyticsWords.label(page, today: today)
        XCTAssertEqual(label, "Dec 7 – 13")
        XCTAssertEqual(AnalyticsWords.name(page, offset: 0, today: today), "This week")
        XCTAssertEqual(Stats.num(page.total.done) + " " + AnalyticsWords.noun(page.total.done), "13 tasks done")
        let vs = AnalyticsWords.comparison(page)
        XCTAssertEqual(vs.text, "13 more than this time last week")
        XCTAssertEqual(vs.direction, .up)
        XCTAssertEqual(AnalyticsWords.figures(page).map { [$0.name, $0.value, $0.note] }, [
            ["Per day", "–", "through yesterday"], ["Active days", "1", "of 1 so far"], ["Effort", "33", "3 of 5 per task"],
            ["Left open", "0", "on days gone by"],
        ])

        XCTAssertEqual(AnalyticsWords.chartTitle(page.period), "Done per day")
        XCTAssertEqual(AnalyticsWords.legend(page), ["Done", "Planned"])
        XCTAssertEqual(AnalyticsWords.ticks(page.scale).map(\.label), ["0", "2", "4", "6"])
        XCTAssertEqual(AnalyticsWords.ticks(page.scale).map(\.position), [0, 33.33, 66.67, 100])
        XCTAssertEqual(AnalyticsWords.chartSummary(page, label: label), "Tasks done per day, Dec 7 – 13.")
        let bars = page.units.map { AnalyticsWords.bar($0, period: page.period, today: today) }
        XCTAssertEqual(bars.map(\.spoken), [
            "Today: 1 of 1 done", "Tuesday, Dec 8: 1 task planned", "Wednesday, Dec 9: 3 tasks planned",
            "Thursday, Dec 10: 2 tasks planned", "Friday, Dec 11: Nothing planned yet", "Saturday, Dec 12: 2 tasks planned",
            "Sunday, Dec 13: Nothing planned yet",
        ])
        XCTAssertEqual(bars.map(\.wide), ["Today", "Tue 8", "Wed 9", "Thu 10", "Fri 11", "Sat 12", "Sun 13"])
        XCTAssertEqual(bars.map(\.short), ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        XCTAssertEqual(page.units.map { AnalyticsWords.percent(Double($0.tally.done + $0.tally.open + $0.tally.planned), of: page.scale) },
                       [16.67, 33.33, 83.33, 83.33, 66.67, 66.67, 0])
        XCTAssertNil(AnalyticsWords.empty(page, label: label))

        XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: page.current), "11 of 13 tasks done have a size")
        XCTAssertEqual(TaskSize.allCases.map { AnalyticsWords.level($0, count: page.total.levels[$0.rawValue]).tip }, [
            "A minute · under 5 min · 3 tasks", "Light · under 30 min · 0 tasks", "Some effort · about an hour · 1 task",
            "Real work · a few hours · 0 tasks", "Hard · half a day · 4 tasks", "A big push · a day or more · 3 tasks",
        ])
        XCTAssertEqual(AnalyticsWords.level(.xxl, count: 3).spoken, "Size: XXL, A big push · a day or more: 3 tasks")
        XCTAssertEqual(TaskSize.allCases.map { [$0.tag, $0.word] }, [
            ["XS", "A minute"], ["S", "Light"], ["M", "Some effort"], ["L", "Real work"], ["XL", "Hard"], ["XXL", "A big push"],
        ])

        XCTAssertEqual(page.rhythm.map { $0.month.map { Dates.monthsShort[$0 - 1] } ?? "" },
                       ["", "Sep", "", "", "", "Oct", "", "", "", "Nov", "", "", "", "", "Dec", ""])
        XCTAssertEqual(Dates.weekdayNames(.letter), ["M", "T", "W", "T", "F", "S", "S"])
        let tips = page.rhythm.flatMap(\.cells).map { AnalyticsWords.tip($0, today: today) }
        XCTAssertEqual(tips.first, "Mon, Aug 24 · 2 done")
        XCTAssertEqual(tips.last, "Sun, Dec 13")
        XCTAssertEqual(Array(tips[tips.count - 10..<tips.count - 6]), ["Fri, Dec 4 · 1 done", "Sat, Dec 5 · nothing done",
                                                                        "Sun, Dec 6 · nothing done", "Today · 1 done"])
    }

    /// A week gone by whose every size was Claude's: the average, bars of done and left open with their effort, a day off.
    func testTheWordsOfAWeekGoneBy() {
        let c = Self.pageCase("week", -3, on: "2026-12-07")
        let page = Self.page(c)
        let label = AnalyticsWords.label(page, today: c.today)
        XCTAssertEqual(AnalyticsWords.name(page, offset: -3, today: c.today), "Nov 16 – 22")
        XCTAssertEqual(AnalyticsWords.comparison(page).text, "9 more than the week before")
        XCTAssertEqual(AnalyticsWords.figures(page).map { [$0.name, $0.value, $0.note] }, [
            ["Per day", "3", "on average"], ["Active days", "6", "of 7"], ["Effort", "53", "2.5 of 5 per task"], ["Left open", "9", "on days gone by"],
        ])
        XCTAssertEqual(AnalyticsWords.legend(page), ["Done", "Open"])
        XCTAssertEqual(AnalyticsWords.chartSummary(page, label: label), "Tasks done per day, Nov 16 – 22. Average 3.")
        XCTAssertEqual("avg " + AnalyticsWords.average(page.avg), "avg 3")
        XCTAssertEqual(AnalyticsWords.percent(page.avg, of: page.scale), 50)
        XCTAssertEqual(page.units.map { AnalyticsWords.bar($0, period: page.period, today: c.today).spoken }, [
            "Monday, Nov 16: 1 done · 1 left open, Effort 0 · 0 a task", "Tuesday, Nov 17: 3 done · 3 left open, Effort 13 · 4.3 a task",
            "Wednesday, Nov 18: 4 done · 2 left open, Effort 8 · 2 a task", "Thursday, Nov 19: 4 done · 2 left open, Effort 11 · 2.8 a task",
            "Friday, Nov 20: A day off", "Saturday, Nov 21: 5 done, Effort 11 · 2.2 a task", "Sunday, Nov 22: 4 done, Effort 10 · 2.5 a task",
        ])
        XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: page.current), "21 tasks done, sized by Claude")
        XCTAssertEqual(page.rhythm.map { $0.month.map { Dates.monthsShort[$0 - 1] } ?? "" },
                       ["Aug", "", "", "", "Sep", "", "", "", "Oct", "", "", "", "Nov", "", "", ""])
    }

    /// Last month: its days labelled on the 1st and every seventh day after, the average to a tenth.
    func testTheWordsOfLastMonth() {
        let c = Self.pageCase("month", -1, on: "2026-12-07")
        let page = Self.page(c)
        let label = AnalyticsWords.label(page, today: c.today)
        XCTAssertEqual(label, "November 2026")
        XCTAssertEqual(AnalyticsWords.name(page, offset: -1, today: c.today), "Last month")
        XCTAssertEqual(AnalyticsWords.comparison(page).text, "29 more than the month before")
        XCTAssertEqual(AnalyticsWords.figures(page).map(\.value), ["2.3", "21", "133", "35"])
        XCTAssertEqual(AnalyticsWords.figures(page).map(\.note), ["on average", "of 30", "2.4 of 5 per task", "on days gone by"])
        XCTAssertEqual(AnalyticsWords.ticks(page.scale).map(\.label), ["0", "5", "10", "15", "20"])
        XCTAssertEqual(AnalyticsWords.chartSummary(page, label: label), "Tasks done per day, November 2026. Average 2.3.")
        XCTAssertEqual(AnalyticsWords.percent(page.avg, of: page.scale), 11.33)
        let bars = page.units.map { AnalyticsWords.bar($0, period: page.period, today: c.today) }
        XCTAssertEqual(bars.map(\.wide).enumerated().filter { !$0.element.isEmpty }.map(\.element), ["1", "8", "15", "22", "29"])
        XCTAssertEqual(Array(bars.prefix(3).map(\.spoken)), ["Sunday, Nov 1: A day off", "Monday, Nov 2: 1 done", "Tuesday, Nov 3: 1 done · 1 left open"])
        XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: false), "55 of 68 tasks done have a size")
    }

    /// This year: a bar a month, this one "so far", the months ahead planned, every other month's label on a phone.
    func testTheWordsOfThisYear() {
        let c = Self.pageCase("year", 0, on: "2026-12-07")
        let page = Self.page(c)
        let label = AnalyticsWords.label(page, today: c.today)
        XCTAssertEqual(AnalyticsWords.name(page, offset: 0, today: c.today), "This year")
        XCTAssertEqual(AnalyticsWords.comparison(page).text, "7 fewer than this time last year")
        XCTAssertEqual(AnalyticsWords.comparison(page).direction, .down)
        XCTAssertEqual(AnalyticsWords.figures(page).map { [$0.name, $0.value, $0.note] }, [
            ["Per week", "11", "so far"], ["Active days", "221", "of 341 so far"], ["Effort", "1,167", "2.5 of 5 per task"],
            ["Left open", "329", "on days gone by"],
        ])
        XCTAssertEqual(AnalyticsWords.chartTitle(page.period), "Done per month")
        XCTAssertEqual(AnalyticsWords.chartSummary(page, label: label), "Tasks done per month, 2026. Average 47.")
        let bars = page.units.map { AnalyticsWords.bar($0, period: page.period, today: c.today) }
        XCTAssertEqual(bars.map(\.name).last, "December, so far")
        XCTAssertEqual(bars.map(\.wide), Dates.monthsShort)
        XCTAssertEqual(bars.map(\.minor), [false, true, false, true, false, true, false, true, false, true, false, false])
        XCTAssertEqual(bars.first?.lines, ["49 done · 34 left open", "Effort 86 · 2.5 a task"])
        XCTAssertEqual(bars.last?.lines, ["50 done · 4 open", "Effort 103 · 2.6 a task", "29 planned"])
        XCTAssertEqual(AnalyticsWords.percent(page.avg, of: page.scale), 31.45)
        XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: true), "469 of 569 tasks done have a size")
    }

    /// A year before the person's first day: before they started, no day to count a pace by, nothing done, nothing
    /// planned, and the way back.
    func testTheWordsOfAYearBeforeTheFirstDay() {
        let c = Self.pageCase("year", -3, on: "2026-12-07")
        let page = Self.page(c)
        let label = AnalyticsWords.label(page, today: c.today)
        XCTAssertEqual(AnalyticsWords.name(page, offset: -3, today: c.today), "2023")
        XCTAssertEqual(AnalyticsWords.comparison(page).text, "Before you started")
        XCTAssertNil(AnalyticsWords.comparison(page).direction)
        XCTAssertEqual(AnalyticsWords.figures(page).map { [$0.name, $0.value, $0.note] }, [
            ["Per week", "–", "on average"],
            ["Active days", "0", "of 0"],
            ["Effort", "0", "nothing done"],
            ["Left open", "0", "on days gone by"],
        ])
        XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: false), "Nothing done then")
        let empty = AnalyticsWords.empty(page, label: label)
        XCTAssertEqual(empty?.sentence, "Nothing was planned in 2023.")
        XCTAssertEqual(empty?.action, "Back to this year")
    }

    /// The other things Effort's line says, and the first period, the same as before, a week of another year.
    func testOtherWordsAsTheWebSaysThem() {
        let sized = Self.page(Self.pageCase("week", 0, on: "2026-11-15"))
        XCTAssertEqual(AnalyticsWords.effortNote(sized.total, current: true), "12 tasks done, sized by you")
        XCTAssertEqual(AnalyticsWords.comparison(sized).text, "The same as this time last week")
        let unsized = Self.page(Self.pageCase("week", -1, on: "2026-11-15"))
        XCTAssertEqual(AnalyticsWords.effortNote(unsized.total, current: false), "None of the 12 tasks done has a size yet")
        XCTAssertEqual(AnalyticsWords.figures(unsized)[2].value, "–")
        XCTAssertEqual(AnalyticsWords.figures(unsized)[2].note, "no sizes yet")
        let both = Self.page(Self.pageCase("week", -1, on: "2026-12-07"))
        XCTAssertEqual(AnalyticsWords.effortNote(both.total, current: false), "6 tasks done, sized by you and Claude")
        let first = Self.page(Self.pageCase("week", 0, on: "2026-12-07", first: nil))
        XCTAssertEqual(AnalyticsWords.comparison(first).text, "The first week here")
        let otherYear = Self.page(Self.pageCase("week", -3, on: "2026-01-01"))
        XCTAssertEqual(AnalyticsWords.label(otherYear, today: DayKey("2026-01-01")!), "Dec 8 – 14, 2025")
        let sunday = Self.page(Self.pageCase("week", 0, on: "2026-11-15", weekStart: 0))
        XCTAssertEqual(AnalyticsWords.effortNote(sunday.total, current: true), "17 tasks done, sized by Claude")
        XCTAssertEqual(Dates.weekdayNames(.letter), ["S", "M", "T", "W", "T", "F", "S"])

        // Days before the first one, on Rhythm.
        let later = Self.page(Self.pageCase("week", 0, on: "2026-12-07", first: "2026-10-14"))
        let tips = later.rhythm.flatMap(\.cells).map { AnalyticsWords.tip($0, today: DayKey("2026-12-07")!) }
        XCTAssertEqual(tips.first, "Mon, Aug 24 · before you started")
        XCTAssertEqual(tips.first { !$0.contains("before") }, "Wed, Oct 14 · 2 done")
    }

    /// Nothing at all in the period: a sentence over the empty chart, and no way from here to another page.
    func testNothingPlannedYet() {
        let today = DayKey("2026-12-07")!
        for (period, sentence) in [(Stats.Period.week, "Nothing planned this week yet."),
                                   (.month, "Nothing planned this month yet."),
                                   (.year, "Nothing planned this year yet.")] {
            let page = Stats.analytics(period, offset: 0, today: today, firstDay: nil) { _ in [] }
            let empty = AnalyticsWords.empty(page, label: AnalyticsWords.label(page, today: today))
            XCTAssertEqual(empty?.sentence, sentence)
            XCTAssertNil(empty?.action)
            XCTAssertEqual(AnalyticsWords.effortNote(page.total, current: true), "Nothing done yet")
            XCTAssertEqual(AnalyticsWords.figures(page)[2].note, "nothing done")
        }
    }

    // MARK: The summary

    func testWhenASummaryUnlocks() {
        XCTAssertEqual([SummaryInput.Period.week, .month, .year].map(\.unlock), [8, 32, 128])
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 5, since: nil), 3)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 10, since: nil), 0)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 10, since: 8), 6)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 20, since: 8), 0)
        XCTAssertEqual(SummaryInput.Period.month.toUnlock(done: 0, since: nil), 32)
    }

    /// What the summary says (AiSummary.tsx): what it will be, how close it is, why its button is off, what it costs,
    /// the server's own count, and when a summary was written.
    func testWhatTheSummarysCardSays() throws {
        let today = DayKey("2026-12-07")!
        let at = TaskItem.timestamp(today.date().addingTimeInterval(21 * 3600 + 5 * 60))
        let saved = SavedSummary(id: "s", period: "week", start: today, end: today.adding(days: 6), label: "Dec 7 – 13", done: 9,
                                 summary: AISummary(headline: "A good week.", points: ["One.", "Two."], next: "Rest."), tokens: 2800, createdAt: at)
        let none = SummaryState(current: nil, since: nil, total: 0)
        let written = SummaryState(current: saved, since: 9, total: 1)
        XCTAssertEqual(AnalyticsWords.summaryReading(.week), "Claude is reading your week…")
        XCTAssertEqual(AnalyticsWords.summaryLead(.week, current: true), "How this week is going, in a few lines, written by Claude.")
        XCTAssertEqual(AnalyticsWords.summaryLead(.week, current: false), "How that week went, in a few lines, written by Claude.")
        XCTAssertEqual(AnalyticsWords.summaryUnlock(.week, current: true, since: nil, remaining: 3),
                       "Unlocks once 8 tasks are done this week: 3 to go.")
        XCTAssertEqual(AnalyticsWords.summaryUnlock(.week, current: false, since: 9, remaining: 1),
                       "The next summary unlocks after 1 more task done that week.")
        XCTAssertEqual(AnalyticsWords.summaryUnlock(.month, current: true, since: nil, remaining: 31),
                       "Unlocks once 32 tasks are done this month: 31 to go.")
        XCTAssertEqual(AnalyticsWords.summaryMeta(saved, today: today), "Written \(AnalyticsWords.writtenAt(at, today: today)) · 2,800 tokens")
        XCTAssertEqual(AnalyticsWords.summaryAbout(name: "This week", label: "Dec 7 – 13"), "This week · Dec 7 – 13")
        XCTAssertEqual(AnalyticsWords.summaryAbout(name: "2026", label: "2026"), "2026")

        let why = { (state: SummaryState?, remaining: Int, left: Int?) in
            AnalyticsWords.summaryWhy(.week, current: true, state: state, remaining: remaining, left: left)
        }
        XCTAssertNil(why(nil, 0, 0))
        XCTAssertEqual(why(none, 3, nil), "Finish 3 more tasks this week to unlock the summary")
        XCTAssertEqual(why(none, 1, nil), "Finish 1 more task this week to unlock the summary")
        XCTAssertEqual(why(written, 8, nil), "Write again after 8 more tasks done this week")
        XCTAssertEqual(why(none, 0, 2999), "Not enough AI tokens left today. More tomorrow.")
        XCTAssertNil(why(none, 0, 3000))
        XCTAssertNil(why(none, 0, nil))

        XCTAssertEqual(AnalyticsWords.summaryPrice(left: nil), "About 3,000 tokens.")
        XCTAssertEqual(AnalyticsWords.summaryPrice(left: 41200), "About 3,000 tokens of your 41,200 left today.")
        XCTAssertEqual(AnalyticsWords.summaryLocked(.week, current: true, written: false, need: 8, done: 5),
                       "3 more tasks to finish this week before the summary.")
        XCTAssertEqual(AnalyticsWords.summaryLocked(.month, current: false, written: true, need: 64, done: 63),
                       "1 more task to finish that month before the next summary.")
        XCTAssertEqual(AnalyticsWords.next("week"), "Next week:")
        XCTAssertEqual(AnalyticsWords.next("year"), "Next year:")

        let (us, de) = (Locale(identifier: "en_US"), Locale(identifier: "de_DE"))
        XCTAssertEqual(AnalyticsWords.writtenAt(at, today: today, locale: us), "today at 9:05\u{202F}PM")
        XCTAssertEqual(AnalyticsWords.writtenAt(at, today: today.adding(days: 1), locale: us), "Dec 7, 9:05\u{202F}PM")
        XCTAssertEqual(AnalyticsWords.writtenAt(at, today: DayKey("2027-01-02")!, locale: us), "Dec 7, 2026, 9:05\u{202F}PM")
        // A device that writes 24 hours.
        XCTAssertEqual(AnalyticsWords.writtenAt(at, today: today.adding(days: 1), locale: de), "Dec 7, 21:05")
        XCTAssertEqual(AnalyticsWords.periodName("month"), "Month")
    }

    /// The same as the web's summary input for the demo's tasks on Friday, November 13, 2026, with the period's days (the
    /// day's last two are the big task in parts and the one Claude offers to split).
    func testWhatTheSummaryIsWrittenFrom() {
        let today = DayKey("2026-11-13")!
        let byDate = Dictionary(grouping: DemoBackend.sample(today: today), by: \.date).mapValues { TaskSorting.inOrder($0) }
        let input = Stats.summaryInput(.week, offset: 0, today: today, firstDay: byDate.keys.min()) { byDate[$0] ?? [] }
        XCTAssertEqual(input.period, .week)
        XCTAssertEqual(input.start, DayKey("2026-11-09")!)
        XCTAssertEqual(input.end, DayKey("2026-11-15")!)
        XCTAssertEqual(input.label, "Nov 9 – 15")
        XCTAssertTrue(input.current)
        XCTAssertEqual([input.done, input.planned, input.upcoming, input.activeDays, input.elapsedDays], [10, 19, 3, 5, 5])
        XCTAssertEqual(input.previous, .init(done: 18, planned: 19))
        XCTAssertEqual(input.series.map(\.label), ["Mon Nov 9", "Tue Nov 10", "Wed Nov 11", "Thu Nov 12", "Fri Nov 13 (today)", "Sat Nov 14", "Sun Nov 15"])
        XCTAssertEqual(input.series.map(\.planned), [4, 2, 3, 3, 7, 2, 1])
        XCTAssertEqual(input.weekdays, [])
        XCTAssertEqual(input.doneTitles.count, 10)
        XCTAssertEqual(input.openTitles.first?.title, "Write the about page")
        XCTAssertEqual(input.openTitles.first?.date, "Nov 13")

        let year = Stats.summaryInput(.year, offset: 0, today: today, firstDay: byDate.keys.min()) { byDate[$0] ?? [] }
        XCTAssertEqual([year.start, year.end], [DayKey("2026-01-01")!, DayKey("2026-12-31")!])
        XCTAssertEqual(year.series.map(\.label), Dates.monthsShort)
        XCTAssertEqual(year.weekdays.map(\.day), ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        XCTAssertNil(year.previous)

        // The request carries the period's days as the server reads them.
        let json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(input)) as! [String: Any]
        XCTAssertEqual(json["start"] as? String, "2026-11-09")
        XCTAssertEqual(json["end"] as? String, "2026-11-15")
    }

    /// The demo answers as the server does: a week's summary waits for 8 tasks done, is kept for the week, and the next
    /// one waits for 8 more.
    func testTheDemoKeepsAWeeksSummaryAndWaitsForMore() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        var tasks: [TaskItem] = []
        func finish(_ n: Int) async throws {
            for _ in 0..<n {
                let t = TaskItem(id: TaskItem.newID(), date: today, title: "Task \(tasks.count + 1)", notes: "", done: true, createdAt: "x", updatedAt: "x")
                try await backend.createTask(t, stepId: nil)
                tasks.append(t)
            }
        }
        func input() -> SummaryInput {
            Stats.summaryInput(.week, offset: 0, today: today, firstDay: today) { day in tasks.filter { $0.date == day } }
        }

        try await finish(5)
        do {
            _ = try await backend.summarize(input())
            XCTFail("A week with 5 done isn't ready")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 5, need: 8))
        }
        let before = try await backend.summaryState(period: .week, start: today)
        XCTAssertNil(before.current)
        XCTAssertNil(before.since)

        try await finish(3)
        let answer = try await backend.summarize(input())
        let saved = try XCTUnwrap(answer.saved)
        XCTAssertEqual(saved.done, 8)
        XCTAssertEqual([saved.start, saved.end], [today, today.adding(days: 6)])
        XCTAssertEqual(saved.label, "Dec 7 – 13")

        let after = try await backend.summaryState(period: .week, start: today)
        XCTAssertEqual(after.current?.id, saved.id)
        XCTAssertEqual(after.since, 8)
        XCTAssertEqual(after.total, 1)
        XCTAssertEqual(SummaryInput.Period.week.toUnlock(done: 8, since: after.since), 8)
        do {
            _ = try await backend.summarize(input())
            XCTFail("The next summary waits for 8 more")
        } catch let locked as SummaryLocked {
            XCTAssertEqual(locked, SummaryLocked(done: 8, need: 16))
        }

        let states = try await backend.summaryStates(["week:2026-12-07", "month:2026-12-01"])
        XCTAssertEqual(states["week:2026-12-07"]?.current?.id, saved.id)
        XCTAssertNil(states["month:2026-12-01"]?.current)
        XCTAssertEqual(states["month:2026-12-01"]?.total, 1)
    }

    /// The history, as the server keeps it: every summary, newest first; one deleted leaves its period without a summary
    /// while its next one still waits (the count it was written at stays), and deleting it twice is quiet.
    func testTheDemoKeepsTheHistory() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        var tasks: [TaskItem] = []
        for i in 0..<32 {
            let t = TaskItem(id: TaskItem.newID(), date: today, title: "Task \(i)", notes: "", done: true, createdAt: "x", updatedAt: "x")
            try await backend.createTask(t, stepId: nil)
            tasks.append(t)
        }
        let byDate = { (day: DayKey) in tasks.filter { $0.date == day } }
        let weekAnswer = try await backend.summarize(Stats.summaryInput(.week, offset: 0, today: today, firstDay: today, byDate: byDate))
        let monthAnswer = try await backend.summarize(Stats.summaryInput(.month, offset: 0, today: today, firstDay: today, byDate: byDate))
        let week = try XCTUnwrap(weekAnswer.saved)
        let month = try XCTUnwrap(monthAnswer.saved)
        let all = try await backend.summaries()
        XCTAssertEqual(all.map(\.id), [month.id, week.id])

        try await backend.deleteSummary(id: week.id)
        try await backend.deleteSummary(id: week.id)
        let left = try await backend.summaries()
        XCTAssertEqual(left.map(\.id), [month.id])
        let state = try await backend.summaryState(period: .week, start: today)
        XCTAssertNil(state.current)
        XCTAssertEqual(state.since, 32)
        XCTAssertEqual(state.total, 1)
    }

    func testTheBookKeepsWhatTheServerSays() async throws {
        let today = DayKey("2026-12-07")!
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        let book = SummaryBook()
        await book.preload(backend, account: "a", periods: [(.week, today), (.month, today.startOfMonth)])
        XCTAssertEqual(book.states[SummaryBook.key(account: "a", period: .week, start: today)], SummaryState(current: nil, since: nil, total: 0))
        XCTAssertNotNil(book.states["a:month:2026-12-01"])
        let loaded = await book.load(backend, account: "a", period: .year, start: DayKey("2026-01-01")!)
        XCTAssertTrue(loaded)
        XCTAssertNotNil(book.states["a:year:2026-01-01"])
    }

    /// A summary deleted in the history: its period shows none, the count it was written at stays, and every period of
    /// the account counts one fewer (another account's stay as they were).
    func testTheBookForgetsADeletedSummary() {
        let today = DayKey("2026-12-07")!
        let saved = SavedSummary(id: "s", period: "week", start: today, end: today.adding(days: 6), label: "Dec 7 – 13", done: 9,
                                 summary: AISummary(headline: "H", points: [], next: ""), tokens: 1, createdAt: "x")
        let book = SummaryBook()
        book.keep(SummaryState(current: saved, since: 9, total: 2), for: "a:week:2026-12-07")
        book.keep(SummaryState(current: nil, since: nil, total: 2), for: "a:month:2026-12-01")
        book.keep(SummaryState(current: nil, since: nil, total: 5), for: "b:week:2026-12-07")
        book.forget("s", account: "a")
        XCTAssertEqual(book.states["a:week:2026-12-07"], SummaryState(current: nil, since: 9, total: 1))
        XCTAssertEqual(book.states["a:month:2026-12-01"], SummaryState(current: nil, since: nil, total: 1))
        XCTAssertEqual(book.states["b:week:2026-12-07"], SummaryState(current: nil, since: nil, total: 5))
    }

    /// A summary written: its period shows it from the count it was written at, and every period of the account counts
    /// one more, so History shows wherever it's opened (another account's stay as they were).
    func testTheBookCountsAWrittenSummaryEverywhere() {
        let today = DayKey("2026-11-23")!
        let saved = SavedSummary(id: "s", period: "week", start: today, end: today.adding(days: 6), label: "Nov 23 – 29", done: 22,
                                 summary: AISummary(headline: "H", points: [], next: ""), tokens: 1, createdAt: "x")
        let book = SummaryBook()
        book.keep(SummaryState(current: nil, since: nil, total: 0), for: "a:week:2026-11-23")
        book.keep(SummaryState(current: nil, since: 20, total: 1), for: "a:week:2026-11-30")
        book.keep(SummaryState(current: nil, since: nil, total: 5), for: "b:week:2026-11-23")
        book.wrote(saved, for: "a:week:2026-11-23", account: "a", had: nil)
        XCTAssertEqual(book.states["a:week:2026-11-23"], SummaryState(current: saved, since: 22, total: 1))
        XCTAssertEqual(book.states["a:week:2026-11-30"], SummaryState(current: nil, since: 20, total: 2))
        XCTAssertEqual(book.states["b:week:2026-11-23"], SummaryState(current: nil, since: nil, total: 5))
    }

    /// Signing out or deleting the account leaves no summary in memory, nor a period marked as being written.
    func testTheBookForgetsEverythingWhenTheAccountGoes() {
        let book = SummaryBook()
        book.keep(SummaryState(current: nil, since: nil, total: 2), for: "a:week:2026-12-07")
        book.began("a:month:2026-12-01")
        book.reset()
        XCTAssertTrue(book.states.isEmpty)
        XCTAssertTrue(book.writing.isEmpty)
    }
}
