import Foundation

/// How loud one short moment was (0…1), and how long it lasted.
struct Level: Sendable, Equatable {
    var level: Float
    var seconds: Double
}

/// Tells a voice from a pause by the microphone's level (`Recorder.watch` in src/components/voice/recorder.ts): where a
/// phrase ends, so that it can be sent while the person talks on; and when listening ends by itself: after ten seconds of
/// silence once something was said (a pause to think never ends it), after fifteen of nothing at all, and at `longest` in
/// any case (a minute, or less when tokens run low).
struct Pauses {
    /// A silence this long after something was said ends the listening: longer than a pause to think.
    static let afterWords: TimeInterval = 10
    /// Nothing said at all for this long: there's no point in listening on.
    static let atStart: TimeInterval = 15
    /// The level that counts as a voice, and the lower one it has to fall under to count as a pause.
    static let voiceOn: Float = 0.16
    static let voiceOff: Float = 0.08
    static let hold: TimeInterval = 0.6
    /// So long a pause may be the end of a phrase: what this device has understood by then counts already (`rests`). If the person goes on,
    /// so does the phrase, and nothing is lost by it.
    static let breath: TimeInterval = 0.3
    /// The least voice (seconds) that is worth hearing: less is a cough, a click, a chair.
    static let voiceLeast: TimeInterval = 0.25
    /// Silence in front of a phrase is left out when it is longer than this, except for its last bit.
    static let silenceMost: TimeInterval = 2.5
    static let silenceKept: TimeInterval = 0.6

    /// How long a pause ends a phrase, by how much has been said in it so far (seconds of voice). A lone word waits a
    /// little longer for the rest of its phrase, which is heard better whole; after a long stretch any breath will do, so
    /// that its tasks don't keep the person waiting.
    static func pause(after voice: TimeInterval) -> TimeInterval {
        switch voice {
        case ..<voiceLeast: .infinity
        case ..<0.6: 0.9
        case ..<6: 0.45
        case ..<12: 0.3
        default: 0.18
        }
    }

    /// A phrase is over: how long before the look it ended, and how much of it was a voice.
    struct Cut: Equatable {
        var before: TimeInterval
        var voice: TimeInterval
    }

    /// What one look at the microphone comes to.
    struct Step: Equatable {
        /// A voice is heard now (true) or there's a pause (false), when that has changed.
        var speaking: Bool?
        var cut: Cut?
        /// The phrase starts late: only its last so many seconds are worth keeping.
        var keep: TimeInterval?
        var stop: ListenStop?
    }

    let started: TimeInterval
    /// Seconds before listening ends by itself; it can be changed while listening (today's tokens, heard again).
    var longest: TimeInterval
    /// Whether anything was said yet.
    private(set) var spoke = false
    private(set) var speaking = false
    /// How much of the phrase being said is a voice.
    private(set) var voice: TimeInterval = 0
    /// How long nobody has said a word.
    private var quiet: TimeInterval = 0

    init(started: TimeInterval, longest: TimeInterval = Speaking.longest) {
        self.started = started
        self.longest = longest
    }

    /// Whether the phrase being said holds a voice already.
    var saying: Bool { voice >= Self.voiceLeast }

    /// They have just stopped, if only to take a breath, in the middle of a phrase or at its end.
    var rests: Bool { saying && quiet >= Self.breath }

    /// How long until this silence ends the listening; nil while there is a voice, and before the first word.
    var silenceLeft: TimeInterval? { spoke && !speaking ? max(0, Self.afterWords - quiet) : nil }

    /// One look: the `levels` since the last one, and whether any sound has come through yet (while none has there's no
    /// telling a pause from a voice: listening waits for Done).
    mutating func look(_ levels: [Level], live: Bool, now: TimeInterval) -> Step {
        guard now - started < longest else { return Step(stop: .limit) }
        guard live else { return Step() }
        var step = Step()
        let was = speaking
        var rest = levels.reduce(0) { $0 + $1.seconds }
        for moment in levels {
            rest -= moment.seconds
            if moment.level > (speaking ? Self.voiceOff : Self.voiceOn) {
                // Next to nothing said in this phrase before: the long silence in front of it is left out.
                if !saying, quiet > Self.silenceMost {
                    voice = 0
                    step.keep = Self.silenceKept + moment.seconds + rest
                }
                quiet = 0
                spoke = true
                voice += moment.seconds
            } else {
                quiet += moment.seconds
            }
            speaking = spoke && quiet < Self.hold
            if step.cut == nil, quiet >= Self.pause(after: voice) {
                // In the middle of the pause: a word that begins right now belongs to the next phrase.
                step.cut = Cut(before: rest + min(quiet / 2, 0.3), voice: voice)
                voice = 0
            }
        }
        if speaking != was { step.speaking = speaking }
        if quiet > (spoke ? Self.afterWords : Self.atStart) { step.stop = .silence }
        return step
    }

    /// Whether a phrase is worth hearing: it holds a voice, or there's no telling. So is all there is when the person says
    /// they are done (`last`, with nothing `heard` before), whatever the meter made of it: a quiet voice may be there.
    static func worthHearing(voice: TimeInterval, seconds: TimeInterval, live: Bool, last: ListenStop?, heard: Bool) -> Bool {
        seconds >= 0.3 && (!live || voice >= voiceLeast || (last == .stopped && !heard))
    }
}
