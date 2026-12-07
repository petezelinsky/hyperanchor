import XCTest
@testable import Hyperanchor

/// The Roadmap's panel for a goal or a stretch of days, as the web's (`panelOf`, `bars` and `shifted` in
/// src/components/roadmap/words.ts on the same data): how far along, every task with what became of it and its size, the
/// days as bars, and the goal or stretch before and after.
final class RoadmapPanelTests: XCTestCase {
    private let W = RoadmapFixture.A

    override func setUp() {
        super.setUp()
        DayKey.weekStart = 1
    }

    /// Checks a panel: its words (over, title, sum, why, empty), link, meter, rows ("#title|count|now" for a day's or a
    /// group's head, "title:state:goal:note:size" for a task), bars ("label/open/done/flags": t done on top, e an empty day,
    /// n today) and their tips, and where the arrows lead.
    private func panel(_ pick: RoadmapPick, head: [String], link: RoadmapPanel.Link?, meter: (Double?, String, String)?, rows: [String],
                       bars: [String] = [], tips: [String] = [], earlier: RoadmapPick?, later: RoadmapPick?,
                       file: StaticString = #filePath, line: UInt = #line) {
        let p = RoadmapPanel(pick, world: W, today: RoadmapFixture.today)
        XCTAssertEqual([p.over, p.title, p.sum, p.why, p.empty], head, file: file, line: line)
        XCTAssertEqual(p.link, link, file: file, line: line)
        XCTAssertEqual(p.meter == nil, meter == nil, "meter", file: file, line: line)
        if let m = p.meter, let want = meter {
            if let pct = m.pct, let w = want.0 { XCTAssertEqual(pct, w, accuracy: 1e-3, file: file, line: line) } else {
                XCTAssertEqual(m.pct == nil, want.0 == nil, "pct", file: file, line: line)
            }
            XCTAssertEqual([m.m0, m.m1], [want.1, want.2], file: file, line: line)
        }
        let said = p.rows.map { row -> String in
            switch row {
            case .head(_, let title, let count, let now): return "#\(title)|\(count)|\(now)"
            case .task(let t):
                let state = t.state == .done ? "done" : t.state == .left ? "left" : "todo"
                return "\(t.title):\(state):\(t.tag):\(t.note):\(t.size.map { String($0.rawValue) } ?? "-")"
            }
        }
        XCTAssertEqual(said, rows, file: file, line: line)
        XCTAssertEqual(p.bars.map { "\($0.label)/\(Int($0.open))/\(Int($0.done))/\($0.doneOnTop ? "t" : "")\($0.empty ? "e" : "")\($0.now ? "n" : "")" }, bars,
                       file: file, line: line)
        XCTAssertEqual(p.bars.map(\.tip), tips, file: file, line: line)
        XCTAssertEqual(RoadmapPanel.shifted(pick, by: -1, world: W), earlier, "earlier", file: file, line: line)
        XCTAssertEqual(RoadmapPanel.shifted(pick, by: 1, world: W), later, "later", file: file, line: line)
    }

