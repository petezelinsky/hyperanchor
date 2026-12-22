import Foundation
import Observation
import QuartzCore
import UIKit

/// What the voice screen is doing (VoiceScreen.tsx): listening; writing down what was said (on the server); waiting for
/// the tasks to come back; or at rest. The words show under the sky as they are said: where the server hears speech
/// itself, the voice is recorded and sent once the person stops, in any language, worked out without asking, and
/// meanwhile this device writes the words for the eye (`LiveWords`); elsewhere the device's recognizer is the one that
/// listens. Once the person stops, clouds drift through the sky's stars while the words are written down and sorted,
/// for two seconds at least; then the stars flare, the tasks found become tasks at once, with nothing to look over or
/// approve, and show under the sky as the cards they now are (`added`); a moment later the screen closes by itself,
/// and they are in the list (one Undo takes them back). Typing (or pasting) works the same way. Listening ends with
/// Done, after a long silence, or at a minute, counted down over its last seconds; then what was said is written down
/// and sorted by itself. Near the end of the day's AI tokens it runs only as long as what's left can hear and sort,
/// and once they're used up the screen says when speaking is back and offers a task written by hand. Cancel leaves:
/// what was on its way to the server is dropped, and its answer, whenever it comes, changes nothing.
@MainActor
@Observable
final class OldSpeakModel {
    enum Phase: Equatable {
        case listening, hearing, sorting, idle
    }

    /// Something went wrong, in words, and what trying again would take: the text to sort once more (`again`), the
    /// recording to write down once more (`audio`), or a visit to Settings (`settings`).
    struct Problem {
        let message: String
        var again: String?
        var audio: Recording?
        var settings = false
    }

    /// What the screen takes from the app.
    struct Context {
        let backend: Backend
        let today: @MainActor () -> DayKey
        let weekStart: @MainActor () -> Int
        /// The language picked in Settings, if any.
        let language: String?
        /// The person's latest task titles: what the spoken language is guessed from.
        let sample: [String]
        /// UI tests: a made-up voice instead of the microphone.
        let simulated: Bool
        /// Listen on the device even where the server writes speech down (`-listenOnDevice`, to try that path).
        let onDevice: Bool
        /// The session ran out: back to signing in.
        let unauthorized: @MainActor () -> Void
        /// The tasks found become tasks, at once.
        let add: @MainActor ([TaskDraft]) -> Void
        let close: @MainActor () -> Void
    }

    /// The most that is sorted at once (the server's limit).
    static let textMax = 6000
    /// The least time the sky spends thinking over spoken words: long enough for its clouds to drift a little, so the
    /// pause reads as thought, not as a stall (the web's `THINK_MS`).
    static let thinking: Duration = .milliseconds(1900)

    private(set) var phase = Phase.idle
    /// Typing instead of speaking.
    private(set) var typing = false
    /// Whether this screen can listen at all; otherwise it's typing only.
    private(set) var hears = true
    /// The server writes down what is said; otherwise the device listens.
    private(set) var records = true
    /// Words heard (or written down), and the ones still being worked out.
    private(set) var said = ""
    private(set) var saying = ""
    private(set) var speaking = false
    var text = ""
    /// The tasks just found, already added: they show under the sky as cards for a moment, then the screen closes.
    private(set) var added: [TaskDraft] = []
    private(set) var problem: Problem?
    /// A call was refused for want of today's tokens.
    private(set) var spent = false
    /// How long this listening may run, in seconds: a minute, or what's left of today's tokens can pay for.
    private(set) var cap = Speaking.longest
    /// The screen holds the sky at its top with the tasks under it (any screen 500 points tall); on a shorter one (an
    /// iPhone on its side) the sky stays in the middle and the tasks are only counted. Set by the screen as its size
    /// changes.
    var desk = false
    /// Tasks just added, not yet shown coming in: each one's place among them (they come in one by one).
    var fresh: [UUID: Int] = [:]
    /// Seconds spoken so far, while listening.
    private(set) var elapsed: TimeInterval = 0
    /// Changes when the box for typing should take the keyboard.
    private(set) var typeFocus = 0
    /// Opening: how the server listens is still being asked (a moment at most).
    private(set) var starting = true

