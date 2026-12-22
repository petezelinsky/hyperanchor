import Foundation

/// An app connected to Hyperanchor through its connector (`/mcp`), as Settings lists it.
struct ConnectedApp: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// ISO 8601 timestamps.
    let connectedAt: String
    let usedAt: String?
    /// Whether it's Claude itself, and not another app that uses the connector (Claude Code, Cursor); missing from servers
    /// older than this app.
    var claude: Bool?

    var isClaude: Bool { claude ?? (name == "Claude") }

    /// When it was used last, as the web says it: "Last used today at 9:41 AM", before today "Last used Dec 10";
    /// "Connected …" until it has been used, and "Connected just now" for its first two minutes.
    /// The time is written as the device writes it (24 hours, say).
    func status(now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let connected = Self.date(connectedAt) else { return "" }
        if now.timeIntervalSince(connected) < 120 { return "Connected just now" }
        let used = usedAt.flatMap(Self.date)
        let when = used ?? connected
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let stamp = calendar.isDate(when, inSameDayAs: now) ? "today at \(when.formatted(time))" : Dates.short(DayKey(when, calendar: calendar))
        return used == nil ? "Connected \(stamp)" : "Last used \(stamp)"
    }

    private static func date(_ iso: String) -> Date? {
        (try? Date(iso, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(iso, strategy: Date.ISO8601FormatStyle()))
    }
}
