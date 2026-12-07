import XCTest
@testable import Hyperanchor

/// The Roadmap's panel for a goal, a day, a week and a month, word for word as the board's `panel`, `sumOf` and `bars`
/// say them for `RoadmapFixture`.
final class RoadmapPanelTests: XCTestCase {
    private let W = RoadmapFixture.world()
    private let today = RoadmapFixture.today

    /// A row as the node run printed it: a head "[title|count|now]", a task "title:state#tag~note=size".
    private func rows(_ p: RoadmapPanel) -> [String] {
        p.rows.map { row in
            switch row {
            case .head(let t, let n, let now): "[\(t)|\(n)\(now ? "|now" : "")]"
            case .task(let t):
                t.title + ":" + (t.state == .done ? "done" : t.state == .left ? "left" : "todo") + (t.tag.isEmpty ? "" : "#" + t.tag)
                    + (t.note.isEmpty ? "" : "~" + t.note) + (t.size.map { "=" + $0.tag } ?? "")
            }
        }
    }

    /// A bar as the node run printed it: "label/open/done", "^" when the done part is on top, "e" for an empty day.
    private func bars(_ p: RoadmapPanel) -> String {
        p.bars.map { b in
            "\(b.label)/\(b.open > 0 || b.empty ? String(Int(b.open)) : "")/\(b.done > 0 ? String(Int(b.done)) : "")\(b.doneOnTop ? "^" : "")\(b.empty ? "e" : "")"
        }.joined(separator: " ")
    }

    private func stretch(_ kind: RoadmapPick.Stretch.Kind, _ a: Int, _ b: Int) -> RoadmapPanel { RoadmapPanel(.stretch(.init(kind: kind, a: a, b: b)), world: W) }

    func testAGoalAhead() {
        let p = RoadmapPanel(.goal("g1"), world: W)
        XCTAssertEqual(p.kind, .goal)
        XCTAssertEqual([p.over, p.title, p.sum, p.why, p.empty], ["Goal", "Half-marathon in April", "Due Apr 30 · 144 days left", "Run 21 km.", ""])
        XCTAssertEqual(p.meter!, 0.447, accuracy: 5e-4)
        XCTAssertEqual([p.m0, p.m1], ["21 steps done", "26 planned"])
        let r = rows(p)
        XCTAssertEqual(r.count, 1 + 12 + 1 + 21)
        XCTAssertEqual(Array(r.prefix(4)), ["[Next|26 steps]", "O2:todo~Today=XL", "P20800:todo~In 6 days=XL", "P20808:todo~In 14 days=XS"])
        XCTAssertEqual(r[12], "P20880:todo~In 86 days=XS")
        XCTAssertEqual(Array(r[13...16]), ["[Done|21 steps]", "T20793-3:done~Dec 6=XXL", "T20790-0:done~Dec 3=XS", "T20788-2:done~Dec 1=XL"])
        XCTAssertEqual(r[23], "T20765-1:done~Nov 8")
        XCTAssertEqual(r.last, "T20733-3:done~Oct 7=S")
    }

    func testAGoalReachedAndOneWithNothingDoneYet() {
        let books = RoadmapPanel(.goal("g4"), world: W)
        XCTAssertEqual([books.over, books.title, books.sum, books.why, books.empty, books.m0, books.m1],
                       ["Goal reached", "Read 12 books this year", "Reached Nov 28", "One a month.", "No steps yet", "0 steps done", ""])
        XCTAssertNil(books.meter)
        XCTAssertTrue(books.rows.isEmpty)
        let polish = RoadmapPanel(.goal("g3"), world: W)
        XCTAssertEqual([polish.sum, polish.m0, polish.m1], ["Due May 31 · 175 days left", "0 steps done", "9 planned"])
        XCTAssertEqual(polish.meter, 0)
        XCTAssertEqual(rows(polish).prefix(3), ["[Next|9 steps]", "P20796:todo~In 2 days=XS", "P20820:todo~In 26 days=XS"])
    }

