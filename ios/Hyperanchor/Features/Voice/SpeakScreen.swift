import CoreGraphics
import Foundation
import Observation
import QuartzCore

/// Speak's open screen, without its looks (src/components/voice/VoiceScreen.tsx): it listens, shows the words as they are
/// said, and says what stands in the way. Where the server hears speech itself, the voice is recorded and each phrase is
/// written down there, in any language, worked out without asking; meanwhile this device writes the words for the eye.
/// Elsewhere the device's own recognition writes them, and they are what is sorted.
///
/// A new one at each opening. Once Done is pressed it goes on at once: the listener hands over what was said last by
/// itself.
@MainActor
@Observable
final class SpeakScreen {
    /// What its buttons are for: it listens; words are typed; nothing more can be sorted today; what was said couldn't get
    /// through, and is kept; listening ended, and there is nothing to show for it.
    enum Step { case listen, type, rest, held, idle }

    /// A word under the sky; its id stays the same for as long as it is there.
    struct Word: Identifiable, Equatable {
        let id: Int
        let text: String
        /// The listener is sure of it.
        let sure: Bool
        /// Its place among the words that came with it: they come into sight one after another.
        var order = 0
    }

    /// What stood in the way before anything was heard, in words. `settings`: the way on is there.
    struct Problem: Equatable {
        let message: String
        var settings = false
    }

    /// The most that is sorted at once (the server's limit).
    static let textMax = 6000
    /// Nobody has said a word for this long: an example of what to say helps.
    private static let lostAfter: TimeInterval = 3
    /// Before listening ends by itself, Done fills up for this long.
    private static let filling: TimeInterval = 4

    private(set) var typing: Bool
    /// Whether this device can listen at all; otherwise it's typing only.
    private(set) var hears = true
    private(set) var listening: Bool
    private(set) var problem: Problem?
    private(set) var words: [Word] = []
    /// How long this listening may run: a minute, or what's left of today's tokens can pay for.
    private(set) var cap = Speaking.longest
    /// The last seconds of it, counted down.
    private(set) var countdown: Int?
    /// It is about to end by itself, so many seconds after this was noticed (nil: it isn't).
    private(set) var ending: TimeInterval?
    /// It listens, and nothing has been said yet, for a while.
    private(set) var lost = false
    /// Today's tokens left, as last heard (nil: not known).
    private(set) var left = AIOffer.shared.left
    /// Changes each time listening starts and ends: both are felt.
    private(set) var starts = 0
    private(set) var stops = 0
    /// The step it stays at while it goes: nothing changes on it then. And how often it has been there again after that.
    private var kept: Step?
    private(set) var returns = 0

    /// The sky it listens with, hearing what the microphone hears, and where in the window its corner is.
    @ObservationIgnored let sky = SkyEngine()
    @ObservationIgnored var corner = CGPoint.zero

    /// (It holds this screen, and lets go of it once it has left.)
    @ObservationIgnored private let speak: SpeakModel
    @ObservationIgnored private var listener: Listener?
    /// The talk it listens for.
    @ObservationIgnored private var talk: Talk?
    /// Listening starts over with a number of its own: what an earlier one still says changes nothing here.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var speaking = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var chose = false

    /// The words of one phrase (`n`: the listener's number for it).
    private struct Line {
        let n: Int
        var said: String
        var saying = ""
    }
    @ObservationIgnored private var lines: [Line] = []
    /// Which phrase each of the talk's phrases is here.
    @ObservationIgnored private var numbers: [Int: Int] = [:]

    init(_ speak: SpeakModel, typing: Bool) {
        self.speak = speak
        self.typing = typing
        listening = !typing
        if out { listening = false }
        sky.listen = { [weak self] in self?.heardNow() }
    }

    // MARK: What it shows

    /// Nothing more can be heard or sorted today: the tokens are used up, or too few are left for even a short note.
    var out: Bool {
        speak.trouble == .limit || speak.trouble == .notConfigured || left.map { Speaking.seconds(left: $0) < Speaking.least } ?? false
    }

    var step: Step { kept ?? now }

    private var now: Step {
        typing ? .type : listening ? .listen : out ? .rest : speak.trouble != nil ? .held : .idle
    }

    /// Done: it stays as it is until it is there again.
    func hold(_ on: Bool) {
        if on {
            if kept == nil { kept = now }
        } else if kept != nil {
            kept = nil
            returns += 1
        }
        sky.keeps = on
    }

    /// In the words' place: what stood in the way, or why nothing came of it.
    var message: String? {
        problem?.message ?? speak.nothing.map(VoiceCopy.nothing) ?? inTheWay
    }

    /// What keeps the words from becoming tasks for now. (That today's tokens are used up is said another way.)
    private var inTheWay: String? {
        speak.trouble.flatMap { $0 == .limit ? nil : VoiceCopy.sorting($0) }
    }

