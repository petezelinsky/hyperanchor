import Foundation
import Observation
import QuartzCore
import UIKit

/// What the voice screen is doing (VoiceScreen.tsx): listening; writing down what was said (on the server); waiting for
/// the tasks to come back; or at rest. Where the server hears speech itself, the voice is recorded and sent once the
/// person stops, in any language, worked out without asking (Settings can name one); elsewhere the device's recognizer
/// writes the words under the sphere as they come. Then a window comes up at once, with lines filling in while the words
/// are sorted, then the tasks on their days: each can be reworded, moved to another day or left out. From there it's one
/// step to add them, to speak some more, or to leave. Typing (or pasting) works the same way.
/// On iPad (`sky`) the starry sky listens instead: the tasks come once the sky has thought for a moment, under it rather
/// than in a window, and the words said stay where they were said, to become them.
/// Listening ends with Done, after a long silence, or at a minute, counted down over its last seconds; then what was
/// said is written down and sorted by itself. Cancel stops writing down or sorting too: what was on its way is dropped,
/// and its answer, whenever it comes, changes nothing. Near the end of the day's AI tokens it runs only as long as
/// what's left can hear and sort, and once they're used up the screen says when speaking is back and offers a task
/// written by hand.
@MainActor
@Observable
final class SpeakModel {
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
        let close: @MainActor () -> Void
    }

    /// The most that is sorted at once (the server's limit).
    static let textMax = 6000
    /// The least time the sky spends thinking over spoken words (seconds): about one turn of its wave, so the pause
    /// reads as thought, not as a stall.
    static let thinking: Double = 1.9
    /// How long tasks that have just come stay new (seconds): long enough to land, after which they never land again.
    static let newFor: Double = 1.6

    private(set) var phase = Phase.idle {
        didSet { updateRings() }
    }
    /// Typing instead of speaking.
    private(set) var typing = false
    /// Whether this screen can listen at all; otherwise it's typing only.
    private(set) var hears = true
    /// The server writes down what is said; otherwise the device listens.
    private(set) var records = true
    /// Words heard (or written down), and the ones still being worked out.
    private(set) var said = ""
    private(set) var saying = ""
    private(set) var speaking = false {
        didSet { updateRings() }
    }
    var text = ""
    var drafts = DraftList()
    private(set) var problem: Problem?
    /// A call was refused for want of today's tokens.
    private(set) var spent = false
    /// How long this listening may run, in seconds: a minute, or what's left of today's tokens can pay for.
    private(set) var cap = Speaking.longest
    /// The window with the tasks: up from the moment sorting starts.
    var review = false
    /// Asking before leaving with tasks in hand.
    var confirming = false
    /// Seconds spoken so far, while recording.
    private(set) var elapsed: TimeInterval = 0
    /// Changes when the box for typing should take the keyboard.
    private(set) var typeFocus = 0
    /// Opening: how the server listens is still being asked (a moment at most).
    private(set) var starting = true
    /// The starry sky is shown (iPad) instead of the sphere: set by the screen as its layout changes.
    var sky = false
    /// Tasks that have just come in under the sky: they land in their rows once, then are no longer new.
    private(set) var fresh: Set<UUID> = []

    @ObservationIgnored private var context: Context?
    @ObservationIgnored private var recorder: Recorder?
    @ObservationIgnored private var dictation: Dictation?
    /// The language the device listens in, for this opening of the screen.
    @ObservationIgnored private var language = "en-US"
    @ObservationIgnored private var rings: [CGFloat: ParticleRing] = [:]
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var alive = false
    /// The person switched between typing and speaking themselves.
    @ObservationIgnored private var chose = false
    /// What's on its way to the server (being written down, or sorted into tasks), so it can be dropped; and which
    /// request is the current one (an answer to any other changes nothing).
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var workID = 0
    @ObservationIgnored private var unmark: Task<Void, Never>?

    // MARK: What the screen shows

    var busy: Bool { phase == .sorting }
    var hearing: Bool { phase == .hearing }
    /// Today's tokens are used up (or too few are left for even a short note): nothing more can be heard or sorted today.
    var out: Bool { spent || AIOffer.shared.left.map { Speaking.seconds(left: $0) < Speaking.least } ?? false }
    /// Speaking is over for today: the sphere rests, in gray, and the screen says when it's back.
    var resting: Bool { out && phase == .idle && !typing }
    /// How many tasks would be added.
    var count: Int { drafts.count }

    /// What it is doing while the person waits, in the same words on the screen and for VoiceOver.
    var doing: String {
        switch phase {
        case .hearing: return "Writing it down…"
        case .sorting: return sky ? "Finding tasks…" : "Sorting into tasks…"
        case .listening, .idle: return ""
        }
    }

    /// Seconds before listening ends by itself (whole, at least one).
    private var remaining: Int { max(1, Int((cap - elapsed).rounded(.up))) }

    /// Over the last seconds of listening, the time left is counted down.
    var countingDown: Bool { phase == .listening && TimeInterval(remaining) <= Speaking.countdown }

    /// Under the sphere: what's happening; over the last seconds of listening, the time left before it ends by itself.
    var caption: String {
        switch phase {
        case .listening:
            let left = remaining
            return countingDown
                ? "Listening · \(left) \(left == 1 ? "second" : "seconds") left"
                : "Listening · \(listeningClock(elapsed))"
        case .hearing, .sorting: return doing
        case .idle: return ""
        }
    }

    /// With few tokens left, how long there is to speak this time.
    private var fewTokens: String { "Few AI tokens left today: up to \(Int(cap)) \(Int(cap) == 1 ? "second" : "seconds") this time." }

    /// Under the sphere when there are no words to show (and, with few tokens left, how long there is to speak).
    var hint: String {
        if phase == .listening {
            guard cap < Speaking.longest else { return "Say what you’re going to do, and when." }
            return "Say what you’re going to do, and when.\n\(fewTokens)"
        }
        if typing || hearing || starting { return "" }
        return count > 0 ? "Anything else? Speak again, or add what you have." : "Press Speak again and say what you’re going to do."
    }

    /// Under the sky, only when time matters: the last seconds counted down, or how long few tokens leave to speak.
    var note: String {
        if countingDown { return caption }
        return phase == .listening && cap < Speaking.longest ? fewTokens : ""
    }

    /// For VoiceOver: what state the screen is in, without reading every word as it is heard (what it is doing in the
    /// same words as on the screen).
    var status: String {
        if !doing.isEmpty { return doing }
        if phase == .listening { return "Listening" }
        if let problem { return problem.message }
        if count > 0 { return "\(VoiceCopy.tasks(count)) ready to add" }
        return resting ? VoiceCopy.usedUp : ""
    }

    // MARK: The sky (iPad)

    /// The tasks are up, under a smaller sky.
    var lifted: Bool { sky && review && !drafts.isEmpty && !typing }

    /// What the sky does: dims with today's tokens used up; listens; thinks while the words are written down and the
    /// tasks found; flares as new tasks come in (not when the same ones come back up); else rests.
    var skyMode: SkyMode {
        if resting { return .off }
        switch phase {
        case .listening: return .voice
        case .hearing, .sorting: return .think
        case .idle: return lifted && !fresh.isEmpty ? .found : .rest
        }
    }

    /// The voice's 16 bands, for the sky, while there is something to read.
    func skyBands() -> SIMD16<Float>? {
        source?.heard(at: CACurrentMediaTime())?.bands
    }

    // MARK: Opening and closing

    /// Opens listening at once, unless today's tokens are known to be used up. Meanwhile it asks what's left of them:
    /// listening runs only as long as that can pay for, and with too little for even a short note it stops before
    /// anything is said.
    func open(_ context: Context) {
        guard !alive else { return }
        alive = true
        self.context = context
        language = SpokenLanguage.picked(context.language).map(SpokenLanguage.withRegion)
            ?? SpokenLanguage.guess(sample: context.sample, preferred: Locale.preferredLanguages)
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

    /// The screen is gone: the microphone closes, what was on its way is dropped and nothing more is reported.
    func end() {
        alive = false
        drop()
        unmark?.cancel()
        cancelListening()
    }

    /// Leaves the screen.
    func close() {
        drop()
        cancelListening()
        context?.close()
    }

    /// Leaving the stage: listening stops, and so does writing down or sorting (what was on its way is dropped). With
    /// tasks waiting, they're shown first, so nothing said is lost to a slip of the hand.
    func leave() {
        guard !drafts.isEmpty else { return close() }
        drop()
        cancelListening()
        saying = ""
        speaking = false
        phase = .idle
        review = true
    }

    /// Closing the window: with tasks in it, only after a second, deliberate step (whatever else is going on).
    func discard() {
        if !drafts.isEmpty, !confirming {
            confirming = true
            return
        }
        close()
    }

    /// One step back (Cancel, Esc): the question goes away; listening, writing down or sorting stops (back to the
    /// tasks, if there are any); at the tasks, the screen closes, after asking.
    func back() {
        if confirming {
            confirming = false
        } else if review, phase == .idle {
            discard()
        } else {
            leave()
        }
    }

    /// What Add saves (nil while there's nothing to add); listening stops.
    func add() -> [TaskDraft]? {
        let ready = drafts.ready
        guard !ready.isEmpty, phase != .sorting else { return nil }
        cancelListening()
        return ready
    }

    /// The app went to the background: listening stops as Done would, and what was said is kept.
    func backgrounded() {
        if phase == .listening { stop() }
    }

    // MARK: Listening

    func listen() {
        guard let context else { return }
        drop()
        cancelListening()
        problem = nil
        review = false
        confirming = false
        said = ""
        saying = ""
        let seconds = AIOffer.shared.left.map { Speaking.seconds(left: $0) } ?? Speaking.longest
        cap = seconds
        elapsed = 0
        phase = .listening
        if records {
            let recorder = Recorder(simulated: context.simulated, longest: seconds, handlers: .init(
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
            phase = .idle
            problem = Problem(message: VoiceCopy.stopped(reason), settings: reason == .denied)
            return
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
        drop()
        let id = workID
        // Listening stops when the app goes to the background; what was said still gets there.
        let time = BackgroundTime()
        defer { time.end() }
        phase = .hearing
        problem = nil
        let job = Task { [weak self] in
            do {
                let answer = try await context.backend.transcribe(
                    audio: audio.data, mimeType: Recording.mimeType, seconds: audio.seconds, language: SpokenLanguage.picked(context.language))
                guard let self, self.current(id) else { return }
                self.work = nil
                AIOffer.shared.left(answer.left)
                let words = answer.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !words.isEmpty else {
                    self.phase = .idle
                    self.problem = Problem(message: VoiceCopy.nothingHeard)
                    return
                }
                self.said = words
                await self.sort(words)
            } catch {
                guard let self, self.current(id) else { return }
                self.work = nil
                if (error as? APIError) == .unauthorized { return context.unauthorized() }
                let failure = error as? AIFailure ?? .failed
                if failure == .limit { self.spent = true }
                self.phase = .idle
                self.problem = Problem(message: VoiceCopy.hearing(failure), audio: [.busy, .failed, .offline].contains(failure) ? audio : nil)
            }
        }
        work = job
        await job.value
    }

    /// Sends `words` to be sorted; the tasks that come back join the ones already there. On a phone (and typed) the
    /// window comes up at once, with lines filling in; under the sky, spoken words are thought over for a moment and the
    /// tasks come with its flare. A question on the screen stays: what comes back never answers it.
    func sort(_ words: String) async {
        guard let context else { return }
        let clean = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        drop()
        guard clean.count <= Self.textMax else {
            phase = .idle
            review = true
            problem = Problem(message: VoiceCopy.tooMuch)
            return
        }
        let id = workID
        let spoken = sky && !typing
        let began = CACurrentMediaTime()
        phase = .sorting
        problem = nil
        review = !sky
        let time = BackgroundTime()
        defer { time.end() }
        let job = Task { [weak self] in
            do {
                let answer = try await context.backend.parseTasks(text: clean, today: context.today(), weekStart: context.weekStart())
                guard let self, self.current(id) else { return }
                AIOffer.shared.left(answer.left)
                if spoken {
                    // the sky thinks for at least a moment, then flares as the tasks come
                    let wait = SpeakModel.thinking - (CACurrentMediaTime() - began)
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    guard self.current(id) else { return }
                }
                // (under the sky the words stay where they were said, to become the tasks)
                if !self.sky { self.said = "" }
                self.text = ""
                if answer.tasks.isEmpty {
                    self.problem = Problem(message: VoiceCopy.noTasks)
                } else {
                    self.drafts.append(answer.tasks)
                    if self.sky { self.mark(answer.tasks.map(\.id)) }
                }
            } catch {
                guard let self, self.current(id) else { return }
                if (error as? APIError) == .unauthorized { return context.unauthorized() }
                let failure = error as? AIFailure ?? .failed
                if failure == .limit { self.spent = true }
                self.problem = Problem(message: VoiceCopy.sorting(failure), again: [.busy, .failed, .offline].contains(failure) ? clean : nil)
            }
            guard let self else { return }
            // Whatever came of it, the tasks are up now (or what went wrong).
            self.work = nil
            self.review = true
            self.phase = .idle
        }
        work = job
        await job.value
    }

    /// Whether `id` is still the request that counts: the screen is open and nothing has dropped it.
    private func current(_ id: Int) -> Bool {
        alive && id == workID
    }

    /// What's on its way (being written down or sorted) is dropped: its answer, whenever it comes, changes nothing.
    private func drop() {
        workID += 1
        work?.cancel()
        work = nil
    }

    /// New tasks under the sky: they land once, and a moment later they're no longer new.
    private func mark(_ ids: [UUID]) {
        fresh.formUnion(ids)
        unmark?.cancel()
        unmark = Task { [weak self] in
            try? await Task.sleep(for: .seconds(SpeakModel.newFor))
            guard !Task.isCancelled, let self else { return }
            self.fresh = []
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

    /// From the window back to the stage, for more: listening again, or the box to type in.
    func more() {
        if typing {
            review = false
            problem = nil
            typeFocus += 1
        } else {
            listen()
        }
    }

    // MARK: The sphere

    /// The sphere at `diameter` points: one for each size the screen is shown at, moving to what this screen hears.
    func ring(diameter: CGFloat, reduced: Bool) -> ParticleRing {
        if let ring = rings[diameter] {
            ring.reduced = reduced
            return ring
        }
        let ring = ParticleRing(diameter: diameter, reduced: reduced)
        ring.listen = { [weak self] in self?.source?.heard(at: CACurrentMediaTime()) }
        rings[diameter] = ring
        configure(ring)
        return ring
    }

    private var source: HeardSource? { recorder?.source ?? dictation?.source }

    private func updateRings() {
        for ring in rings.values { configure(ring) }
    }

    private func configure(_ ring: ParticleRing) {
        let mode: RingMode = phase == .listening ? .speech : phase == .sorting || phase == .hearing ? .steady : .silent
        ring.mode = mode
        ring.intensity = mode == .steady ? 0.55 : 1
        ring.gate = mode == .speech ? (speaking ? 1 : 0) : nil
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
