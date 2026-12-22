import Foundation

/// A task this talk has put in the list.
struct Made: Equatable {
    let id: String
    var draft: TaskDraft
}

/// The list a talk writes into, and whoever shows it (`TalkHost` and `TalkListener` in src/components/voice/talk.ts).
@MainActor
protocol TalkHost: AnyObject {
    /// What goes with every request: the person's date, the day of a task said without one, their latest task titles.
    func about() -> SpeakAsk
    /// The tasks of this talk that are in the list now, in the order they were said.
    func list() -> [Made]
    func add(_ task: TaskDraft)
    func change(_ id: String, to task: TaskDraft)
    func remove(_ id: String)
    /// Today's tokens left, after a request.
    func left(_ tokens: Int)
    /// Something said isn't in the list yet (true), or all of it is (false).
    func waiting(_ yes: Bool)
    /// It can't go on for now; what was said is kept (see `again`). Nil: it goes on.
    func fail(_ why: AIFailure?)
    /// Everything said is in the list, and nothing more will come.
    func end()
    /// The session ran out: back to signing in.
    func signedOut()
    /// Whether the device has a network at all.
    var online: Bool { get }

    /// Phrase `n` (they count from 0) has been written down ("": there was nothing in it).
    func heard(_ n: Int, _ text: String)
    /// Everything up to phrase `n` is in the list. `open`: it stops in the middle of a thought, and waits for the rest.
    func sorted(_ n: Int, open: Bool)
}

