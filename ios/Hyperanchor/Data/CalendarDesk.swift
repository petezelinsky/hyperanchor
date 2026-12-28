import EventKit
import Observation

/// Something on the person's calendar, on one of its days.
struct DayEvent: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    /// When it begins and ends that day; nil: it has the whole day.
    var start: Date?
    var end: Date?
    /// What iOS knows it by.
    var event: String?
}

/// What is on the person's calendars, over the tasks of the day: whatever their iPhone has, Apple's, Google's, Outlook's. It is off until
/// it is asked for; iOS then asks too. It is read on the device and stays there.
@MainActor
@Observable
final class CalendarDesk {
    enum Permission { case unasked, allowed, denied }

    private(set) var permission = Permission.unasked
    private(set) var days: [DayKey: [DayEvent]] = [:]
    /// Something was changed in a calendar since.
    private(set) var changes = 0
    /// Made up ones, for the demo.
    let samples: Bool

    @ObservationIgnored private let reader = CalendarReader()

    init(samples: Bool) {
        self.samples = samples
        guard !samples else { return }
        look()
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.changes += 1 }
        }
    }

    func look() {
        guard !samples else { return }
        permission = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .authorized: .allowed
        case .notDetermined: .unasked
        default: .denied
        }
    }

    @discardableResult
    func ask() async -> Bool {
        if samples { permission = .allowed } else {
            _ = await reader.ask()
            look()
        }
        return permission == .allowed
    }

    /// The calendars there are, for choosing among them.
    var store: EKEventStore { reader.store }

    /// Reads some days, without the calendars that are left out.
    func read(_ range: ClosedRange<DayKey>, without hidden: Set<String>) async {
        guard permission == .allowed else { return }
        let keys = stride(from: range.lowerBound.ordinal, through: range.upperBound.ordinal, by: 1).map(DayKey.init(ordinal:))
        let found = samples ? Self.made(keys) : await reader.events(on: keys, without: hidden)
        guard !Task.isCancelled else { return }
        for day in keys where days[day] != found[day] { days[day] = found[day] }
    }

    func forget() { days = [:] }

    /// Over, on a day that is today.
    func isOver(_ event: DayEvent, now: Date) -> Bool { !samples && event.end.map { $0 <= now } ?? false }
    func isOn(_ event: DayEvent, now: Date) -> Bool { !samples && event.start.map { $0 <= now } ?? false && event.end.map { $0 > now } ?? false }

    private static func made(_ days: [DayKey]) -> [DayKey: [DayEvent]] {
        days.reduce(into: [:]) { out, day in
            func at(_ hour: Int, _ minute: Int = 0) -> Date { day.date().addingTimeInterval(TimeInterval(hour * 3600 + minute * 60)) }
            guard !day.isWeekend else { return }
            out[day] = [DayEvent(id: "a\(day)", title: DemoWords.here("Team call"), start: at(11), end: at(11, 30)),
                        DayEvent(id: "b\(day)", title: DemoWords.here("Lunch with Anna"), start: at(13, 30), end: at(14, 30))]
        }
    }
}

/// Reading takes a moment, and isn't done where the screen is drawn. (iOS's calendars may be read from anywhere.)
private final class CalendarReader: Sendable {
    nonisolated(unsafe) let store = EKEventStore()

    func ask() async -> Bool {
        await withCheckedContinuation { done in store.requestFullAccessToEvents { yes, _ in done.resume(returning: yes) } }
    }

    func events(on days: [DayKey], without hidden: Set<String>) async -> [DayKey: [DayEvent]] {
        guard let first = days.first, let last = days.last else { return [:] }
        return await Task.detached(priority: .userInitiated) { [store] in
            let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
            guard !calendars.isEmpty else { return [:] }
            let all = store.events(matching: store.predicateForEvents(withStart: first.date(), end: last.adding(days: 1).date(), calendars: calendars))
            var out: [DayKey: [DayEvent]] = [:]
            for event in all where Self.counts(event) {
                for day in days {
                    let from = day.date(), to = day.adding(days: 1).date()
                    guard event.startDate < to, event.endDate > from || event.startDate >= from else { continue }
                    // (A trip of three days has the whole of the second.)
                    let whole = event.isAllDay || (event.startDate < from && event.endDate >= to)
                    out[day, default: []].append(DayEvent(id: "\(event.eventIdentifier ?? event.title ?? "")\(event.startDate.timeIntervalSince1970)\(day)",
                                                          title: event.title ?? "", start: whole ? nil : max(event.startDate, from), end: whole ? nil : min(event.endDate, to),
                                                          event: event.eventIdentifier))
                }
            }
            return out.mapValues { $0.sorted { ($0.start ?? .distantPast, $0.title) < ($1.start ?? .distantPast, $1.title) } }
        }.value
    }

    /// Not one that was called off or turned down, nor the holidays of a calendar that is only followed.
    private static func counts(_ event: EKEvent) -> Bool {
        guard event.status != .canceled, event.title?.isEmpty == false else { return false }
        if event.isAllDay, event.calendar?.type == .subscription { return false }
        return event.attendees?.first { $0.isCurrentUser }?.participantStatus != .declined
    }
}
