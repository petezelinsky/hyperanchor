import XCTest
@testable import Hyperanchor

/// The week, month or year that Analytics and its AI summary are about (`AnalyticsPeriod`), and what the app keeps of the
/// summary's sidebar.
@MainActor
final class AnalyticsPeriodTests: XCTestCase {
    /// A Wednesday.
    private let today = DayKey("2026-12-09")!

    private func period(_ kind: Stats.Period = .week, _ offset: Int = 0) -> AnalyticsPeriod {
        AnalyticsPeriod(account: "a", period: kind, offset: offset, today: today, weekStart: 1)
    }

    func testItsFirstDayAndItsName() {
        let cases: [(kind: Stats.Period, offset: Int, start: String, name: String)] = [
            (.week, 0, "2026-12-07", "This week"), (.week, -1, "2026-11-30", "Last week"), (.week, -3, "2026-11-16", "Nov 16 – 22"),
            (.month, 0, "2026-12-01", "This month"), (.month, -3, "2026-09-01", "September 2026"),
            (.year, -1, "2025-01-01", "Last year"), (.year, -2, "2024-01-01", "2024"),
        ]
        for c in cases {
            let it = period(c.kind, c.offset)
            XCTAssertEqual(it.start, DayKey(c.start), c.name)
            XCTAssertEqual(it.name, c.name)
            XCTAssertEqual(it.summary, "a:\(c.kind.rawValue):\(c.start)")
        }
    }

    /// Its summary comes with the one before it and with those of the periods running now.
    func testTheSummariesReadTogether() {
        XCTAssertEqual(period(.week, -3).summaries.map { "\($0.period.rawValue):\($0.start)" },
                       ["week:2026-11-16", "week:2026-11-09", "week:2026-12-07", "month:2026-12-01", "year:2026-01-01"])
    }

    /// Before its days have come it has no numbers: they would be half there. Then it counts what the page shows.
    func testItsNumbersComeWithItsDays() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = RecordingBackend()
        let monday = DayKey("2026-12-07")!
        for (i, day) in [monday, monday, today].enumerated() {
            await backend.put(TaskItem(id: "\(i)", date: day, title: "Task \(i)", notes: "", done: i != 1, createdAt: "\(i)", updatedAt: ""))
        }
        let store = TaskStore(backend: backend, cache: TaskCache(directory: folder, account: "a"))
        let week = period()
        XCTAssertNil(week.page(store))
        XCTAssertNil(week.done(store))
        await store.load(monday...today)
        XCTAssertNil(week.done(store), "the week before is still to come")

        await store.load(week.range)
        XCTAssertEqual(week.done(store), 2)
        XCTAssertEqual(week.page(store)?.total.done, 2)
        XCTAssertEqual(week.summaryInput(store).done, 2)
        XCTAssertEqual(week.summaryInput(store).openTitles.map(\.title), ["Task 1"])
        XCTAssertEqual(week.blank.total.done, 0)
        XCTAssertEqual(week.blank.units.count, 7, "as many days as there will be")
    }

    /// The sidebar comes back as wide as it was left; a width it can't have gives way to the usual one.
    func testTheSidebarsWidthIsKept() throws {
        let name = "app.hyperanchor.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.summaryWidth, SummaryWidth.usual)
        prefs.summaryWidth = 452
        prefs.summaryOpen = true
        XCTAssertEqual(Preferences(defaults: defaults).summaryWidth, 452)
        XCTAssertTrue(Preferences(defaults: defaults).summaryOpen)
        defaults.set(9000.0, forKey: "summaryWidth")
        XCTAssertEqual(Preferences(defaults: defaults).summaryWidth, SummaryWidth.usual)
    }
}
