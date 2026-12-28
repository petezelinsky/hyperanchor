import Foundation

/// Today's tasks as the Today widget shows them. The app writes it to the shared App Group container
/// whenever today's tasks change; the widget only reads it.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable {
        var title: String
        var done: Bool
    }

    /// "YYYY-MM-DD" — the day the snapshot is for.
    var day: String
    var tasks: [Item]
    var signedIn: Bool
    /// The chosen accent and its track, light and dark, as 0xRRGGBB.
    var accent: [UInt32]
    var track: [UInt32]

    static let appGroup = "group.app.hyperanchor"

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appending(path: "widget-today.json")
    }

    /// `date`'s day as `day` is written, in the Gregorian calendar whatever the device counts in (`DayKey.calendar`).
    static func day(of date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// What the gallery shows: a day with two things done (they aren't named) and three to go.
    static var placeholder: WidgetSnapshot {
        WidgetSnapshot(
            day: "",
            tasks: [Item(title: "", done: true), Item(title: "", done: true)]
                + [tr("Read 20 pages"), tr("Call Mom"), tr("30-minute walk")].map { Item(title: $0, done: false) },
            signedIn: true,
            accent: [0x171717, 0xEDEDED],
            track: [0xE2E2E2, 0x2E2E2E]
        )
    }
}