    @ObservationIgnored private var context: Context?
    @ObservationIgnored private var recorder: Recorder?
    @ObservationIgnored private var dictation: Dictation?
    /// The language the device listens in, for this opening of the screen.
    @ObservationIgnored private var language = "en-US"
    /// The language the words show in while the server listens (`LiveWords`).
    @ObservationIgnored private var shownLanguage = "en-US"
    /// The moment the added tasks have been shown for: the screen closes then.
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var alive = false
    /// The person switched between typing and speaking themselves.
    @ObservationIgnored private var chose = false
    /// What's on its way to the server (being written down, or sorted into tasks): each piece of work has its number,
    /// and a newer number drops what was on its way (its answer, whenever it comes, changes nothing).
    @ObservationIgnored private var work = 0

    // MARK: What the screen shows

    var busy: Bool { phase == .sorting }
    var hearing: Bool { phase == .hearing }
    /// How many tasks were just added.
    var count: Int { added.count }
    /// Today's tokens are used up (or too few are left for even a short note): nothing more can be heard or sorted today.
    var out: Bool { spent || AIOffer.shared.left.map { Speaking.seconds(left: $0) < Speaking.least } ?? false }
    /// Speaking is over for today: the sky rests, dim and still, and the screen says when it's back.
    var resting: Bool { out && phase == .idle && !typing }
    /// The last seconds of listening are being counted down.
    var countingDown: Bool { phase == .listening && Speaking.countingDown(cap: cap, elapsed: elapsed) }

    /// What it is doing while the person waits, in the same words on the screen and for VoiceOver.
    var doing: String {
        switch phase {
        case .hearing: "Writing it down…"
        case .sorting: desk ? "Finding tasks…" : "Sorting into tasks…"
        case .listening, .idle: ""
        }
    }

    /// Under the sky: what's happening, and while listening the time spoken so far; over its last seconds, the time
    /// left before it ends by itself.
    var caption: String {
        guard phase == .listening else { return doing }
        let left = Speaking.remaining(cap: cap, elapsed: elapsed)
        return countingDown ? "Listening · \(left) \(left == 1 ? "second" : "seconds") left" : "Listening · \(listeningClock(elapsed))"
    }

    /// Under the sky when there are no words to show: a quiet line, and an example under it, smaller still (or, with
    /// few tokens left, how long there is to speak).
    var hint: (line: String, example: String?)? {
        if phase == .listening {
            return ("Say what you’re going to do, and when.", cap < Speaking.longest
                ? "Few AI tokens left today: up to \(Int(cap)) \(cap == 1 ? "second" : "seconds") this time."
                : "“Call the bank tomorrow morning, book the dentist on Friday.”")
        }
        if typing || hearing || busy || starting || count > 0 { return nil }
        return ("Press Speak again and say what you’re going to do.", nil)
    }

    /// Under the sky (iPad): time, only when it matters (few tokens left, then the last seconds counted down).
    var note: String {
        if countingDown { return caption }
        return phase == .listening && cap < Speaking.longest ? (hint?.example ?? "") : ""
    }

    /// For VoiceOver: what state the screen is in, without reading every word as it is heard (the same words the screen
    /// shows for what it's doing).
    var status: String {
        if !doing.isEmpty { return doing }
        if phase == .listening { return "Listening" }
        if let problem { return problem.message }
        if count > 0 { return VoiceCopy.added(count) }
        return resting ? VoiceCopy.usedUp : ""
    }

    // MARK: Opening and closing

