import Foundation
import QuartzCore

/// Listening, a phrase at a time (src/components/voice/recorder.ts): at a pause what was just said is handed over, while
/// the microphone stays open and the next phrase is already being kept, without a gap: so its tasks reach the list while
/// the person is still talking (`Talk`). Where the server hears (`.server`), a phrase is its recording, and a speech model
/// writes it down there, in any language, mixed ones too; where it doesn't, a phrase is its words, written down here. The
/// same microphone moves the sky and hears the pauses.
///
/// Listening ends with Done, after a long silence, or at `longest` (a minute, or less when today's tokens run low); a pause
/// to think never ends it.
@MainActor
final class Listener {
    enum Hearing { case server, device }

    /// What was said between two pauses.
    enum Phrase {
        /// Its recording, and what this device made of it ("" when nothing).
        case recorded(Recording, guess: String)
        case written(String)
    }

    struct Handlers {
        /// The words of a phrase, as they are said. Never called where the device can't write the language down.
        var words: @MainActor (_ phrase: Int, _ said: String, _ saying: String) -> Void
        /// A voice is heard (true) or there's a pause (false).
        var speaking: @MainActor (Bool) -> Void
        /// A phrase is over (`n`: its number, as in `words`). Always in the order they were said; `last`: listening ended
        /// with it.
        var phrase: @MainActor (_ n: Int, Phrase, _ last: Bool) -> Void
        /// Listening is over. `heard`: at least one phrase was handed over.
        var stop: @MainActor (ListenStop, _ heard: Bool) -> Void
    }

    /// How often the microphone is looked at: a pause is noticed this soon after it is long enough.
    private static let look: Duration = .milliseconds(50)

    private let hearing: Hearing
    private let simulated: Bool
    private let handlers: Handlers
    private let live: LiveWords?
    private var microphone: Microphone?
    private var sink: TapSink?
    private(set) var source: HeardSource?
    private var pauses: Pauses?
    private var looking: Task<Void, Never>?
    /// The phrases on their way out, one after another.
    private var handing: Task<Void, Never>?
    private var heard = false
    private var reason: ListenStop?
    private var over = false
    private var longest: TimeInterval

    /// `language`: the one the words are written in (nil: no words as they are said). `simulated`: a voice made up for the
    /// UI tests instead of the microphone. `longest`: seconds before listening ends by itself.
    init(_ hearing: Hearing, language: String?, simulated: Bool, longest: TimeInterval = Speaking.longest, handlers: Handlers) {
        self.hearing = hearing
        self.simulated = simulated
        self.longest = longest
        self.handlers = handlers
        live = language.map { language in
            LiveWords(language: language, alone: hearing == .device, simulated: simulated) { handlers.words($0.n, $0.said, $0.saying) }
        }
    }

    /// Listening ends by itself `seconds` after it started (today's tokens, heard again while listening).
    func limit(to seconds: TimeInterval) {
        longest = seconds
        pauses?.longest = seconds
    }

    /// Whether the phrase being said holds a voice already.
    var saying: Bool { pauses?.saying ?? false }

    /// Whether anything has been said at all.
    var spoke: Bool { pauses?.spoke ?? false }

    /// How long until the silence there is now ends the listening; nil while there is a voice, and before the first word.
    var silenceLeft: TimeInterval? { over || reason != nil ? nil : pauses?.silenceLeft }

    /// Seconds since listening started.
    var elapsed: TimeInterval { pauses.map { CACurrentMediaTime() - $0.started } ?? 0 }

    // MARK: The start

    func start() async {
        guard !over else { return }
        if simulated {
            source = SimulatedVoice()
            live?.act()
            return begin()
        }
        guard await Microphone.allowed() else { return end(.denied) }
        guard !over else { return }
        let sink = TapSink(recording: hearing == .server)
        self.sink = sink
        // The words as they are said: the same audio, read on this device (it asks for speech recognition once).
        let problem = await live?.prepare(sink)
        guard !over else { return live?.stop() ?? () }
        if hearing == .device {
            if let problem { return end(problem) }
            live?.gaveUp = { [weak self] in self?.stop(.error) }
        }
        // A call, Siri or headphones pulled out end the listening as Done would: what was said so far is kept.
        let microphone = Microphone { [weak self] in self?.stop() }
        self.microphone = microphone
        if let problem = await microphone.open(sink) { return end(problem) }
        guard !over else { return await microphone.close() }
        source = sink
        begin()
    }