    /// How many of its tasks are in the list.
    var inList: String {
        speak.count > 0 ? "\(Dates.plural(speak.count, "task")) in your list" : ""
    }

    /// The line over the buttons, one thing at a time: what stands in the way, the last seconds, how many tasks there are,
    /// how little time today's tokens leave.
    var line: String {
        guard step == .listen else { return "" }
        if let inTheWay { return inTheWay }
        if let countdown { return "Listening · \(countdown) \(countdown == 1 ? "second" : "seconds") left" }
        if speak.count > 0 { return inList }
        return cap < Speaking.longest ? "Few AI tokens left today: up to \(Dates.plural(Int(cap), "second")) this time." : ""
    }

    /// The sky's stars as they stand, in the window.
    var stars: [SkyEngine.Dot] {
        sky.dots.map { SkyEngine.Dot(x: $0.x + corner.x, y: $0.y + corner.y, r: $0.r, a: $0.a) }
    }

    // MARK: Opening

    /// Opens listening at once, unless today's tokens are known to be used up. Meanwhile it asks what's left of them:
    /// listening runs only as long as that can pay for, and with too little for even a short note it stops before anything
    /// is said. (The question also wakes the server, so the first phrase doesn't have to.)
    func start() async {
        if AIOffer.shared.usage == nil {
            // How the server listens isn't known yet: a moment to ask, then on either way.
            _ = await answer(within: 1.5) { [backend = speak.backend] in await AIOffer.shared.refresh(backend) }
            guard here else { return }
            left = AIOffer.shared.left
        }
        hears = records || speak.simulated || LiveWords.recognizer(for: language, alone: true) != nil
        // (typing was picked while the server was being asked: it stays)
        if !chose {
            if !hears { typing = true }
            if typing || out { listening = false } else { listen() }
        }
        guard let now = try? await speak.backend.speakLeft(), speak.screen === self else { return }
        AIOffer.shared.left(now)
        left = now
        let seconds = Speaking.seconds(left: now)
        if seconds >= Speaking.least {
            listener?.limit(to: seconds)
            if listening { cap = seconds }
        } else if here {
            hush()
            clear()
        }
    }

    /// It is the open screen, and Done hasn't been pressed.
    private var here: Bool { speak.screen === self && speak.stage == .sky }

    /// The server writes down what is said; otherwise the device does (`-listenOnDevice`, to try that).
    private var records: Bool {
        AIOffer.shared.transcribe != false && !ProcessInfo.processInfo.arguments.contains("-listenOnDevice")
    }

    /// The language the device listens in: the one picked in Settings, or the one the person's tasks are written in.
    private var language: String {
        SpokenLanguage.picked(speak.prefs.voiceLanguage).map(SpokenLanguage.withRegion)
            ?? SpokenLanguage.guess(sample: speak.sample, preferred: Locale.preferredLanguages)
    }

    /// The language the words show in while the server listens.
    private var shownLanguage: String {
        let language = language
        guard SpokenLanguage.picked(speak.prefs.voiceLanguage) == nil else { return language }
        return SpokenLanguage.shown(sample: speak.sample, preferred: Locale.preferredLanguages, guess: language)
    }

    // MARK: Listening

