import Foundation

/// A task this talk has put in the list.
struct MadeTask: Equatable {
    let id: String
    var draft: TaskDraft
}

/// The list a talk writes into, and whoever shows what was said (`TalkHost` in src/components/voice/talk.ts).
@MainActor
protocol TalkHost: AnyObject {
    /// Whether this device reads the words by itself as well, the moment they are said (`SaidTasks`).
    var reads: Bool { get }
    /// What goes with every request: the person's date, the day of a task said without one, their latest task titles.
    func about() -> SpeakAsk
    /// The tasks of this talk that are in the list now, in the order they were said.
    func list() -> [MadeTask]
    /// The server is asked with these tasks before it: what the person changes in them by hand from now on stays as they leave it.
    func asks(with ids: [String])
    /// A new task, said before `next` (nil: after all the others). Answers its id.
    @discardableResult func add(_ task: TaskDraft, before next: String?) -> String
    func change(_ id: String, to task: TaskDraft)
    func remove(_ id: String)
    /// Today's tokens left, after a request.
    func left(_ tokens: Int)
    /// Something said isn't in the list yet (true), or all of it is (false), if only as this device understood it.
    func waiting(_ yes: Bool)
    /// It can't go on for now; what was said is kept (see `again`). Nil: it goes on.
    func fail(_ why: AIFailure?)
    /// Everything said is in the list, and nothing more will come.
    func end()
    /// The session ran out: back to signing in.
    func signedOut()
    /// Whether the device has a network at all.
    var online: Bool { get }

    /// Phrase `n` (the listener's number for it, or its place among them) has been written down ("": there was nothing in it).
    func heard(_ n: Int, _ text: String)
}

