import Foundation

/// Why listening ended: the person stopped it, a long silence, the time ran out, or something in the way.
enum ListenStop: Sendable, Equatable {
    case stopped, silence, limit
    /// The microphone isn't allowed (Settings → Privacy).
    case denied
    /// Speech recognition isn't allowed (listening on the device).
    case recognitionDenied
    case noMicrophone
    /// Listening on the device needs a connection here.
    case network
    case error
}

/// How long listening runs, and what it costs (src/lib/allowance.ts): a minute at most, then what was said is written
/// down and sorted by itself; less once the day's AI tokens run low, so what was said can still be heard and sorted.
enum Speaking {
    /// The longest one listening runs.
    static let longest: TimeInterval = 60
    /// The least time worth listening for: about one short task ("Call the bank tomorrow").
    static let least: TimeInterval = 5
    /// The last seconds are counted down, so listening's end by itself is never a surprise.
    static let countdown: TimeInterval = 10
    /// About what speaking costs from start to finish, with a little to spare: hearing it (about 20 tokens a second,
    /// the words written down included) and sorting what it says (1,900 set aside, and about six a second).
    private static let base = 2100
    private static let perSecond = 30

    /// How long someone can speak on `left` of today's tokens; under `least` there's nothing worth starting.
    static func seconds(left: Int) -> TimeInterval {
        // (the web's Math.floor: a negative remainder rounds down, then it is held at 0)
        let raw = Int((Double(left - base) / Double(perSecond)).rounded(.down))
        return TimeInterval(max(0, min(Int(longest), raw)))
    }

    /// When the day's tokens start over: the next midnight, UTC.
    static func resets(after now: Date = .now) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now))!
    }

    /// Seconds left before listening ends by itself, as the caption counts them (never under one while it listens).
    static func remaining(cap: TimeInterval, elapsed: TimeInterval) -> Int {
        max(1, Int((cap - elapsed).rounded(.up)))
    }

    /// Whether the caption counts down: the last `countdown` seconds.
    static func countingDown(cap: TimeInterval, elapsed: TimeInterval) -> Bool {
        TimeInterval(remaining(cap: cap, elapsed: elapsed)) <= countdown
    }
}