    func testAGoalWithStepsBothWays() {
        panel(.goal("g1"),
              head: ["Goal", "Half-marathon in April", "Due Apr 30, 2027 · 144 days left", "Run 21 km.", ""],
              link: .goal("g1"), meter: (44.6809, "21 steps done", "26 planned"),
              rows: [
                  "#Next|26 steps|false", "O2:todo::Today:4", "P20800:todo::In 6 days:4", "P20808:todo::In 14 days:0",
                  "P20816:todo::In 22 days:2", "P20824:todo::In 30 days:4", "P20832:todo::In 38 days:0", "P20840:todo::In 46 days:2",
                  "P20848:todo::In 54 days:4", "P20856:todo::In 62 days:0", "P20864:todo::In 70 days:2", "P20872:todo::In 78 days:4",
                  "P20880:todo::In 86 days:0", "P20888:todo::In 94 days:2", "P20896:todo::In 102 days:4", "P20904:todo::In 110 days:0",
                  "P20912:todo::In 118 days:2", "P20920:todo::In 126 days:4", "P20928:todo::In 134 days:0", "P20936:todo::In 142 days:2",
                  "P20944:todo::In 150 days:4", "P20952:todo::In 158 days:0", "P20960:todo::In 166 days:2", "P20968:todo::In 174 days:4",
                  "P20976:todo::In 182 days:0", "P20984:todo::In 190 days:2", "P20992:todo::In 198 days:4", "#Done|21 steps|false",
                  "T20793-3:done::Dec 6:5", "T20790-0:done::Dec 3:0", "T20788-2:done::Dec 1:4", "T20784-0:done::Nov 27:1",
                  "T20783-1:done::Nov 26:3", "T20778-0:done::Nov 21:2", "T20777-1:done::Nov 20:4", "T20772-0:done::Nov 15:3",
                  "T20770-2:done::Nov 13:0", "T20765-1:done::Nov 8:-", "T20763-3:done::Nov 6:3", "T20760-0:done::Nov 3:5",
                  "T20758-2:done::Nov 1:2", "T20754-0:done::Oct 28:-", "T20753-1:done::Oct 27:1", "T20748-0:done::Oct 22:0",
                  "T20747-1:done::Oct 21:2", "T20742-0:done::Oct 16:1", "T20740-2:done::Oct 14:5", "T20735-1:done::Oct 9:4",
                  "T20733-3:done::Oct 7:1",
              ],
              earlier: .goal("g2"), later: .goal("g3"))
    }

    func testAGoalNearlyThere() {
        panel(.goal("g2"),
              head: ["Goal", "Portfolio site", "Due Feb 28, 2027 · 83 days left", "", ""],
              link: .goal("g2"), meter: (87.5, "7 steps done", "1 planned"),
              rows: [
                  "#Next|1 step|false", "O4:todo::Today:3", "#Done|7 steps|false", "D1:done::Dec 7:2", "T20780-1:done::Nov 23:0",
                  "T20778-3:done::Nov 21:4", "T20763-0:done::Nov 6:1", "T20762-1:done::Nov 5:3", "T20745-0:done::Oct 19:4",
                  "T20743-2:done::Oct 17:1",
              ],
              earlier: .goal("g6"), later: .goal("g1"))
    }

    func testAGoalNotStarted() {
        panel(.goal("g3"),
              head: ["Goal", "Speak Polish at the market", "Due ~ May · 175 days left", "", ""],
              link: .goal("g3"), meter: (0, "0 steps done", "9 planned"),
              rows: [
                  "#Next|9 steps|false", "P20796:todo::In 2 days:0", "P20820:todo::In 26 days:0", "P20844:todo::In 50 days:0",
                  "P20868:todo::In 74 days:0", "P20892:todo::In 98 days:0", "P20916:todo::In 122 days:0", "P20940:todo::In 146 days:0",
                  "P20964:todo::In 170 days:0", "P20988:todo::In 194 days:0",
              ],
              earlier: .goal("g1"), later: .goal("g5"))
    }

    func testAGoalReached() {
        panel(.goal("g4"),
              head: ["Goal reached", "Read 12 books this year", "Reached Nov 28", "One a month.", "No steps yet"],
              link: .goal("g4"), meter: nil,
              rows: [],
              earlier: nil, later: .goal("g6"))
    }

    func testAGoalWithNoDateIsTheLast() {
        panel(.goal("g5"),
              head: ["Goal", "Sleep by 11", "No rush", "", "No steps yet"],
              link: .goal("g5"), meter: nil,
              rows: [],
              earlier: .goal("g3"), later: nil)
    }

    func testAnOverdueGoal() {
        panel(.goal("g6"),
              head: ["Goal", "Tax return", "Due Dec 1 · Overdue", "", "No steps yet"],
              link: .goal("g6"), meter: nil,
              rows: [],
              earlier: .goal("g4"), later: .goal("g2"))
    }

    func testToday() {
        panel(.stretch(.init(kind: .day, a: 20794, b: 20795)),
              head: ["Today", "Monday, December 7", "2 of 6 done · effort 3", "", ""],
              link: .day(DayKey("2026-12-07")!), meter: (33.3333, "", ""),
              rows: [
                  "O4:todo:Portfolio site::3", "O1:todo:::1", "O2:todo:Half-marathon in April::4", "O3:todo:::-",
                  "D1:done:Portfolio site::2", "D2:done:::-",
              ],
              earlier: .stretch(.init(kind: .day, a: 20793, b: 20794)), later: .stretch(.init(kind: .day, a: 20795, b: 20796)))
    }