/// What the person says becomes tasks in their list, phrase by phrase, while they are still talking
/// (src/components/voice/talk.ts).
///
/// **At once.** The moment a phrase is over, or may be, this device reads its own words of it (`sketch`, `SaidTasks`), and the tasks it
/// finds stand in the list: nobody waits for a server. If the person goes on, they change with what is said (`understand`).
///
/// **Then right.** Each phrase goes to the server as a recording (`hear`) or as words (`say`), which hears better and understands more, and
/// what it says is put in the place of what this device had made of the phrase, in one quiet change: a task that was right stays
/// untouched, one that wasn't is corrected where it stands. A server that is slow, refuses or can't be reached holds nothing back: then what
/// this device understood stands. Where the device has no words of its own, a task lands the moment the server has written it.
///
/// One request at a time sorts, in the order things were said, so each phrase is read against the list the ones before it
/// have made. A phrase that ends while another is being sorted isn't left waiting: it is written down meanwhile, so that
/// only its words are left to sort when its turn comes. Nothing said is lost: a request that fails is sent again, with the
/// words if they were written down already, and what nobody could write down yet is kept until `again`. A phrase that stops in
/// the middle of a thought leaves its last words to the next one; when there is none, they are sorted as they are. Only a
/// recording nobody can make anything of, however often the server is asked, is passed over (`refused`): it would hold up the rest.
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
        /// The person has finished, and what they said stands in the list as this device understood it: for so long the server may still
        /// put it right. A title that changes by itself later than that is only a surprise.
        var corrects: Duration = .seconds(8)
    }

    /// How many phrases are written down side by side.
    private static let atOnce = 4
    /// A phrase the server can make nothing of is asked for this many times, then passed over.
    private static let askedMost = 3
    /// Sending a recording takes this long on a poor line: some 5 KB a second, on top of the wait for the first byte.
    private static let bytesPerMillisecond = 5

    private final class Phrase {
        /// The listener's number for it (nil: it was typed).
        let n: Int?
        /// Nil: it is still being said, or it came as words.
        var audio: Recording?
        /// What this device has made of it so far ("" when nothing), and whether it is sure that it heard right.
        var guess = ""
        var sure = false
        /// Nil until it is written down.
        var text: String?
        /// It isn't over yet, or its recording is still on its way here: nothing of it goes to the server.
        var saying = true
        var busy = false
        var done = false
        /// How many times the server could make nothing of it.
        var failed = 0
        /// The server heard nothing in it, and this device did: its words are sorted instead.
        var unheard = false
        /// What the server heard at its end where this device heard "and so on".
        var misheard: String?

        // What this device has understood by itself (`understand`).
        /// The tasks it has put in the list for this phrase, as it read them.
        var made: [MadeTask] = []
        /// The phrase changes the task said before it.
        var bends = false
        /// Something in it is for the server to say.
        var waits = false
        /// The server won't say anything about it, or takes too long: all in it that may be a task is taken for one.
        var alone = false
        /// …and that is the last word on it.
        var kept = false
        /// The server's own tasks for it are coming into the list, one by one: this device reads it no more.
        var answered = false
        /// What there is once it has been said: the tasks as they are then, the day that holds, and a thought left in the middle.
        var after: [MadeTask] = []
        var day: DayKey?
        var open = ""

        init(_ n: Int?) { self.n = n }

        /// The words this device reads: its own (they were there first), or the server's, where it had none, heard something else
        /// altogether, or nobody else will read them.
        var words: String {
            guard let text, !text.isEmpty else { return guess }
            return guess.isEmpty || alone || SaidTasks.likeness(text, guess) < 0.5 ? text : guess
        }
        /// Something of it is in the list already.
        var shows: Bool { !made.isEmpty || bends }
    }

    weak var host: TalkHost?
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
    /// Whether something isn't there yet, and whether the server has more to say, as the host was told.
    private var told = (pending: false, working: false)
    private var tries = 0
    private var wait: Task<Void, Never>?
    private var patience: Task<Void, Never>?
    private var requests: [UUID: Task<AIFailure?, Never>] = [:]
    /// What an answer that was cut off had added already: the same words, sent again, don't add it a second time.
    private var landed: Set<String> = []
    /// Some of what was said couldn't be sorted at all: it was passed over.
    private(set) var refused = false

    /// The day that holds after what the server has sorted (nil: the usual one).
    private var day: DayKey?
    /// This device has written down words the app knows: it listens in the language that is spoken.
    private var knows = false
    /// The server has given up on so many phrases, or couldn't be reached for them: it isn't asked twice any more.
    private var losses = 0
    /// Tasks that stand in the list otherwise than the server knows them (a phrase it hasn't sorted yet has changed them, or it has just
    /// said something else): how it knows them, and how they stand.
    private var theirs: [String: TaskDraft] = [:]
    private var here: [String: TaskDraft] = [:]

    init(pace: Pace = Pace(), send: @escaping Send) {
        self.pace = pace
        self.send = send
    }

    /// Whether everything said is in the list and the talk is closed.
    var closed: Bool { over }

    /// Whether something said isn't in the list yet, not even as this device understood it.
    var pending: Bool { !over && (phrases.contains { !$0.done && !$0.saying && (!$0.shows || $0.waits) } || (ended && !unfinished.isEmpty)) }

    /// Whether the server still has something to say.
    var working: Bool { !over && (phrases.contains { !$0.done } || (ended && !unfinished.isEmpty)) }

    /// What it can't go on for, if anything.
    var stuck: AIFailure? { failed }

    /// Whether nothing at all was made out of what was heard.
    var empty: Bool { phrases.allSatisfy { ($0.text ?? $0.guess).isEmpty } }

    /// How many phrases there are so far.
    var count: Int { phrases.count { !$0.saying } }

    private var reads: Bool { host?.reads == true }

    // MARK: What is said

    /// What this device has made so far of phrase `n`, which is over, or may be: its tasks stand in the list at once. It comes again
    /// whenever the words change. `sure`: they are what was said.
    func sketch(_ words: String, sure: Bool = false, of n: Int) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !over, reads, !words.isEmpty else { return }
        let phrase = phrase(n)
        guard !phrase.done, words != phrase.guess || (sure && !phrase.sure) else { return }
        phrase.guess = words
        phrase.sure = phrase.sure || sure
        understand()
        tell()
    }

    /// A phrase, recorded; `guess`: what this device made of it. `last`: the person has finished with it (`finish` still
    /// has to be called).
    func hear(_ audio: Recording, guess: String = "", of n: Int? = nil, last: Bool = false) {
        guard !over else { return }
        ended = last
        let phrase = phrase(n)
        phrase.audio = audio
        if !guess.isEmpty { phrase.guess = guess }
        push(phrase)
    }

    /// Words written down already: typed, or heard by the device itself. `last`: as in `hear`.
    func say(_ words: String, of n: Int? = nil, last: Bool = false) {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !over else { return }
        ended = last
        let phrase = phrase(n)
        phrase.text = text
        push(phrase)
    }

    /// The person has finished: once everything said is in the list, the talk is over.
    func finish() {
        guard !over else { return }
        ended = true
        // (one that never came out of the microphone: its words are all there is)
        for phrase in phrases where phrase.saying {
            phrase.saying = false
            phrase.text = phrase.guess
            phrase.done = phrase.guess.isEmpty
        }
        understand()
        pump()
        guard reads, patience == nil else { return }
        patience = Task { [weak self, pace] in
            try? await Task.sleep(for: pace.corrects)
            if !Task.isCancelled { self?.wearsOut() }
        }
    }

    /// Tries again after it couldn't go on.
    func again() {
        guard !over, failed != nil else { return }
        tries = 0
        through()
        pump()
    }

    /// The server takes its time, and nothing is there yet: what this device can make of the words is there meanwhile.
    func hurry() {
        guard !over, reads else { return }
        for phrase in phrases where !phrase.done && (!phrase.shows || phrase.waits) && clear(phrase) { phrase.alone = true }
        understand()
        tell()
    }

    /// Lets go of everything not in the list yet.
    func drop() {
        over = true
        wait?.cancel()
        patience?.cancel()
        for run in requests.values { run.cancel() }
    }

    /// The phrase with this number, or a new one in its place.
    private func phrase(_ n: Int?) -> Phrase {
        if let n, let known = phrases.first(where: { $0.n == n }) { return known }
        let phrase = Phrase(n)
        phrases.insert(phrase, at: n.flatMap { n in phrases.firstIndex { $0.n.map { $0 > n } ?? false } } ?? phrases.count)
        return phrase
    }

    private func push(_ phrase: Phrase) {
        phrase.saying = false
        // More was said: worth another try (just one, and it is said that it can't go on until something gets through).
        held = false
        understand()
        pump()
    }

    /// Something got through, or is tried again: nothing is held back any more.
    private func through() {
        held = false
        guard failed != nil else { return }
        failed = nil
        host?.fail(nil)
    }

    private func tell() {
        let now = (pending: pending, working: working)
        guard now != told else { return }
        told = now
        host?.waiting(now.pending)
    }

    /// Sends what can be sent now.
    private func pump() {
        guard !over else { return }
        tell()
        guard !held, wait == nil else { return }
        let left = phrases.filter { !$0.done }
        guard let first = left.first else {
            if ended, !sorting { close() }
            return
        }
        if !sorting, !first.saying {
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
        for phrase in left where phrase.text == nil && phrase.audio != nil && !phrase.busy && room > 0 {
            room -= 1
            write(phrase)
        }
    }

    /// Everything is sorted. A thought left in the middle is given one more look, now that no more is coming.
    private func close() {
        if !unfinished.isEmpty {
            guard reads, let host else { return sort([]) }
            let ask = host.about()
            let said = SaidTasks.read(unfinished, today: ask.today, day: day ?? ask.day, weekStart: ask.weekStart, before: known().last?.draft.title, last: true, alone: true)
            unfinished = ""
            for task in said.tasks { host.add(task, before: nil) }
        }
        over = true
        patience?.cancel()
        tell()
        host?.end()
    }

    // MARK: What the server makes of it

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
        let list = Array(known().suffix(SpeakAsk.listMax))
        host.asks(with: list.map(\.id))
        let last = ended && phrases[(upTo + 1)...].allSatisfy(\.done)
        var ask = host.about()
        ask.earlier = words(of: phrases[..<from])
        ask.open = unfinished
        ask.words = recorded == nil ? words(of: sorted[...]) : ""
        ask.list = list.map(\.draft)
        ask.last = last
        ask.guess = recorded?.guess ?? ""
        var open = "", answer: [SpeakEvent] = [], added: [MadeTask] = []
        request(ask, recorded?.audio) { [weak self] event in
            guard let self, self.host != nil, !sorted.contains(where: \.kept) else { return }
            switch event {
            case .text(let text): if let recorded { self.written(recorded, text) }
            case .done(_, let left): open = left
            default:
                answer.append(event)
                // (Where something stands already, what the server says comes in its place all at once: one change, not several.)
                guard !sorted.contains(where: \.shows) else { return }
                for phrase in sorted { phrase.answered = true }
                added += self.take(answer, of: sorted, among: list)
                answer = []
                self.understand()
            }
        } then: { [weak self] why in
            guard let self else { return }
            self.sorting = false
            for phrase in sorted { phrase.busy = false }
            // (what this device had made of them was the last word meanwhile)
            guard !self.over, !sorted.contains(where: \.kept) else { return self.pump() }
            if why == nil, let recorded, recorded.unheard {
                recorded.unheard = false
                self.through()
            } else if why == nil {
                for phrase in sorted {
                    phrase.done = true
                    phrase.text = phrase.text ?? ""
                }
                _ = self.take(answer, of: sorted, among: list)
                self.unfinished = last ? "" : open
                self.landed = []
                self.tries = 0
                self.through()
                self.understand()
            } else {
                // (what an answer that was cut off has added is this device's from now on, and is put right by the next one)
                for phrase in sorted { phrase.answered = false }
                if self.reads, let first = sorted.first {
                    for task in added { self.here[task.id] = task.draft }
                    first.made += added
                }
                self.stopped(why!, sorted)
            }
            self.pump()
        }
    }

    /// An answer didn't come, or wasn't one.
    private func stopped(_ why: AIFailure, _ sorted: [Phrase]) {
        if why == .refused {
            // Claude won't sort it. What this device makes of it stands; nothing at all is said as it is.
            if !(reads && sorted.allSatisfy(clear) && keep(sorted)) {
                (refused, unfinished) = (true, "")
                for phrase in sorted {
                    phrase.done = true
                    phrase.text = phrase.text ?? ""
                }
            }
            landed = []
            tries = 0
            through()
        } else if why == .failed, passOver(sorted) {
            if sorted.allSatisfy(\.done) { landed = [] }
        } else {
            trouble(why)
        }
    }

    /// What the server says of these phrases, in the place of what this device had made of them. Answers what is new in the list.
    private func take(_ answer: [SpeakEvent], of sorted: [Phrase], among list: [MadeTask]) -> [MadeTask] {
        guard let host else { return [] }
        let made = sorted.flatMap(\.made), end = sorted.last?.day, tail = sorted.last?.misheard
        for phrase in sorted { (phrase.made, phrase.bends, phrase.waits) = ([], false, false) }
        var said: [TaskDraft] = [], moved: DayKey?
        for event in answer {
            switch event {
            case .add(let task):
                if let task = Self.clean(task, tail), !made.isEmpty || landed.insert("\(task.date)|\(task.title.lowercased())").inserted { said.append(task) }
            case .change(let n, let task):
                guard list.indices.contains(n - 1), let task = Self.clean(task, tail) else { continue }
                if task.date != list[n - 1].draft.date { moved = task.date }
                put(list[n - 1].id, as: task)
            case .remove(let n):
                if list.indices.contains(n - 1) { takeOut(list[n - 1].id) }
            default: break
            }
        }
        // (one that is on many days is made as such: `Said.create`)
        let from = zip(SaidTasks.matches(made.map(\.draft), said), said).map { Rhythm.read($1.title) == nil && Rhythm.read($1.notes) == nil ? $0 : nil }
        for i in made.indices where !from.contains(i) { takeOut(made[i].id) }
        let next = phrases.drop { $0 !== sorted.last }.dropFirst().flatMap(\.made).first?.id
        var new: [MadeTask] = []
        for (j, task) in said.enumerated() {
            if let i = from[j] {
                put(made[i].id, as: task)
            } else {
                new.append(MadeTask(id: host.add(task, before: from[(j + 1)...].compactMap(\.self).first.map { made[$0].id } ?? next), draft: task))
            }
        }
        day = said.last?.date ?? moved ?? end ?? day
        return new
    }

    /// A task as the server words it, without what only ends a list ("and so on"). Nil: it was nothing else.
    private static func clean(_ task: TaskDraft, _ tail: String?) -> TaskDraft? {
        var task = task
        task.title = Fillers.title(task.title, without: tail)
        return task.title.isEmpty ? nil : task
    }

    /// This is what a task is, as the server says. (What phrases it hasn't sorted yet do to it, they do again: `understand`.)
    private func put(_ id: String, as task: TaskDraft) {
        guard reads else { return host?.change(id, to: task) ?? () }
        theirs[id] = task
        if here[id] == nil { here[id] = host?.list().first { $0.id == id }?.draft }
    }

    private func takeOut(_ id: String) {
        forget(id)
        host?.remove(id)
    }

    private func forget(_ id: String) { (theirs[id], here[id]) = (nil, nil) }

    /// The server had an answer for these, but could make nothing of them (unlike `busy` and `offline`, waiting is no use).
    /// For a recording, the words this device heard meanwhile will do; what has been asked for often enough is passed over.
    /// Answers whether that lets the talk go on.
    private func passOver(_ phrases: [Phrase]) -> Bool {
        if let first = phrases.first, first.text == nil, !first.guess.isEmpty {
            written(first, first.guess)
            return true
        }
        for phrase in phrases { phrase.failed += 1 }
        if reads, !phrases.isEmpty, phrases.allSatisfy(clear) {
            // Their words are read here as well as that goes, and nobody waits: the server is asked once more, in a moment, and once it
            // has let a phrase down twice, no more than once for each.
            if losses > 0 || phrases.contains(where: { $0.failed > 1 }) {
                _ = keep(phrases)
                return true
            }
            for phrase in phrases { phrase.alone = true }
            understand()
            return false
        }
        let hopeless = phrases.filter { $0.failed >= Self.askedMost }
        guard phrases.isEmpty ? tries >= Self.askedMost - 1 : !hopeless.isEmpty else { return false }
        // (a thought left in the middle was sorted with their words; after a recording nobody could hear, it waits on)
        if hopeless.allSatisfy({ $0.text != nil }) { unfinished = "" }
        for phrase in hopeless {
            phrase.done = true
            phrase.text = phrase.text ?? ""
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
        ask.guess = phrase.guess
        request(ask, phrase.audio) { [weak self] event in
            if case .text(let text) = event, !phrase.kept { self?.written(phrase, text) }
        } then: { [weak self] why in
            guard let self else { return }
            phrase.busy = false
            guard !self.over, !phrase.kept else { return self.pump() }
            phrase.unheard = false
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
        // (The server heard nothing where this device did: its words are sorted next.)
        if text.isEmpty, reads, phrase.shows {
            phrase.unheard = true
            phrase.text = phrase.guess
            return
        }
        phrase.misheard = Fillers.misheard(in: text, beside: phrase.guess)
        phrase.text = phrase.misheard == nil ? text : Fillers.title(text, without: phrase.misheard)
        // Nothing in it: nothing to sort.
        if text.isEmpty { phrase.done = true }
        host?.heard(phrase.n ?? place(phrase), phrase.text ?? "")
        understand()
        tell()
    }

    /// A request failed: it is sent again in a moment, a few times; then (or at once, when that is no use) it waits.
    private func trouble(_ why: AIFailure) {
        guard !held, wait == nil else { return }
        let cut = why == .offline && host?.online == false
        let final = why == .limit || why == .notConfigured
        // (What the server is still working on comes first: its tasks are kept, and it may leave enough tokens for the rest.)
        let others = final && !requests.isEmpty
        let left = phrases.filter { !$0.done && !$0.saying }, mine = reads ? Array(left.prefix(while: clear)) : []
        let all = !mine.isEmpty && mine.count == left.count
        if (final && !others) || cut || tries >= pace.againAfter.count || (losses > 0 && !final && all) {
            // What this device has understood by itself stands. Only what nobody has written down yet is kept for later.
            if !mine.isEmpty { _ = keep(mine) }
            if all, !final { return through() }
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

    // MARK: What this device makes of it by itself

    /// Its words are known, and this device was listening in the right language.
    private func clear(_ phrase: Phrase) -> Bool {
        !phrase.words.isEmpty && (knows || phrase.sure || phrase.words == phrase.text)
    }

    /// The tasks the server knows of, as it knows them: without what this device has made of the phrases it hasn't sorted yet.
    private func known() -> [MadeTask] {
        let own = Set(phrases.flatMap { $0.made.map(\.id) })
        return (host?.list() ?? []).filter { !own.contains($0.id) }.map { task in
            // (changed by hand since: that is how it is)
            here[task.id] == task.draft ? MadeTask(id: task.id, draft: theirs[task.id] ?? task.draft) : task
        }
    }

    /// Reads by itself what the server hasn't sorted yet, and makes the list so: phrase by phrase, each after what the ones before it came
    /// to. What stands in the list stays where it is, and changes only where it has to.
    private func understand() {
        guard let host, host.reads, !over else { return }
        /// A task of the talk: what it should be, how it stands in the list (nil: it isn't there), and how the server knows it.
        struct Slot {
            var id: String?
            var draft: TaskDraft
            var now: TaskDraft?
            var theirs: TaskDraft?
            var gone = false
        }
        let ask = host.about(), left = phrases.filter { !$0.done }
        let now = Dictionary(host.list().map { ($0.id, $0.draft) }, uniquingKeysWith: { $1 })
        var slots = known().map { Slot(id: $0.id, draft: $0.draft, now: now[$0.id], theirs: $0.draft) }
        var day = day ?? ask.day, open = unfinished
        /// Of each phrase: which slots are its own, and all of them as they are after it.
        var read: [(phrase: Phrase, own: Range<Int>, after: [TaskDraft])] = []
        for phrase in left {
            let first = slots.count, words = phrase.words
            if !words.isEmpty, !phrase.answered {
                let before = slots.indices.last { !slots[$0].gone }
                let said = SaidTasks.read(words, after: open, today: ask.today, day: day, weekStart: ask.weekStart, before: before.map { slots[$0].draft.title },
                                          last: ended && phrase === left.last, trusts: knows || phrase.sure || words == phrase.text, alone: phrase.alone)
                if said.knows, words == phrase.guess { knows = true }
                if said.bends, let before { slots[before].draft = said.bent(slots[before].draft) }
                if let back = said.takesBack {
                    let there = slots.indices.filter { !slots[$0].gone }
                    if let i = SaidTasks.meant(by: back, in: there.map { slots[$0].draft }) { slots[there[i]].gone = true }
                }
                let from = SaidTasks.matches(phrase.made.map(\.draft), said.tasks)
                slots += zip(from, said.tasks).map { i, task in Slot(id: i.map { phrase.made[$0].id }, draft: task, now: i.map { here[phrase.made[$0].id] ?? phrase.made[$0].draft }) }
                slots += phrase.made.indices.filter { !from.contains($0) }.map { Slot(id: phrase.made[$0].id, draft: phrase.made[$0].draft, gone: true) }
                (phrase.bends, phrase.waits) = (said.bends && before != nil, said.waits)
                (day, open) = (said.day, said.open)
            }
            (phrase.day, phrase.open) = (day, open)
            read.append((phrase, first..<slots.count, slots.map(\.draft)))
        }
        for slot in slots where slot.gone { if let id = slot.id { takeOut(id) } }
        for i in slots.indices where !slots[i].gone {
            let draft = slots[i].draft
            guard let id = slots[i].id else {
                let id = host.add(draft, before: slots[(i + 1)...].first { !$0.gone && $0.id != nil }?.id)
                (slots[i].id, here[id]) = (id, draft)
                continue
            }
            if draft != slots[i].now { host.change(id, to: draft) }
            if let known = slots[i].theirs, known == draft { forget(id) } else { (theirs[id], here[id]) = (slots[i].theirs, draft) }
        }
        for (phrase, own, after) in read {
            phrase.made = own.compactMap { i in slots[i].gone ? nil : slots[i].id.map { MadeTask(id: $0, draft: after[i]) } }
            phrase.after = after.indices.compactMap { i in slots[i].gone ? nil : slots[i].id.map { MadeTask(id: $0, draft: after[i]) } }
        }
    }

    /// What this device has made of these phrases, the first there are, is the last word on them. Answers whether anything came of them.
    private func keep(_ kept: [Phrase]) -> Bool {
        for phrase in kept { phrase.alone = true }
        understand()
        // (phrases after them may have changed the same tasks since)
        for task in kept.last?.after ?? [] {
            if let now = here[task.id], now != task.draft { theirs[task.id] = task.draft } else { forget(task.id) }
        }
        let some = kept.contains(where: \.shows)
        (day, unfinished) = (kept.last?.day ?? day, kept.last?.open ?? "")
        for phrase in kept {
            (phrase.done, phrase.kept) = (true, true)
            phrase.text = phrase.words
            phrase.made = []
        }
        losses += 1
        tries = 0
        return some
    }

    /// The server has had its time: what stands stays so.
    private func wearsOut() {
        let left = phrases.filter { !$0.done }
        guard !over, failed == nil, !left.isEmpty, left.allSatisfy(clear) else { return }
        wait?.cancel()
        wait = nil
        _ = keep(left)
        for run in requests.values { run.cancel() }
        pump()
    }

    // MARK: Requests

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