    /// Starts listening, for a minute at most (less when today's tokens are running low).
    func listen() {
        hush()
        clear()
        problem = nil
        cap = left.map { max(Speaking.least, Speaking.seconds(left: $0)) } ?? Speaking.longest
        listening = true
        starts += 1
        run += 1
        let mine = run, records = records, it = speak.start()
        talk = it.talk
        let listener = Listener(records ? .server : .device, language: records ? shownLanguage : language, simulated: speak.simulated, longest: cap, handlers: .init(
            words: { [weak self] n, said, saying in
                if self?.run == mine { self?.words(of: n, said, saying) }
            },
            speaking: { [weak self] in
                if self?.run == mine { self?.speaking = $0 }
            },
            phrase: { [weak self] n, phrase, last in
                if self?.run == mine { self?.numbers[it.talk.count] = n }
                switch phrase {
                case .recorded(let audio, let guess): it.talk.hear(audio, guess: guess, last: last)
                case .written(let words): it.talk.say(words, last: last)
                }
            },
            stop: { [weak self, weak speak] reason, _ in
                // (after Done the screen has let go of it already, and may be gone)
                if let self, self.run == mine, self.listener != nil {
                    if it.talk.count == 0 { return self.unheard(reason) }
                    self.letGo()
                    speak?.done()
                }
                speak?.finish(it)
            }
        ))
        self.listener = listener
        Task { await listener.start() }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    /// Done. What was said is on its way or in the list already, so the screen goes on at once, and the last phrase follows
    /// from the listener, which goes on without it. With nothing said yet, the screen waits for what it makes of that.
    func done() {
        guard let listener, let talk else { return }
        if talk.count > 0 || listener.saying || !words.isEmpty {
            letGo()
            speak.done()
        }
        listener.stop()
    }

    /// The microphone closes: what is being said is dropped, the words stop coming.
    func hush() {
        listener?.cancel()
        letGo()
        listening = false
    }

    private func letGo() {
        if listener != nil { stops += 1 }
        listener = nil
        clock?.cancel()
        speaking = false
    }

    /// Listening ended before anything was heard: said here, with a way to go on.
    private func unheard(_ reason: ListenStop) {
        hush()
        clear()
        problem = Problem(message: VoiceCopy.stopped(reason), settings: reason == .denied || reason == .recognitionDenied)
    }

    /// Nothing came of it (yet): the screen is there as before, to say why.
    func stayed() {
        hush()
        clear()
    }

    /// The words' place is empty again.
    private func clear() {
        lines = []
        numbers = [:]
        show()
        countdown = nil
        ending = nil
        lost = false
    }

    /// Five times a second: the time left, whether it is about to end by itself, and whether anything has been said at all.
    private func tick() {
        guard let listener else { return }
        let elapsed = listener.elapsed
        let now = Speaking.countingDown(cap: cap, elapsed: elapsed) ? Speaking.remaining(cap: cap, elapsed: elapsed) : nil
        if now != countdown { countdown = now }
        let left = min(listener.silenceLeft ?? .infinity, cap - elapsed)
        if left > Self.filling { if ending != nil { ending = nil } } else if ending == nil { ending = max(0, left) }
        let silent = elapsed >= Self.lostAfter && !listener.spoke && lines.isEmpty
        if silent != lost { lost = silent }
    }

    /// What the sky hears this frame: the microphone when there is one to read, else (words coming, no microphone) a voice
    /// acted out.
    private func heardNow() -> SIMD16<Float>? {
        if let heard = listener?.source?.heard(at: CACurrentMediaTime()), heard.level > 0 || heard.bands.max() > 0 { return heard.bands }
        return speaking ? SkyMath.murmur(CACurrentMediaTime()) : nil
    }

    // MARK: Typing

    /// Typing instead of speaking, or back to speaking.
    func type(_ on: Bool) {
        chose = true
        hush()
        problem = nil
        typing = on
        if !on { listen() }
    }

    /// Something to sort is in the box.
    var written: Bool { !speak.typed.allSatisfy(\.isWhitespace) }

    /// What was typed goes the same way as what is said (after what was said before it, if anything).
    func send() {
        guard typing, here, written || speak.count > 0 else { return }
        let words = speak.typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let it = speak.start(typed: words)
        it.talk.say(words, last: true)
        speak.done()
        speak.finish(it)
    }

    // MARK: The words

    /// The words of a phrase, as the device hears them (it may think again about them later).
    private func words(of n: Int, _ said: String, _ saying: String) {
        line(n) { $0.said = said; $0.saying = saying }
    }

    /// Phrase `k` of the talk has been written down by the server. Its words are on the screen already where the device
    /// could write them.
    func heard(_ k: Int, _ text: String) {
        guard let n = numbers[k], !text.isEmpty, !lines.contains(where: { $0.n == n }) else { return }
        line(n) { $0.said = text }
    }

    private func line(_ n: Int, _ change: (inout Line) -> Void) {
        let i = lines.firstIndex { $0.n >= n } ?? lines.count
        if i == lines.count || lines[i].n != n { lines.insert(Line(n: n, said: ""), at: i) }
        change(&lines[i])
        if (lines[i].said + lines[i].saying).allSatisfy(\.isWhitespace) { lines.remove(at: i) }
        show()
    }

    private func show() {
        let orders = Dictionary(words.map { ($0.id, $0.order) }, uniquingKeysWith: { $1 })
        var new = 0
        let now = lines.flatMap { line in
            let sure = line.said.split(whereSeparator: \.isWhitespace)
            return (sure + line.saying.split(whereSeparator: \.isWhitespace)).enumerated().map { i, text in
                var word = Word(id: line.n * 10_000 + i, text: String(text), sure: i < sure.count)
                word.order = orders[word.id] ?? new
                if orders[word.id] == nil { new += 1 }
                return word
            }
        }
        if now != words { words = now }
    }

    // MARK: Helpers

    /// `work`'s answer, or nil when it takes longer than `seconds` (the work goes on regardless).
    private func answer<T: Sendable>(within seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
        await withCheckedContinuation { (done: CheckedContinuation<T?, Never>) in
            let once = Once(done)
            Task { once.resume(await work()) }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                once.resume(nil)
            }
        }
    }

    @MainActor
    private final class Once<T: Sendable> {
        private var continuation: CheckedContinuation<T?, Never>?
        init(_ continuation: CheckedContinuation<T?, Never>) { self.continuation = continuation }
        func resume(_ value: T?) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }
}