    func testADayWithATaskLeftOpen() {
        panel(.stretch(.init(kind: .day, a: 20790, b: 20791)),
              head: ["4 days ago", "Thursday, December 3", "3 done · effort 4 · 1 left open", "", ""],
              link: .day(DayKey("2026-12-03")!), meter: (75, "", ""),
              rows: [
                  "L20790:left::Left open:-", "T20790-0:done:Half-marathon in April::0", "T20790-1:done:::3", "T20790-2:done:::-",
              ],
              earlier: .stretch(.init(kind: .day, a: 20789, b: 20790)), later: .stretch(.init(kind: .day, a: 20791, b: 20792)))
    }

    func testAFreeDayAhead() {
        panel(.stretch(.init(kind: .day, a: 20798, b: 20799)),
              head: ["In 4 days", "Friday, December 11", "A free day", "", "Nothing planned here yet."],
              link: .day(DayKey("2026-12-11")!), meter: nil,
              rows: [],
              earlier: .stretch(.init(kind: .day, a: 20797, b: 20798)), later: .stretch(.init(kind: .day, a: 20799, b: 20800)))
    }

    func testTheFirstDay() {
        panel(.stretch(.init(kind: .day, a: 20732, b: 20733)),
              head: ["62 days ago", "Tuesday, October 6", "2 done · effort 6", "", ""],
              link: .day(DayKey("2026-10-06")!), meter: (100, "", ""),
              rows: ["T20732-0:done:::5", "T20732-1:done:::1"],
              earlier: nil, later: .stretch(.init(kind: .day, a: 20733, b: 20734)))
    }

    func testTheLastDay() {
        panel(.stretch(.init(kind: .day, a: 21011, b: 21012)),
              head: ["In 217 days", "Monday, July 12, 2027", "A free day", "", "Nothing planned here yet."],
              link: .day(DayKey("2027-07-12")!), meter: nil,
              rows: [],
              earlier: .stretch(.init(kind: .day, a: 21010, b: 21011)), later: nil)
    }

    func testThisWeek() {
        panel(.stretch(.init(kind: .week, a: 20794, b: 20801)),
              head: ["Week 50 · this week", "Dec 7 – 13", "2 done · effort 3 · 7 to go", "", ""],
              link: nil, meter: nil,
              rows: [
                  "#Today|2 of 6|true", "O4:todo:Portfolio site::3", "O1:todo:::1", "O2:todo:Half-marathon in April::4", "O3:todo:::-",
                  "D1:done:Portfolio site::2", "D2:done:::-", "#Wed, Dec 9|1 task|false", "P20796:todo:Speak Polish at the market::0",
                  "#Thu, Dec 10|1 task|false", "X1:todo:::0", "#Sun, Dec 13|1 task|false", "P20800:todo:Half-marathon in April::4",
              ],
              bars: ["M/54/28/n", "T/2/0/te", "W/14/0/", "T/14/0/", "F/2/0/te", "S/2/0/te", "S/14/0/"],
              tips: [
                  "Today · 2 of 6 done · effort 3", "Tue, Dec 8 · nothing planned", "Wed, Dec 9 · 1 task planned",
                  "Thu, Dec 10 · 1 task planned", "Fri, Dec 11 · nothing planned", "Sat, Dec 12 · nothing planned",
                  "Sun, Dec 13 · 1 task planned",
              ],
              earlier: .stretch(.init(kind: .week, a: 20787, b: 20794)), later: .stretch(.init(kind: .week, a: 20801, b: 20808)))
    }

