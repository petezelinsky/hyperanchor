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

/// When a recording ends by itself (`Recorder.watch` in src/components/voice/recorder.ts): the meter tells a voice from
/// a pause, so listening stops after ten seconds of silence once the person has spoken (a pause to think never ends
/// it), after fifteen of nothing at all, and at `longest` in any case (a minute, or less when tokens run low).
struct SilenceWatch {
    /// A silence this long after something was said ends the listening: longer than a pause to think.
    static let afterWords: TimeInterval = 10
    /// Nothing said at all for this long: there's no point in listening on.
    static let atStart: TimeInterval = 15
/// The meter's level that counts as a voice, and the lower one it has to fall under to count as a pause.
    static let voiceOn: Float = 0.16
    static let voiceOff: Float = 0.08
    static let hold: TimeInterval = 0.6

    /// What changed at one look: whether a voice is heard now (when that changed), and whether to stop.
    struct Step: Equatable {
        var speaking: Bool?
        var stop: ListenStop?
    }

    let started: TimeInterval
    /// Seconds before listening ends by itself; it can be changed while listening (today's tokens, heard again).
    var longest: TimeInterval
    private(set) var voiceAt: TimeInterval
    private(set) var spoke = false
    private(set) var speaking = false

    init(started: TimeInterval, longest: TimeInterval = Speaking.longest) {
        self.started = started
        self.longest = longest
        voiceAt = started
    }

    /// One look at the meter (ten a second): its `level` (0…1) and whether any sound has reached it yet.
    mutating func update(level: Float, live: Bool, now: TimeInterval) -> Step {
        if now - started >= longest { return Step(stop: .limit) }
        // While no sound has come through there's no telling a pause from a voice: listening waits for Done.
        guard live else { return Step() }
        let voice = level > (speaking ? Self.voiceOff : Self.voiceOn)
        if voice {
            voiceAt = now
            spoke = true
        }
        var step = Step()
        let speakingNow = voice || now - voiceAt < Self.hold
        if speakingNow != speaking {
            speaking = speakingNow
            step.speaking = speakingNow
        }
        if spoke ? now - voiceAt > Self.afterWords : now - started > Self.atStart { step.stop = .silence }
        return step
    }

    /// Whether a finished recording is worth writing down: long enough, and not only silence (by the meter's account)
    /// when listening ended by itself. When the person pressed Done it is sent anyway: a quiet voice may still be there.
    static func worthSending(reason: ListenStop, seconds: Double, bytes: Int, live: Bool, spoke: Bool) -> Bool {
        bytes > 0 && seconds >= 0.6 && !(live && !spoke && reason != .stopped)
    }
}

/// When listening on the device ends by itself (`Dictation.waitForSilence` in src/components/voice/dictation.ts): the
/// words tell, not the meter. Ten seconds after the last words, fifteen with none at all, `longest` in any case.
struct WordsWatch {
    static let afterWords: TimeInterval = 10
    static let atStart: TimeInterval = 15
    /// Words arriving count as speaking for this long.
    static let hold: TimeInterval = 0.7

    let started: TimeInterval
    /// Seconds before listening ends by itself (a minute, or less when today's tokens run low).
    var longest: TimeInterval
    private(set) var wordsAt: TimeInterval?

    init(started: TimeInterval, longest: TimeInterval = Speaking.longest) {
        self.started = started
        self.longest = longest
    }

    mutating func heard(at now: TimeInterval) {
        wordsAt = now
    }

    func speaking(at now: TimeInterval) -> Bool {
        wordsAt.map { now - $0 < Self.hold } ?? false
    }

    /// Whether to stop now; `anything` tells whether any words have been heard so far.
    func stop(at now: TimeInterval, anything: Bool) -> ListenStop? {
        if now - started >= longest { return .limit }
        if anything { return now - (wordsAt ?? started) > Self.afterWords ? .silence : nil }
        return now - started > Self.atStart ? .silence : nil
    }
}

/// "0:12", "1:05": how long the recording has run.
func listeningClock(_ seconds: TimeInterval) -> String {
    let s = max(0, Int(seconds))
    return "\(s / 60):" + String(format: "%02d", s % 60)
}