    private func begin() {
        pauses = Pauses(started: CACurrentMediaTime(), longest: longest)
        // Done was pressed while the microphone was still opening.
        if let reason { return finish(reason) }
        looking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.look)
                guard let self, !self.over, self.reason == nil else { return }
                self.watch()
            }
        }
    }

    // MARK: While it runs

    /// The voice and the pauses: a pause after a phrase ends it; a long silence, or the time running out, the listening.
    private func watch() {
        guard let source, let step = pauses?.look(source.levels(), live: source.live, now: CACurrentMediaTime()) else { return }
        if let speaking = step.speaking { handlers.speaking(speaking) }
        if let cut = step.cut { hand(voice: cut.voice, before: cut.before) }
        if let seconds = step.keep { sink?.keep(last: seconds) }
        if let stop = step.stop { self.stop(stop) }
    }

    /// Ends the phrase and hands it over, after the ones before it. `before`: how long before the last look it ended (nil:
    /// just now, and listening with it).
    private func hand(voice: TimeInterval, before: TimeInterval?) {
        let words = live?.endPhrase()
        let n = words?.n ?? 0
        let last = before == nil
        guard hearing == .server else {
            return pass { [weak self] in
                let text = await words?.finished() ?? ""
                if !text.isEmpty { self?.give(n, .written(text), last) }
            }
        }
        let live = source?.live ?? false
        let take = simulated ? Take(samples: [0]) : sink?.cut(before: before)
        let seconds = simulated ? voice : take?.seconds ?? 0
        pass { [weak self, reason, simulated] in
            guard let take, let self else { return }
            // (words of it on the screen are proof enough of a voice)
            let guess = words?.text ?? ""
            guard !guess.isEmpty || Pauses.worthHearing(voice: voice, seconds: seconds, live: live, last: last ? reason : nil, heard: self.heard) else { return }
            guard let data = simulated ? Data(count: 1) : await Task.detached(priority: .userInitiated, operation: { take.encoded() }).value else { return }
            // (0 is for not knowing: when there was no voice in it, that is said, so that nothing gets made up out of a silence)
            self.give(n, .recorded(Recording(data: data, seconds: seconds, voice: live ? max(voice, 0.01) : 0), guess: words?.text ?? ""), last)
        }
    }

    /// One after another, whatever each takes.
    private func pass(_ phrase: @escaping @MainActor () async -> Void) {
        handing = Task { [before = handing] in
            await before?.value
            await phrase()
        }
    }

    private func give(_ n: Int, _ phrase: Phrase, _ last: Bool) {
        guard !over else { return }
        heard = true
        handlers.phrase(n, phrase, last)
    }

    // MARK: The end

    /// The person is done (or listening ended by itself): the last phrase is handed over, then `stop` is called.
    func stop(_ reason: ListenStop = .stopped) {
        guard !over, self.reason == nil else { return }
        self.reason = reason
        looking?.cancel()
        if pauses != nil { finish(reason) }
    }

    private func finish(_ reason: ListenStop) {
        let now = CACurrentMediaTime()
        Task {
            // The sound comes in tenths of a second: the end of the last word may still be on its way.
            if let sink {
                for _ in 0..<20 where sink.heardUntil < now { try? await Task.sleep(for: .milliseconds(10)) }
            }
            guard !over else { return }
            let step = source.flatMap { pauses?.look($0.levels(), live: $0.live, now: 0) }
            if let seconds = step?.keep { sink?.keep(last: seconds) }
            hand(voice: step?.cut?.voice ?? pauses?.voice ?? 0, before: nil)
            closeMicrophone()
            await handing?.value
            end(reason)
        }
    }

    /// Stops at once and hands over nothing more (the screen is closing, or listening starts over).
    func cancel() {
        guard !over else { return }
        over = true
        looking?.cancel()
        live?.stop()
        closeMicrophone()
    }

    private func end(_ reason: ListenStop) {
        guard !over else { return }
        over = true
        live?.stop()
        closeMicrophone()
        if pauses?.speaking == true { handlers.speaking(false) }
        handlers.stop(reason, heard)
    }

    private func closeMicrophone() {
        guard let microphone else { return }
        self.microphone = nil
        Task { await microphone.close() }
    }
}