    func testAQuietWeekBeforeTheRoad() {
        panel(.stretch(.init(kind: .week, a: 20725, b: 20732)),
              head: ["Week 40", "Sep 29 – Oct 5", "A quiet week", "", "Nothing here: a rest."],
              link: nil, meter: nil,
              rows: [],
              bars: ["T/2/0/te", "W/2/0/te", "T/2/0/te", "F/2/0/te", "S/2/0/te", "S/2/0/te", "M/2/0/te"],
              tips: [
                  "Tue, Sep 29 · a day off", "Wed, Sep 30 · a day off", "Thu, Oct 1 · a day off", "Fri, Oct 2 · a day off",
                  "Sat, Oct 3 · a day off", "Sun, Oct 4 · a day off", "Mon, Oct 5 · a day off",
              ],
              earlier: nil, later: .stretch(.init(kind: .week, a: 20732, b: 20739)))
    }

    func testThisMonth() {
        panel(.stretch(.init(kind: .month, a: 20788, b: 20819)),
              head: ["2026 · this month", "December", "16 done · effort 36 · 11 to go · 1 left open", "", ""],
              link: nil, meter: nil,
              rows: [
                  "#Tue, Dec 1|4 done|false", "T20788-0:done:::5", "T20788-1:done:::1", "T20788-2:done:Half-marathon in April::4",
                  "T20788-3:done:::0", "#Wed, Dec 2|1 done|false", "T20789-0:done:::-", "#Thu, Dec 3|3 done|false",
                  "L20790:left::Left open:-", "T20790-0:done:Half-marathon in April::0", "T20790-1:done:::3", "T20790-2:done:::-",
                  "#Sat, Dec 5|2 done|false", "T20792-0:done:::2", "T20792-1:done:::5", "#Sun, Dec 6|4 done|false", "T20793-0:done:::3",
                  "T20793-1:done:::-", "T20793-2:done:::2", "T20793-3:done:Half-marathon in April::5", "#Today|2 of 6|true",
                  "O4:todo:Portfolio site::3", "O1:todo:::1", "O2:todo:Half-marathon in April::4", "O3:todo:::-",
                  "D1:done:Portfolio site::2", "D2:done:::-", "#Wed, Dec 9|1 task|false", "P20796:todo:Speak Polish at the market::0",
                  "#Thu, Dec 10|1 task|false", "X1:todo:::0", "#Sun, Dec 13|1 task|false", "P20800:todo:Half-marathon in April::4",
                  "#Thu, Dec 17|1 task|false", "P20804:todo:::2", "#Mon, Dec 21|1 task|false", "P20808:todo:Half-marathon in April::0",
                  "#Fri, Dec 25|1 task|false", "P20812:todo:::4", "#Tue, Dec 29|1 task|false", "P20816:todo:Half-marathon in April::2",
              ],
              bars: [
                  "/0/56/t", "/0/14/t", "/12/42/", "/2/0/te", "/0/28/t", "/0/56/t", "7/54/28/n", "/2/0/te", "/14/0/", "/14/0/", "/2/0/te",
                  "/2/0/te", "/14/0/", "14/2/0/te", "/2/0/te", "/2/0/te", "/14/0/", "/2/0/te", "/2/0/te", "/2/0/te", "21/14/0/", "/2/0/te",
                  "/2/0/te", "/2/0/te", "/14/0/", "/2/0/te", "/2/0/te", "28/2/0/te", "/14/0/", "/2/0/te", "/2/0/te",
              ],
              tips: [
                  "Tue, Dec 1 · 4 done · effort 10", "Wed, Dec 2 · 1 done · effort 1", "Thu, Dec 3 · 3 done, 1 left open · effort 4",
                  "Fri, Dec 4 · a day off", "Sat, Dec 5 · 2 done · effort 7", "Sun, Dec 6 · 4 done · effort 11",
                  "Today · 2 of 6 done · effort 3", "Tue, Dec 8 · nothing planned", "Wed, Dec 9 · 1 task planned",
                  "Thu, Dec 10 · 1 task planned", "Fri, Dec 11 · nothing planned", "Sat, Dec 12 · nothing planned",
                  "Sun, Dec 13 · 1 task planned", "Mon, Dec 14 · nothing planned", "Tue, Dec 15 · nothing planned",
                  "Wed, Dec 16 · nothing planned", "Thu, Dec 17 · 1 task planned", "Fri, Dec 18 · nothing planned",
                  "Sat, Dec 19 · nothing planned", "Sun, Dec 20 · nothing planned", "Mon, Dec 21 · 1 task planned",
                  "Tue, Dec 22 · nothing planned", "Wed, Dec 23 · nothing planned", "Thu, Dec 24 · nothing planned",
                  "Fri, Dec 25 · 1 task planned", "Sat, Dec 26 · nothing planned", "Sun, Dec 27 · nothing planned",
                  "Mon, Dec 28 · nothing planned", "Tue, Dec 29 · 1 task planned", "Wed, Dec 30 · nothing planned",
                  "Thu, Dec 31 · nothing planned",
              ],
              earlier: .stretch(.init(kind: .month, a: 20758, b: 20788)), later: .stretch(.init(kind: .month, a: 20819, b: 20850)))
    }

