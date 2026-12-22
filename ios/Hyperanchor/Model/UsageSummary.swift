import Foundation

// What Usage draws from the last days, apart from how it's drawn, so it can be checked: the web's sums and its chart's
// scale (usage.ts), and which day is being read (`LastDays` in UsageSheet.tsx).

/// The figures: today against the allowance, a day on average, the last seven days, the busiest day, the days with AI.
struct UsageSummary {
    let limit: Int
    /// Today's share of the allowance, 0…1.
    let share: Double
    /// Tokens a day on average over the days shown.
    let perDay: Int
    /// The last seven days' tokens.
    let week: Int
    /// The day that used the most, if any used anything.
    let busiest: Usage.Day?
    /// Days that used anything, and requests in all.
    let active: Int
    let requests: Int
    let days: Int

    /// The web's `DAILY_TOKENS`, until the server says.
    static let allowance = 15_000

    init(usage: Usage?, days: Int) {
        let history = usage?.history ?? []
        let today = usage?.today
        self.days = days
        limit = today.map { $0.limit > 0 ? $0.limit : Self.allowance } ?? Self.allowance
        share = today.map { $0.limit > 0 ? min(1, Double($0.used) / Double($0.limit)) : 0 } ?? 0
        let total = history.reduce(0) { $0 + $1.tokens }
        perDay = Int((Double(total) / Double(max(1, days))).rounded())
        week = history.suffix(7).reduce(0) { $0 + $1.tokens }
        busiest = history.reduce(nil as Usage.Day?) { best, day in day.tokens > (best?.tokens ?? 0) ? day : best }
        active = history.count { $0.tokens > 0 }
        requests = history.reduce(0) { $0 + $1.requests }
    }

    /// "4,480", as the web writes it.
    static func count(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// "1 token", "4,480 tokens".
    static func tokens(_ n: Int) -> String { "\(count(n)) \(n == 1 ? "token" : "tokens")" }

    /// "1 request", "12 requests".
    static func requests(_ n: Int) -> String { "\(count(n)) \(n == 1 ? "request" : "requests")" }

    /// "Nov 14" for a UTC day key.
    static func dayLabel(_ key: String) -> String {
        DayKey(key).map(Dates.short) ?? key
    }

    /// When the allowance starts over (midnight UTC), on the person's own clock: "1:00 AM".
    static func resetsAt(now: Date = .now) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let next = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now)) ?? now
        return next.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "en_US")))
    }
}

/// The chart's scale (`chartScale` in usage.ts). It is the day's allowance, or the busiest day when that went past it: the
/// busiest bar is then the full height and none is taller, and the allowance's dashed line moves down instead.
struct UsageScale: Equatable {
    /// How tall the chart of the last days is, in points.
    static let plot: CGFloat = 132

    private let limit: Int
    private let most: Int

    init(days: [Usage.Day], limit: Int) {
        self.limit = limit
        most = max(1, limit, days.map(\.tokens).max() ?? 0)
    }

    private func height(_ tokens: Int) -> CGFloat {
        (CGFloat(tokens) / CGFloat(most) * Self.plot).rounded()
    }

    /// A day's bar: whole points, at least 2 for a day that used anything.
    func bar(_ tokens: Int) -> CGFloat {
        tokens > 0 ? min(Self.plot, max(2, height(tokens))) : 0
    }

    /// The allowance's line, from the top of the chart.
    var line: CGFloat { Self.plot - height(limit) }
}

/// Which of the last days is being read (its number, today last): the one that was pressed stays until it's pressed again;
/// a finger that slides takes the reading along; the iPad's pointer reads a day as it comes to it, and as it leaves the
/// day that was pressed comes back. nil: none, and the heading says the average.
struct DayReading: Equatable {
    /// The day that was pressed, or where the finger stopped.
    private(set) var kept: Int?
    /// The day under the pointer.
    private var over: Int?
    /// The bar the pointer is on, so that a day it only happens to rest on (one just let go) isn't read again.
    private var column: Int?

    var day: Int? { over ?? kept }

    /// A tap, or a click.
    mutating func press(_ i: Int) {
        kept = kept == i ? nil : i
        over = nil
        column = i
    }

    /// A finger held on the chart, moving along it.
    mutating func slide(to i: Int) {
        kept = i
        over = nil
    }

    /// The pointer, coming to a day or moving within it.
    mutating func point(at i: Int) {
        if i != column { over = i }
        column = i
    }

    /// The pointer, gone from the chart.
    mutating func leave() {
        over = nil
        column = nil
    }
}