    func testDays() {
        let t = stretch(.day, today, today + 1)
        XCTAssertEqual([t.over, t.title, t.sum, t.empty], ["Today", "Monday, December 7", "2 of 6 done · effort 2", ""])
        XCTAssertEqual(t.meter!, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(rows(t), ["O2:todo#Half-marathon in April=XL", "O4:todo#Portfolio site=L", "O1:todo=S", "O3:todo",
                                 "D1:done#Portfolio site=M", "D2:done"])
        XCTAssertTrue(t.bars.isEmpty)
        let past = stretch(.day, today - 5, today - 4)
        XCTAssertEqual([past.over, past.title, past.sum], ["5 days ago", "Wednesday, December 2", "1 done"])
        XCTAssertEqual(rows(past), ["T20789-0:done"])
        XCTAssertEqual(stretch(.day, today - 2, today - 1).sum, "2 done · effort 7")
        let free = stretch(.day, today + 1, today + 2)
        XCTAssertEqual([free.over, free.title, free.sum, free.empty], ["Tomorrow", "Tuesday, December 8", "A free day", "Nothing planned here yet."])
        XCTAssertNil(free.meter)
        let off = stretch(.day, 20791, 20792)
        XCTAssertEqual([off.sum, off.empty], ["A day off", "Nothing here: a rest."])
    }

    func testWeeks() {
        let now = stretch(.week, today, today + 7)
        XCTAssertEqual([now.over, now.title, now.sum], ["Week 50 · this week", "Dec 7 – 13", "2 done · effort 2 · 6 to go"])
        XCTAssertEqual(rows(now), ["[Today|2 of 6|now]", "O2:todo#Half-marathon in April=XL", "O4:todo#Portfolio site=L", "O1:todo=S", "O3:todo",
                                   "D1:done#Portfolio site=M", "D2:done", "[Wed, Dec 9|1 task]", "P20796:todo#Speak Polish at the market=XS",
                                   "[Sun, Dec 13|1 task]", "P20800:todo#Half-marathon in April=XL"])
        XCTAssertEqual(bars(now), "M/54/28 T/2/^e W/14/ T/2/^e F/2/^e S/2/^e S/14/")
        XCTAssertEqual(now.bars.prefix(3).map(\.tip), ["Today · 2 of 6 done · effort 2", "Tue, Dec 8 · nothing planned", "Wed, Dec 9 · 1 task planned"])
        XCTAssertNil(now.meter)

        let last = stretch(.week, today - 7, today)
        XCTAssertEqual([last.over, last.title, last.sum], ["Week 49", "Nov 30 – Dec 6", "16 done · effort 34 · 1 left open"])
        XCTAssertEqual(bars(last), "M//42^ T//84^ W//21^ T/19/63 F/2/^e S//42^ S//84^")
        XCTAssertEqual(last.bars.map(\.tip), ["Mon, Nov 30 · 2 done · effort 4", "Tue, Dec 1 · 4 done · effort 10", "Wed, Dec 2 · 1 done",
                                              "Thu, Dec 3 · 3 done, 1 left open · effort 3", "Fri, Dec 4 · a day off", "Sat, Dec 5 · 2 done · effort 7",
                                              "Sun, Dec 6 · 4 done · effort 10"])
        XCTAssertEqual(rows(last), ["[Mon, Nov 30|2 done]", "T20787-0:done=XL", "T20787-1:done=XS",
                                    "[Tue, Dec 1|4 done]", "T20788-0:done=XXL", "T20788-1:done=S", "T20788-2:done#Half-marathon in April=XL", "T20788-3:done=XS",
                                    "[Wed, Dec 2|1 done]", "T20789-0:done",
                                    "[Thu, Dec 3|3 done]", "T20790-0:done#Half-marathon in April=XS", "T20790-1:done=L", "T20790-2:done", "L20790:left~Left open",
                                    "[Sat, Dec 5|2 done]", "T20792-0:done=M", "T20792-1:done=XXL",
                                    "[Sun, Dec 6|4 done]", "T20793-0:done=L", "T20793-1:done", "T20793-2:done=M", "T20793-3:done#Half-marathon in April=XXL"])

        let next = stretch(.week, today + 7, today + 14)
        XCTAssertEqual([next.over, next.sum], ["Week 51", "1 planned"])
        XCTAssertEqual(rows(next), ["[Thu, Dec 17|1 task]", "P20804:todo=M"])
        XCTAssertEqual(bars(next), "M/2/^e T/2/^e W/2/^e T/84/ F/2/^e S/2/^e S/2/^e")
    }

    func testMonths() {
        let dec = stretch(.month, DayKey(year: 2026, month: 12, day: 1).ordinal, DayKey(year: 2027, month: 1, day: 1).ordinal)
        XCTAssertEqual([dec.over, dec.title, dec.sum], ["2026 · this month", "December", "16 done · effort 32 · 10 to go · 1 left open"])
        XCTAssertEqual(bars(dec), "//56^ //14^ /12/42 /2/^e //28^ //56^ 7/54/28 /2/^e /14/ /2/^e /2/^e /2/^e /14/ 14/2/^e /2/^e /2/^e /14/ /2/^e /2/^e "
                       + "/2/^e 21/14/ /2/^e /2/^e /2/^e /14/ /2/^e /2/^e 28/2/^e /14/ /2/^e /2/^e")
        XCTAssertEqual(rows(dec).first, "[Tue, Dec 1|4 done]")
        XCTAssertEqual(rows(dec).last, "P20816:todo#Half-marathon in April=M")
        let march = stretch(.month, DayKey(year: 2027, month: 3, day: 1).ordinal, DayKey(year: 2027, month: 4, day: 1).ordinal)
        XCTAssertEqual([march.over, march.title, march.sum], ["2027", "March", "8 planned"])
        XCTAssertEqual(bars(march), "1/2/^e /2/^e /84/ /2/^e /2/^e /2/^e /84/ 8/2/^e /2/^e /2/^e /84/ /2/^e /2/^e /2/^e 15/84/ /2/^e /2/^e /2/^e /84/ "
                       + "/2/^e /2/^e 22/2/^e /84/ /2/^e /2/^e /2/^e /84/ /2/^e 29/2/^e /2/^e /84/")
    }

    func testMovingAlongGoalsAndStretches() {
        XCTAssertEqual(RoadmapPanel.goalOrder(W), ["g4", "g2", "g1", "g3"])
        XCTAssertEqual(RoadmapPanel.shift(.goal("g4"), by: 1, world: W), .goal("g2"))
        XCTAssertTrue(RoadmapPanel.canShift(.goal("g4"), by: 1, world: W))
        XCTAssertNil(RoadmapPanel.shift(.goal("g4"), by: -1, world: W))
        XCTAssertFalse(RoadmapPanel.canShift(.goal("g4"), by: -1, world: W))
        XCTAssertNil(RoadmapPanel.shift(.goal("g3"), by: 1, world: W))
        XCTAssertEqual(RoadmapPanel.shift(.goal("g2"), by: 1, world: W), .goal("g1"))

        let dec = RoadmapPick.stretch(.init(kind: .month, a: 20788, b: 20819))
        XCTAssertEqual(RoadmapPanel.shift(dec, by: 1, world: W), .stretch(.init(kind: .month, a: 20819, b: 20850)))
        let first = RoadmapPick.stretch(.day(W.T0))
        XCTAssertFalse(RoadmapPanel.canShift(first, by: -1, world: W))
        XCTAssertNil(RoadmapPanel.shift(first, by: -1, world: W))
        let week = RoadmapPick.stretch(.init(kind: .week, a: today, b: today + 7))
        XCTAssertTrue(RoadmapPanel.canShift(week, by: -1, world: W))
        XCTAssertEqual(RoadmapPanel.shift(week, by: -1, world: W), .stretch(.init(kind: .week, a: 20787, b: 20794)))
        let lastDay = RoadmapPick.stretch(.day(W.last - 1))
        XCTAssertFalse(RoadmapPanel.canShift(lastDay, by: 1, world: W))
        XCTAssertNil(RoadmapPanel.shift(lastDay, by: 1, world: W))
    }
}