/// What the person says becomes tasks in their list, phrase by phrase, while they are still talking
/// (src/components/voice/talk.ts). Each phrase goes to the server the moment it is over, as a recording (`hear`) or as
/// words (`say`), and what comes back is done in the list at once (`TalkHost`): a task added, corrected, taken back.
///
/// One request at a time sorts, in the order things were said, so each phrase is read against the list the ones before it
/// have made. A phrase that ends while another is being sorted isn't left waiting: it is written down meanwhile, so that
/// only its words are left to sort when its turn comes. Nothing said is lost: a request that fails is sent again, with the
/// words if they were written down already, and what still can't get through is kept until `again`. A phrase that stops in
/// the middle of a thought leaves its last words to the next one; when there is none, they are sorted as they are. Only a
/// phrase the server can make nothing of, however often it is asked, is passed over (`refused`): it would hold up the rest.
@MainActor
final class Talk {
    typealias Send = (SpeakAsk, Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error>

    /// How long a request is waited for, and when it goes again.
    struct Pace {
        /// Before a failed request is sent again: a hiccup is over in a moment. After the last, it waits for `again`.
        var againAfter: [Duration] = [.milliseconds(600), .milliseconds(1500), .seconds(3)]
        /// No answer in this long means there will be none: before it begins, and between two lines of it.
        var firstByte: Duration = .seconds(12)
        var nextLine: Duration = .seconds(25)
    }

    /// How many phrases are written down side by side.
    private static let atOnce = 4
    /// A phrase the server can make nothing of is asked for this many times, then passed over.
    private static let askedMost = 3
    /// Sending a recording takes this long on a poor line: some 5 KB a second, on top of the wait for the first byte.
    private static let bytesPerMillisecond = 5

    private final class Phrase {
        let audio: Recording?
        let guess: String
        /// Nil until it is written down.
        var text: String?
        var busy = false
        var done = false
        /// How many times the server could make nothing of it.
        var failed = 0

        init(audio: Recording? = nil, guess: String = "", text: String? = nil) {
            self.audio = audio
            self.guess = guess
            self.text = text
        }
    }

    private weak var host: TalkHost?
    private let send: Send
    private let pace: Pace
    private var phrases: [Phrase] = []
    /// The last words sorted, when they stopped in the middle of a thought: no task yet, they go with the next phrase.
    private var unfinished = ""
    private var sorting = false
    private var ended = false
    private var over = false
    private var failed: AIFailure?
    /// Nothing is sent, until there's a reason to try again.
    private var held = false
    private var waits = false
    private var tries = 0
    private var wait: Task<Void, Never>?
    private var requests: [UUID: Task<AIFailure?, Never>] = [:]
    /// What an answer that was cut off had added already: the same words, sent again, don't add it a second time.
    private var landed: Set<String> = []
    /// Some of what was said couldn't be sorted at all (Claude won't, or the server can't): it was passed over.
    private(set) var refused = false

    init(host: TalkHost, pace: Pace = Pace(), send: @escaping Send) {
        self.host = host
        self.pace = pace
        self.send = send
    }

    /// Whether everything said is in the list and the talk is closed.
    var closed: Bool { over }

    /// Whether something said isn't in the list yet.
    var pending: Bool { !over && (phrases.contains { !$0.done } || (ended && !unfinished.isEmpty)) }

    /// What it can't go on for, if anything.
    var stuck: AIFailure? { failed }

    /// Whether nothing at all was made out of what was heard.
    var empty: Bool { phrases.allSatisfy { ($0.text ?? "").isEmpty } }

    /// How many phrases there are so far (the next one's number).
    var count: Int { phrases.count }

    /// A phrase, recorded; `guess`: what this device made of it. `last`: the person has finished with it (`finish` still
    /// has to be called).
    func hear(_ audio: Recording, guess: String = "", last: Bool = false) {
        ended = last
        push(Phrase(audio: audio, guess: guess))
    }

    /// Words written down already: typed, or heard by the device itself. `last`: as in `hear`.
    func say(_ words: String, last: Bool = false) {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        ended = last
        push(Phrase(text: text))
    }

    /// The person has finished: once everything said is in the list, the talk is over.
    func finish() {
        ended = true
        pump()
    }

    /// They have more to say after all (Speak was pressed again before the last tasks had come).
    func goOn() {
        ended = false
        again()
    }

    /// Tries again after it couldn't go on.
    func again() {
        guard !over, failed != nil else { return }
        tries = 0
        through()
        pump()
    }

    /// Lets go of everything not in the list yet.
    func drop() {
        over = true
        wait?.cancel()
        for run in requests.values { run.cancel() }
    }

    private func push(_ phrase: Phrase) {
        guard !over else { return }
        phrases.append(phrase)
        // More was said: worth another try (just one, and it is said that it can't go on until something gets through).
        held = false
        pump()
    }

    /// Something got through, or is tried again: nothing is held back any more.
    private func through() {
        held = false
        guard failed != nil else { return }
        failed = nil
        host?.fail(nil)
    }

    /// Sends what can be sent now.
    private func pump() {
        guard !over else { return }
        if pending != waits {
            waits = pending
            host?.waiting(waits)
        }
        guard !held, wait == nil else { return }
        let left = phrases.filter { !$0.done }
        guard let first = left.first else {
            if ended, !sorting { close() }
            return
        }
        if !sorting {
            // What is written down already, up to the first phrase that isn't (and as much as one request takes), is sorted
            // together; or that phrase is heard and sorted in one go.
            var size = 0
            let ready = Array(left.prefix { phrase in
                guard let text = phrase.text else { return false }
                size += text.utf16.count + 1
                return size <= SpeakAsk.wordsMax || phrase === first
            })
            if !ready.isEmpty { sort(ready) } else if !first.busy { sort([first]) }
        }
        var room = Self.atOnce - left.count { $0.busy && $0.text == nil }
        for phrase in left where phrase.text == nil && !phrase.busy && room > 0 {
            room -= 1
            write(phrase)
        }
    }

    /// Everything is sorted. A thought left in the middle is given one more look, now that no more is coming.
    private func close() {
        guard unfinished.isEmpty else { return sort([]) }
        over = true
        host?.end()
    }

    /// Sorts phrases into the list: their words, or (a single one, not written down yet) its recording. What the ones
    /// before left in the middle comes first; with no phrases at all, that is all there is.
    private func sort(_ sorted: [Phrase]) {
        guard let host else { return }
        sorting = true
        for phrase in sorted { phrase.busy = true }
        let recorded = sorted.first.flatMap { $0.text == nil ? $0 : nil }
        let from = sorted.first.map(place) ?? phrases.count
        let upTo = sorted.last.map(place) ?? from - 1
        // The numbers in the answer count these tasks, as they are now.
        let list = Array(host.list().suffix(SpeakAsk.listMax))
        let last = ended && phrases[(upTo + 1)...].allSatisfy(\.done)
        var ask = host.about()
        ask.earlier = words(of: phrases[..<from])
        ask.open = unfinished
        ask.words = recorded == nil ? words(of: sorted[...]) : ""
        ask.list = list.map(\.draft)
        ask.last = last
        ask.guess = recorded?.guess ?? ""
        var open = ""
        request(ask, recorded?.audio) { [weak self] event in
            guard let self, let host = self.host else { return }
            switch event {
            case .text(let text): if let recorded { self.written(recorded, text) }
            case .add(let task): self.land(task)
            case .change(let n, let task): if list.indices.contains(n - 1) { host.change(list[n - 1].id, to: task) }
            case .remove(let n): if list.indices.contains(n - 1) { host.remove(list[n - 1].id) }
            case .done(_, let left): open = left
            }
        } then: { [weak self] why in
            guard let self else { return }
            self.sorting = false
            for phrase in sorted { phrase.busy = false }
            guard !self.over else { return }
            if why == nil || why == .refused {
                if why != nil { self.refused = true }
                for phrase in sorted {
                    phrase.done = true
                    phrase.text = phrase.text ?? ""
                }
                self.unfinished = last ? "" : open
                self.landed = []
                self.tries = 0
                self.through()
                self.host?.sorted(upTo, open: !self.unfinished.isEmpty)
            } else if why == .failed, self.passOver(sorted) {
                if sorted.allSatisfy(\.done) { self.landed = [] }
            } else if let why {
                self.trouble(why)
            }
            self.pump()
        }
    }

    /// A new task, unless an answer cut off before had added it (the person may have renamed or deleted it since).
    private func land(_ task: TaskDraft) {
        guard landed.insert("\(task.date)|\(task.title.lowercased())").inserted else { return }
        host?.add(task)
    }

    /// The server had an answer for these, but could make nothing of them (unlike `busy` and `offline`, waiting is no use).
    /// For a recording, the words this device heard meanwhile will do; what has been asked for often enough is passed over.
    /// Answers whether that lets the talk go on.
    private func passOver(_ phrases: [Phrase]) -> Bool {
        if let first = phrases.first, first.text == nil, !first.guess.isEmpty {
            written(first, first.guess)
            return true
        }
        for phrase in phrases { phrase.failed += 1 }
        let hopeless = phrases.filter { $0.failed >= Self.askedMost }
        guard phrases.isEmpty ? tries >= Self.askedMost - 1 : !hopeless.isEmpty else { return false }
        // (a thought left in the middle was sorted with their words; after a recording nobody could hear, it waits on)
        if hopeless.allSatisfy({ $0.text != nil }) { unfinished = "" }
        for phrase in hopeless {
            phrase.done = true
            phrase.text = phrase.text ?? ""
            host?.sorted(place(phrase), open: false)
        }
        refused = true
        tries = 0
        return true
    }

    /// Writes a phrase down while others are being sorted.
    private func write(_ phrase: Phrase) {
        guard let host else { return }
        phrase.busy = true
        var ask = host.about()
        ask.sort = false
        ask.earlier = words(of: phrases[..<place(phrase)])
        request(ask, phrase.audio) { [weak self] event in
            if case .text(let text) = event { self?.written(phrase, text) }
        } then: { [weak self] why in
            guard let self else { return }
            phrase.busy = false
            guard !self.over else { return }
            if let why, phrase.text == nil {
                let kind = why == .refused ? .failed : why
                if kind != .failed || !self.passOver([phrase]) { self.trouble(kind) }
            }
            self.pump()
        }
    }

    private func place(_ phrase: Phrase) -> Int { phrases.firstIndex { $0 === phrase } ?? phrases.count }

    private func words(of phrases: ArraySlice<Phrase>) -> String {
        phrases.compactMap(\.text).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func written(_ phrase: Phrase, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        phrase.text = text
        // Nothing in it: nothing to sort.
        if text.isEmpty { phrase.done = true }
        host?.heard(place(phrase), text)
    }

    /// A request failed: it is sent again in a moment, a few times; then (or at once, when that is no use) it waits.
    private func trouble(_ why: AIFailure) {
        guard !held, wait == nil else { return }
        let cut = why == .offline && host?.online == false
        let final = why == .limit || why == .notConfigured
        // (What the server is still working on comes first: its tasks are kept, and it may leave enough tokens for the rest.)
        let others = final && !requests.isEmpty
        if (final && !others) || cut || tries >= pace.againAfter.count {
            held = true
            failed = why
            host?.fail(why)
            return
        }
        let pause = pace.againAfter[others ? 0 : tries]
        if !others { tries += 1 }
        wait = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self else { return }
            self.wait = nil
            self.pump()
        }
    }

    /// One request. `on` hears each event of the answer; `then` what went wrong, or nil when all went well.
    private func request(_ ask: SpeakAsk, _ audio: Recording?, on: @escaping (SpeakEvent) -> Void, then: @escaping (AIFailure?) -> Void) {
        var ask = ask
        ask.seconds = audio?.seconds ?? 0
        ask.voice = audio?.voice ?? 0
        let id = UUID()
        let pace = pace
        let sending = Duration.milliseconds((audio?.data.count ?? 0) / Self.bytesPerMillisecond)
        let run = Task { [weak self, send, ask] () -> AIFailure? in
            var silence: Task<Void, Never>?
            // A server that has gone quiet is given up on: the request is cut, which ends the wait for it below.
            @MainActor func expect(within time: Duration) {
                silence?.cancel()
                silence = Task { [weak self] in
                    try? await Task.sleep(for: time)
                    if !Task.isCancelled { self?.requests[id]?.cancel() }
                }
            }
            defer { silence?.cancel() }
            expect(within: pace.firstByte + sending)
            do {
                let events = try await send(ask, audio)
                expect(within: pace.nextLine)
                for try await event in events {
                    expect(within: pace.nextLine)
                    guard let self, !self.over else { return nil }
                    on(event)
                    // (the answer closes a moment later, once the server has counted what it cost: nothing waits for that)
                    if case .done(let left, _) = event {
                        self.host?.left(left)
                        return nil
                    }
                }
                // Cut off on the way.
                return .offline
            } catch APIError.unauthorized {
                self?.drop()
                self?.host?.signedOut()
                return .failed
            } catch {
                let failure = error as? AIFailure ?? .offline
                return failure == .tooLong ? .failed : failure
            }
        }
        requests[id] = run
        Task { [weak self] in
            let why = await run.value
            self?.requests[id] = nil
            then(why)
        }
    }
}