    /// Opens listening at once, unless today's tokens are known to be used up. Meanwhile it asks what's left of them:
    /// listening runs only as long as that can pay for, and with too little for even a short note it stops before
    /// anything is said.
    func open(_ context: Context) {
        guard !alive else { return }
        alive = true
        self.context = context
        let picked = SpokenLanguage.picked(context.language).map(SpokenLanguage.withRegion)
        language = picked ?? SpokenLanguage.guess(sample: context.sample, preferred: Locale.preferredLanguages)
        shownLanguage = picked ?? SpokenLanguage.shown(sample: context.sample, preferred: Locale.preferredLanguages, guess: language)
        let offer = AIOffer.shared
        if let known = offer.usage {
            begin(known)
            Task {
                let fresh = await offer.refresh(context.backend)
                self.check(fresh)
            }
        } else {
            // How the server listens isn't known yet: a moment to ask, then on either way.
            Task {
                let usage = await Self.answer(within: 1.5) { await offer.refresh(context.backend) }
                guard self.alive else { return }
                self.begin(usage ?? offer.usage)
                self.check(usage ?? offer.usage)
            }
        }
    }

    private func begin(_ usage: Usage?) {
        guard let context else { return }
        starting = false
        records = !context.onDevice && (usage?.features?.transcribe ?? true)
        hears = records || context.simulated || Dictation.recognizer(for: language) != nil
        // Typing was picked while the server was being asked: it stays.
        guard !chose else { return }
        typing = !hears
        if !hears { typeFocus += 1 } else if !out { listen() }
    }

    /// What's left of today's tokens, heard again: listening may run longer or shorter, or not at all.
    private func check(_ usage: Usage?) {
        guard alive, let usage else { return }
        let seconds = Speaking.seconds(left: usage.today.left)
        if seconds >= Speaking.least {
            recorder?.limit(to: seconds)
            dictation?.limit(to: seconds)
            if phase == .listening { cap = seconds }
            return
        }
        guard phase == .listening else { return }
        cancelListening()
        speaking = false
        saying = ""
        phase = .idle
    }

    /// The screen is gone: the microphone closes, what was on its way is dropped, and nothing more is reported.
    func end() {
        alive = false
        drop()
        cancelListening()
        closing?.cancel()
    }

    /// Leaves the screen (Cancel, Esc, or a tap once the tasks are added): listening stops, and so does writing down
    /// or sorting (what was on its way is dropped). Tasks already added stay added.
    func close() {
        drop()
        cancelListening()
        closing?.cancel()
        context?.close()
    }

    /// What was on its way (being written down or sorted) is dropped: its answer, whenever it comes, changes nothing.
    private func drop() {
        work += 1
    }

    /// Starts a piece of work on its way to the server: its number, to tell whether it still counts when it answers.
    private func startWork() -> Int {
        drop()
        return work
    }

    /// Whether the work numbered `run` still counts (it wasn't dropped, and the screen is still there).
    private func counts(_ run: Int) -> Bool {
        alive && run == work
    }

    /// How long the added tasks show before the screen closes by itself: time to see them come in and read them, a
    /// little longer the more there are (the web's `shownMs`).
    static func shown(_ count: Int) -> Duration {
        .milliseconds(min(3200, 1700 + 250 * count))
    }

