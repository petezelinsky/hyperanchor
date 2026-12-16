import Foundation

/// The Usage window's sums, apart from how they're drawn (usage.ts on the web): the chart's scale against the day's
/// allowance, the figures under it, and the words its numbers are written in.
enum UsageChart {
    /// One day of the history (oldest first, today last): its UTC day ("2026-11-20"), tokens and requests.
    struct Day: Hashable, Sendable {
        let day: String
        let tokens: Int
        let requests: Int
    }

    /// How many days the chart shows.
    static let days = 14
    /// How tall the chart is, in points.
    static let plot = 132
    /// The day's allowance when the server hasn't said (`DAILY_TOKENS`).
    static let allowance = 15_000

    /// The chart's scale: the day's allowance, or the busiest day when that went past it. The busiest bar is then the
    /// chart's full height and none is taller, and the allowance's dashed line moves down instead. Bars are whole
    /// points, at least 2 for a day that used anything.
    struct Scale: Equatable {
        /// What the chart's full height stands for, in tokens.
        let top: Int
        let limit: Int

        func bar(_ tokens: Int) -> Int {
            guard tokens > 0, top > 0 else { return 0 }
            let height = Int((Double(tokens) / Double(top) * Double(UsageChart.plot)).rounded())
            return min(UsageChart.plot, max(2, height))
        }

        /// The allowance's line, in points from the chart's top.
        var line: Int {
            guard top > 0 else { return 0 }
            return UsageChart.plot - Int((Double(limit) / Double(top) * Double(UsageChart.plot)).rounded())
        }
    }

    static func scale(_ days: [Day], limit: Int) -> Scale {
        Scale(top: max(limit, days.map(\.tokens).max() ?? 0), limit: limit)
    }

    /// The figures under the chart.
    struct Figures: Equatable {
        /// Tokens a day, on average.
        let average: Int
        /// The last 7 days' tokens.
        let week: Int
        /// The day that used the most (the first of equals); nil while nothing has been used.
        let busiest: Day?
        /// Days that used anything.
        let active: Int
        let requests: Int
    }

    static func figures(_ days: [Day]) -> Figures {
        var total = 0
        var requests = 0
        var active = 0
        var busiest: Day?
        for d in days {
            total += d.tokens
            requests += d.requests
            if d.tokens > 0 { active += 1 }
            if d.tokens > (busiest?.tokens ?? 0) { busiest = d }
        }
        let average = days.isEmpty ? 0 : Int((Double(total) / Double(days.count)).rounded())
        let week = days.suffix(7).reduce(0) { $0 + $1.tokens }
        return Figures(average: average, week: week, busiest: busiest, active: active, requests: requests)
    }

    /// "8,160", as the web writes numbers.
    static func count(_ n: Int) -> String {
        n.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// "1 token", "8,160 tokens".
    static func tokens(_ n: Int) -> String {
        "\(count(n)) \(n == 1 ? "token" : "tokens")"
    }

    /// "1 request", "43 requests".
    static func requests(_ n: Int) -> String {
        "\(count(n)) \(n == 1 ? "request" : "requests")"
    }

    /// "Nov 20" for a day of the history.
    static func label(_ day: String) -> String {
        DayKey(day).map(Dates.short) ?? day
    }

    /// When the day's allowance starts over (the next midnight, UTC), on the person's own clock: "1:00 AM".
    static func resetsAt(_ now: Date = .now) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let next = utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now)) ?? now
        return next.formatted(.dateTime.hour().minute().locale(Locale(identifier: "en_US")))
    }
}
