import EventKit
import XCTest
@testable import Hyperanchor

/// The person's calendars, read for the day. (It needs a device whose calendars may be read: `xcrun simctl privacy <udid> grant
/// calendar app.hyperanchor`; without that it is skipped.)
@MainActor
final class CalendarDeskTests: XCTestCase {
    private let day = DayKey("2027-03-10")!
    private var made: [EKEvent] = []
    private var desk: CalendarDesk!

    override func setUp() async throws {
        desk = CalendarDesk(samples: false)
        try XCTSkipUnless(desk.permission == .allowed, "its calendars may not be read here")
        try XCTSkipIf(desk.store.defaultCalendarForNewEvents == nil, "it has no calendar")
    }

    override func tearDown() async throws { for event in made { try? desk.store.remove(event, span: .thisEvent) } }

    private func put(_ title: String, _ from: Date, _ to: Date, allDay: Bool = false) throws {
        let event = EKEvent(eventStore: desk.store)
        (event.title, event.startDate, event.endDate, event.isAllDay, event.calendar) = (title, from, to, allDay, desk.store.defaultCalendarForNewEvents)
        try desk.store.save(event, span: .thisEvent)
        made.append(event)
    }

    func testTheEventsOfADay() async throws {
        let from = day.date(), hour: TimeInterval = 3600
        try put("Dentist", from.addingTimeInterval(14.5 * hour), from.addingTimeInterval(15 * hour))
        try put("Call", from.addingTimeInterval(9 * hour), from.addingTimeInterval(9.5 * hour))
        try put("Birthday", from, from.addingTimeInterval(24 * hour - 1), allDay: true)
        try put("Trip", from.addingTimeInterval(-5 * hour), from.addingTimeInterval(30 * hour))
        await desk.read(day.adding(days: -1)...day.adding(days: 1), without: [])
        XCTAssertEqual(desk.days[day]?.map(\.title), ["Birthday", "Trip", "Call", "Dentist"], "what has the whole day comes first")
        XCTAssertNil(desk.days[day]?[1].start, "the trip has all of its second day")
        XCTAssertEqual(desk.days[day.adding(days: 1)]?.map(\.title), ["Trip"])
        XCTAssertEqual(desk.days[day.adding(days: 1)]?.first?.end, from.addingTimeInterval(30 * hour))
        let call = try XCTUnwrap(desk.days[day]?[2])
        XCTAssertTrue(desk.isOver(call, now: from.addingTimeInterval(10 * hour)))
        XCTAssertTrue(desk.isOn(call, now: from.addingTimeInterval(9.2 * hour)))
        // A calendar left out isn't read.
        await desk.read(day...day, without: [made[0].calendar.calendarIdentifier])
        XCTAssertNil(desk.days[day]?.first { $0.title == "Call" })
    }
}
