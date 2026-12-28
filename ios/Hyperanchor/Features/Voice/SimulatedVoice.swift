import Foundation
import QuartzCore

/// A voice made up for the UI tests and for `-speak`, where no microphone is asked for: three phrases with a pause after
/// each, then quiet. Listening runs its whole course on it: the sky moves, the phrases are cut at the pauses, the words
/// come as they are said.
final class SimulatedVoice: HeardSource, @unchecked Sendable {
    /// What it says, a phrase at a time (`-say "one phrase|another"`: that instead).
    static let phrases = {
        let arguments = ProcessInfo.processInfo.arguments
        if let at = arguments.firstIndex(of: "-say"), arguments.indices.contains(at + 1) { return arguments[at + 1].split(separator: "|").map(String.init) }
        return ["Tomorrow call the dentist about the crown", "and buy oat milk.", "On Friday book the flights for March, window seat."]
    }()

    /// A word every so many seconds, after a wait for the first one, and a pause between two phrases. (Shown to somebody, it lets
    /// them read what to do first, as a person would.)
    private static let word = 0.24, wait = ProcessInfo.processInfo.arguments.contains("-demo") ? 3.2 : 0.6, pause = 1.1

    /// Each word and when it is said (seconds from the start), phrase by phrase.
    static let script: [[(word: String, at: Double)]] = {
        var at = wait
        return phrases.map { phrase in
            defer { at += pause }
            return phrase.split(separator: " ").map { word in
                defer { at += SimulatedVoice.word }
                return (String(word), at)
            }
        }
    }()

    private let started = CACurrentMediaTime()
    private let lock = NSLock()
    private var looked = 0.0

    private static func reading(at t: Double) -> Heard {
        guard let word = script.joined().last(where: { $0.at <= t }), t < word.at + Self.word else { return .silence }
        // One syllable, up fast and slowly down.
        let f = (t - word.at) / Self.word
        let level = Float(f < 0.22 ? 0.5 - 0.5 * cos(f / 0.22 * .pi) : exp(-(f - 0.22) * 2.8)) * 0.8
        var bands = SIMD16<Float>.zero
        for k in 0..<16 { bands[k] = level * Float(0.4 + 0.6 * abs(sin(Double(k) * 0.9 + t * 3))) }
        return Heard(level: level, bands: bands)
    }

    func heard(at now: Double) -> Heard? { Self.reading(at: now - started) }

    var live: Bool { true }

    func levels() -> [Level] {
        let now = CACurrentMediaTime() - started
        return lock.withLock {
            var levels: [Level] = []
            while looked + 0.02 <= now {
                looked += 0.02
                levels.append(Level(level: Self.reading(at: looked).level, seconds: 0.02))
            }
            return levels
        }
    }
}