    /// The tasks found are tasks now: they show under the sky, and the screen closes once they've been seen.
    private func finish(with tasks: [TaskDraft]) {
        guard let context else { return }
        added = tasks
        fresh = Dictionary(uniqueKeysWithValues: tasks.enumerated().map { ($1.id, $0) })
        context.add(tasks)
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: Self.shown(tasks.count))
            guard let self, !Task.isCancelled, self.alive else { return }
            self.close()
        }
    }

    /// The app went to the background: listening stops as Done would, and what was said is kept.
    func backgrounded() {
        if phase == .listening { stop() }
    }

    // MARK: Listening

    /// Starts listening, for a minute at most (less when today's tokens are running low).
    func listen() {
        guard let context else { return }
        drop()
        cancelListening()
        problem = nil
        said = ""
        saying = ""
        let seconds = AIOffer.shared.left.map { Speaking.seconds(left: $0) } ?? Speaking.longest
        cap = seconds
        elapsed = 0
        phase = .listening
        if records {
            let recorder = Recorder(simulated: context.simulated, longest: seconds, language: shownLanguage, handlers: .init(
                text: { [weak self] said, saying in
                    // Only while it listens: once the person is done, the server's words are the ones that count.
                    guard let self, self.phase == .listening else { return }
                    self.said = said
                    self.saying = saying
                },
                speaking: { [weak self] in self?.speaking = $0 },
                stop: { [weak self] reason, audio in self?.recorded(reason, audio) }
            ))
            self.recorder = recorder
            startClock()
            Task { await recorder.start() }
        } else {
            let dictation = Dictation(language: language, simulated: context.simulated, longest: seconds, handlers: .init(
                text: { [weak self] said, saying in
                    self?.said = said
                    self?.saying = saying
                },
                speaking: { [weak self] in self?.speaking = $0 },
                stop: { [weak self] reason, words in self?.heard(reason, words) }
            ))
            self.dictation = dictation
            startClock()
            Task { await dictation.start() }
        }
    }

    /// Done speaking.
    func stop() {
        if let recorder { recorder.stop() } else { dictation?.stop() }
    }

    private func cancelListening() {
        recorder?.cancel()
        recorder = nil
        dictation?.cancel()
        dictation = nil
        clock?.cancel()
    }

    /// The time spoken so far, while listening.
    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.phase == .listening, self.recorder != nil || self.dictation != nil else { return }
                self.elapsed = self.recorder?.elapsed ?? self.dictation?.elapsed ?? 0
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func recorded(_ reason: ListenStop, _ audio: Recording?) {
        recorder = nil
        clock?.cancel()
        speaking = false
        guard let audio else {
            said = ""
            saying = ""
            phase = .idle
            problem = Problem(message: VoiceCopy.stopped(reason), settings: reason == .denied)
            return
        }
        // What this device made of it stays in sight, as one piece, until the server's own words take its place.
        if !saying.isEmpty {
            said = said.isEmpty ? saying : said + " " + saying.trimmingCharacters(in: .whitespaces)
            saying = ""
        }
        phase = .hearing
        Task { await hear(audio) }
    }

    /// Whatever ended the listening, words that were heard are sorted: nothing said is lost to a late hiccup.
    private func heard(_ reason: ListenStop, _ words: String) {
        dictation = nil
        clock?.cancel()
        saying = ""
        speaking = false
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            phase = .idle
            problem = Problem(message: VoiceCopy.stopped(reason), settings: reason == .denied || reason == .recognitionDenied)
            return
        }
        said = words
        phase = .sorting
        Task { await sort(words) }
    }

    // MARK: Writing down and sorting

    /// Sends a recording to be written down; the words that come back are sorted into tasks.
    func hear(_ audio: Recording) async {
        guard let context else { return }
        let run = startWork()
        // Listening stops when the app goes to the background; what was said still gets there.
        let time = BackgroundTime()
        defer { time.end() }
        phase = .hearing
        problem = nil
        do {
            let answer = try await context.backend.transcribe(
                audio: audio.data, mimeType: Recording.mimeType, seconds: audio.seconds, context: SpokenLanguage.context(context.sample))
            guard counts(run) else { return }
            AIOffer.shared.left(answer.left)
            let words = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty else {
                said = ""
                phase = .idle
                problem = Problem(message: VoiceCopy.nothingHeard)
                return
            }
            said = words
            await sort(words)
        } catch {
            guard counts(run) else { return }
            if (error as? APIError) == .unauthorized { return context.unauthorized() }
            let failure = error as? AIFailure ?? .failed
            if failure == .limit { spent = true }
            said = ""
            phase = .idle
            problem = Problem(message: VoiceCopy.hearing(failure), audio: [.busy, .failed, .offline].contains(failure) ? audio : nil)
        }
    }

    /// Sends `words` to be sorted; the tasks that come back become tasks at once. Spoken, the sky thinks for at least
    /// a moment, then flares as they come in; typed, they come when they're found. What goes wrong is said where the
    /// words were, with a way to try again.
    func sort(_ words: String) async {
        guard let context else { return }
        let clean = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        drop()
        guard clean.count <= Self.textMax else {
            phase = .idle
            problem = Problem(message: VoiceCopy.tooMuch)
            return
        }
        let run = startWork()
        let spoken = !typing
        let began = ContinuousClock.now
        phase = .sorting
        problem = nil
        let time = BackgroundTime()
        defer { time.end() }
        do {
            let answer = try await context.backend.parseTasks(text: clean, today: context.today(), weekStart: context.weekStart())
            guard counts(run) else { return }
            AIOffer.shared.left(answer.left)
            if spoken {
                // The tasks wait for it to have thought for a moment, then come up as the sky flares.
                try? await Task.sleep(until: began + Self.thinking, clock: .continuous)
                guard counts(run) else { return }
            }
            let tasks = TaskDraft.tidy(answer.tasks)
            phase = .idle
            if tasks.isEmpty {
                said = ""
                problem = Problem(message: VoiceCopy.noTasks)
            } else {
                // (The words stay where they were said for a moment more, fading as the tasks come in.)
                text = ""
                finish(with: tasks)
            }
        } catch {
            guard counts(run) else { return }
            if (error as? APIError) == .unauthorized { return context.unauthorized() }
            let failure = error as? AIFailure ?? .failed
            if failure == .limit { spent = true }
            said = ""
            phase = .idle
            problem = Problem(message: VoiceCopy.sorting(failure), again: [.busy, .failed, .offline].contains(failure) ? clean : nil)
        }
    }

    /// Try again: the recording or the words that didn't get through.
    func retry() {
        if let audio = problem?.audio {
            Task { await hear(audio) }
        } else if let again = problem?.again {
            Task { await sort(again) }
        }
    }

    // MARK: Typing

    /// Typing instead of speaking, or back to speaking.
    func type(_ on: Bool) {
        chose = true
        drop()
        cancelListening()
        speaking = false
        saying = ""
        said = ""
        problem = nil
        typing = on
        if on {
            phase = .idle
            typeFocus += 1
        } else {
            listen()
        }
    }

    // MARK: The sky

    private var source: HeardSource? { recorder?.source ?? dictation?.source }

    /// The tasks are added and showing: under a smaller sky.
    var tasksUp: Bool { !added.isEmpty }

    /// What the sky does: it listens, thinks while the words are written down and sorted, flares as the tasks come in,
    /// and with today's tokens used up it rests, dim and still.
    var skyMode: SkyMode {
        if resting { return .off }
        if phase == .listening { return .voice }
        if busy || hearing { return .think }
        return tasksUp && !typing ? .found : .rest
    }

    /// The starry sky this screen listens with (an iPhone's and an iPad's): made once, hearing what the microphone
    /// hears.
    @ObservationIgnored private(set) lazy var sky: SkyEngine = {
        let sky = SkyEngine()
        sky.listen = { [weak self] in self?.skyHears() }
        return sky
    }()

    /// What the sky hears this frame: the microphone when there is one to read, else (words coming, no microphone) a
    /// voice acted out.
    private func skyHears() -> SIMD16<Float>? {
        if let heard = source?.heard(at: CACurrentMediaTime()), heard.level > 0 || heard.bands.max() > 0 { return heard.bands }
        return speaking ? SkyMath.murmur(CACurrentMediaTime()) : nil
    }

    // MARK: Helpers

    /// `work`'s answer, or nil when it takes longer than `seconds` (the work goes on regardless).
    private static func answer<T: Sendable>(within seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
        await withCheckedContinuation { (done: CheckedContinuation<T?, Never>) in
            let once = Once(done)
            Task { @MainActor in once.resume(await work()) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                once.resume(nil)
            }
        }
    }

    /// A little time to finish a request when the app goes to the background meanwhile.
    @MainActor
    private final class BackgroundTime {
        private var id = UIBackgroundTaskIdentifier.invalid

        init() {
            id = UIApplication.shared.beginBackgroundTask(withName: "Speak your tasks") { [weak self] in self?.end() }
        }

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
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