    func testAMonthAhead() {
        panel(.stretch(.init(kind: .month, a: 20819, b: 20850)),
              head: ["2027", "January", "8 planned", "", ""],
              link: nil, meter: nil,
              rows: [
                  "#Sat, Jan 2|1 task|false", "P20820:todo:Speak Polish at the market::0", "#Wed, Jan 6|1 task|false",
                  "P20824:todo:Half-marathon in April::4", "#Sun, Jan 10|1 task|false", "P20828:todo:::2", "#Thu, Jan 14|1 task|false",
                  "P20832:todo:Half-marathon in April::0", "#Mon, Jan 18|1 task|false", "P20836:todo:::4", "#Fri, Jan 22|1 task|false",
                  "P20840:todo:Half-marathon in April::2", "#Tue, Jan 26|1 task|false", "P20844:todo:Speak Polish at the market::0",
                  "#Sat, Jan 30|1 task|false", "P20848:todo:Half-marathon in April::4",
              ],
              bars: [
                  "/2/0/te", "/84/0/", "/2/0/te", "4/2/0/te", "/2/0/te", "/84/0/", "/2/0/te", "/2/0/te", "/2/0/te", "/84/0/", "11/2/0/te",
                  "/2/0/te", "/2/0/te", "/84/0/", "/2/0/te", "/2/0/te", "/2/0/te", "18/84/0/", "/2/0/te", "/2/0/te", "/2/0/te", "/84/0/",
                  "/2/0/te", "/2/0/te", "25/2/0/te", "/84/0/", "/2/0/te", "/2/0/te", "/2/0/te", "/84/0/", "/2/0/te",
              ],
              tips: [
                  "Fri, Jan 1 · nothing planned", "Sat, Jan 2 · 1 task planned", "Sun, Jan 3 · nothing planned",
                  "Mon, Jan 4 · nothing planned", "Tue, Jan 5 · nothing planned", "Wed, Jan 6 · 1 task planned",
                  "Thu, Jan 7 · nothing planned", "Fri, Jan 8 · nothing planned", "Sat, Jan 9 · nothing planned",
                  "Sun, Jan 10 · 1 task planned", "Mon, Jan 11 · nothing planned", "Tue, Jan 12 · nothing planned",
                  "Wed, Jan 13 · nothing planned", "Thu, Jan 14 · 1 task planned", "Fri, Jan 15 · nothing planned",
                  "Sat, Jan 16 · nothing planned", "Sun, Jan 17 · nothing planned", "Mon, Jan 18 · 1 task planned",
                  "Tue, Jan 19 · nothing planned", "Wed, Jan 20 · nothing planned", "Thu, Jan 21 · nothing planned",
                  "Fri, Jan 22 · 1 task planned", "Sat, Jan 23 · nothing planned", "Sun, Jan 24 · nothing planned",
                  "Mon, Jan 25 · nothing planned", "Tue, Jan 26 · 1 task planned", "Wed, Jan 27 · nothing planned",
                  "Thu, Jan 28 · nothing planned", "Fri, Jan 29 · nothing planned", "Sat, Jan 30 · 1 task planned",
                  "Sun, Jan 31 · nothing planned",
              ],
              earlier: .stretch(.init(kind: .month, a: 20788, b: 20819)), later: .stretch(.init(kind: .month, a: 20850, b: 20878)))
    }
}
