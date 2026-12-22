import XCTest
@testable import Hyperanchor

/// Speak puts tasks in the list phrase by phrase, while the person is still talking. The rules that keep that right
/// (`Talk`; the web's scripts/speak.test.mjs): a phrase is sorted against the list the ones before it have made, in the
/// order they were said, and nothing said is lost when a request fails.
@MainActor
final class TalkTests: XCTestCase {
    private let today = DayKey("2026-12-21")!
    private var tomorrow: DayKey { today.adding(days: 1) }
    private var server: TalkServer!
    private var list: TalkList!
    private var talk: Talk!

    override func setUp() async throws {
        server = TalkServer(today: today)
        list = TalkList(today: today)
        talk = makeTalk()
    }

    override func tearDown() async throws {
        talk.drop()
    }

    private func makeTalk(_ change: (inout Talk.Pace) -> Void = { _ in }) -> Talk {
        var pace = Talk.Pace(againAfter: [.milliseconds(10), .milliseconds(10), .milliseconds(10)])
        change(&pace)
        return Talk(host: list, pace: pace) { [server] ask, audio in try await server!.send(ask, audio) }
    }

    /// Waits until something is so (or gives up after two seconds).
    private func until(_ what: String = "", line: UInt = #line, _ isSo: () -> Bool) async {
        for _ in 0..<400 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(isSo(), "waited in vain \(what)", line: line)
    }

    private func piece(_ name: String) -> Recording { Recording(data: Data(name.utf8), seconds: 2, voice: 1.5) }
    private var calls: [TalkServer.Call] { server.calls }

    func testAPhraseIsHeardAndSortedInOneRequest() async {
        talk.hear(piece("one"), guess: "call mom")
        await until { calls.count == 1 }
        XCTAssertEqual(calls[0].audio, "one")
        XCTAssertEqual(calls[0].ask.guess, "call mom")
        XCTAssertEqual([calls[0].ask.seconds, calls[0].ask.voice], [2, 1.5])
        XCTAssertFalse(calls[0].ask.last)
        XCTAssertTrue(calls[0].ask.list.isEmpty)
        calls[0].text("call mom")
        calls[0].add("Call mom")
        // In the list before the answer is over.
        await until { list.titles == "Call mom" }
        XCTAssertTrue(talk.pending)
        calls[0].done()
        await until { !talk.pending }
        XCTAssertEqual(list.heard, ["0 call mom"])
        XCTAssertEqual(list.sorted, ["0"])
        XCTAssertEqual(list.waits, [true, false], "a task was on its way, then nothing more was")
        XCTAssertEqual(list.tokens, [9000])
        XCTAssertEqual(list.ends, 0, "the person may say more")
        talk.finish()
        XCTAssertEqual(list.ends, 1)
        XCTAssertTrue(talk.closed)
    }

    func testPhrasesSaidMeanwhileAreWrittenDownThenSortedTogether() async {
        talk.hear(piece("one"))
        talk.hear(piece("two"))
        talk.hear(piece("three"))
        await until { calls.count == 3 }
        XCTAssertEqual(calls.map(\.audio), ["one", "two", "three"])
        XCTAssertEqual(calls.map(\.ask.sort), [true, false, false])
        calls[1].text("buy bread")
        calls[1].done()
        calls[2].text("and milk")
        calls[2].done()
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(calls.count, 3, "one at a time sorts")
        calls[0].text("call mom")
        calls[0].add("Call mom")
        calls[0].done()
        await until { calls.count == 4 }
        XCTAssertNil(calls[3].audio)
        XCTAssertEqual([calls[3].ask.earlier, calls[3].ask.words], ["call mom", "buy bread and milk"])
        XCTAssertEqual(calls[3].ask.list.map(\.title), ["Call mom"])
        calls[3].add("Buy bread and milk")
        calls[3].done()
        await until { list.titles == "Call mom, Buy bread and milk" }
    }

    func testAPhraseStillBeingWrittenDownHoldsBackTheOnesAfterIt() async {
        talk.hear(piece("one"))
        talk.hear(piece("two"))
        talk.hear(piece("three"))
        await until { calls.count == 3 }
        calls[2].text("third")
        calls[2].done()
        calls[0].text("first")
        calls[0].done()
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(calls.count, 3, "the third waits for the second")
        calls[1].text("second")
        calls[1].done()
        await until { calls.count == 4 }
        XCTAssertEqual(calls[3].ask.words, "second third")
    }

    func testNoMoreThanFourPhrasesAreWrittenDownAtOnce() async {
        for n in 1...6 { talk.hear(piece("\(n)")) }
        await until { calls.count == 4 }
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(calls.map(\.audio), ["1", "2", "3", "4"])
        calls[2].text("third")
        calls[2].done()
        await until { calls.count == 5 }
        XCTAssertEqual(calls[4].audio, "5")
    }

    func testACorrectionChangesTheTaskItMeansAndATaskTakenBackLeaves() async {
        talk.say("call mom and book the dentist on friday")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Book the dentist", tomorrow)
        calls[0].done()
        await until { !talk.pending }
        let dentist = list.made[1].id
        talk.say("no today and forget mom")
        await until { calls.count == 2 }
        calls[1].change(2, "Book the dentist", today)
        calls[1].remove(1)
        // (a number that isn't in the list changes nothing)
        calls[1].remove(7)
        calls[1].done()
        await until { list.titles == "Book the dentist" }
        XCTAssertEqual(list.made[0].id, dentist)
        XCTAssertEqual(list.made[0].draft.date, today)
    }

    func testAThoughtLeftInTheMiddleIsSortedOnceMoreWhenNoMoreIsComing() async {
        talk.say("in the evening I have to")
        await until { calls.count == 1 }
        calls[0].done(open: "in the evening I have to")
        await until { !talk.pending }
        XCTAssertEqual(list.sorted, ["0 open"])
        talk.finish()
        XCTAssertTrue(talk.pending, "something may still come of it")
        await until { calls.count == 2 }
        XCTAssertNil(calls[1].audio)
        XCTAssertEqual([calls[1].ask.words, calls[1].ask.open], ["", "in the evening I have to"])
        XCTAssertTrue(calls[1].ask.last)
        XCTAssertEqual(list.ends, 0)
        calls[1].add("Do something in the evening")
        calls[1].done()
        await until { list.ends == 1 }
        XCTAssertEqual(list.titles, "Do something in the evening")
        XCTAssertEqual(list.sorted, ["0 open", "0"])
        XCTAssertEqual(list.waits, [true, false, true, false])
    }

    func testAThoughtLeftInTheMiddleGoesWithTheNextPhrase() async {
        let open = "and in the evening I have to"
        talk.say("buy bread \(open)")
        await until { calls.count == 1 }
        calls[0].add("Buy bread")
        calls[0].done(open: open)
        await until { !talk.pending }
        talk.hear(piece("two"), guess: "water the plants")
        await until { calls.count == 2 }
        XCTAssertEqual(calls[1].audio, "two")
        XCTAssertEqual([calls[1].ask.open, calls[1].ask.words, calls[1].ask.earlier], [open, "", "buy bread \(open)"])
        calls[1].text("water the plants")
        calls[1].cut()
        // Asked again: it stays with it.
        await until { calls.count == 3 }
        XCTAssertNil(calls[2].audio)
        XCTAssertEqual([calls[2].ask.open, calls[2].ask.words], [open, "water the plants"])
        calls[2].add("Water the plants")
        calls[2].done()
        await until { !talk.pending }
        talk.say("call mom", last: true)
        talk.finish()
        await until { calls.count == 4 }
        XCTAssertEqual(calls[3].ask.open, "")
        XCTAssertTrue(calls[3].ask.last)
        calls[3].done(open: "call mom")
        await until { list.ends == 1 }
        XCTAssertEqual(calls.count, 4, "the end is the end")
    }

    func testTheNextPhraseDoesntWaitForTheAnswerBeforeItToClose() async {
        talk.say("call mom")
        await until { calls.count == 1 }
        talk.say("buy bread")
        calls[0].last()
        await until { calls.count == 2 }
        XCTAssertEqual(calls[1].ask.words, "buy bread")
    }

    func testAnAnswerCutOffKeepsWhatCameAndAsksAgainWithTheWords() async {
        talk.hear(piece("one"))
        await until { calls.count == 1 }
        calls[0].text("call mom and buy bread")
        calls[0].add("Call mom")
        await until { list.titles == "Call mom" }
        calls[0].cut()
        await until { calls.count == 2 }
        XCTAssertNil(calls[1].audio, "heard already: only the words go")
        XCTAssertEqual(calls[1].ask.words, "call mom and buy bread")
        XCTAssertEqual(calls[1].ask.list.map(\.title), ["Call mom"])
        calls[1].add("Buy bread")
        calls[1].done()
        await until { list.titles == "Call mom, Buy bread" }
    }

    func testABusyServerIsWaitedOutAndTokensUsedUpAreNot() async {
        talk.say("call mom")
        await until { calls.count == 1 }
        calls[0].refuse(.busy)
        await until { calls.count == 2 }
        XCTAssertEqual(list.fails, [])
        calls[1].refuse(.limit)
        await until { list.fails.count == 1 }
        XCTAssertEqual(list.fails, [.limit])
        XCTAssertTrue(talk.pending, "what was said is kept")
        talk.finish()
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual([calls.count, list.ends], [2, 0])
        talk.again()
        XCTAssertEqual(list.fails, [.limit, nil], "it goes on")
        await until { calls.count == 3 }
        XCTAssertEqual(calls[2].ask.words, "call mom")
    }

    func testAfterThreeMoreTriesItWaitsAndMoreWordsTryOnce() async {
        talk.say("call mom")
        for n in 1...4 {
            await until { calls.count == n }
            calls[n - 1].refuse(.busy)
        }
        await until { list.fails == [.busy] }
        XCTAssertEqual(talk.stuck, .busy)
        // Something more is said: one more try, and it isn't said again that it can't go on… until it gets through.
        talk.say("buy bread")
        await until { calls.count == 5 }
        XCTAssertEqual(calls[4].ask.words, "call mom buy bread")
        XCTAssertEqual(list.fails, [.busy])
        calls[4].add("Call mom")
        calls[4].add("Buy bread")
        calls[4].done()
        await until { !talk.pending }
        XCTAssertEqual(list.fails, [.busy, nil])
        XCTAssertNil(talk.stuck)
    }

    func testWithoutANetworkItWaitsAtOnce() async {
        list.online = false
        talk.say("call mom")
        await until { calls.count == 1 }
        calls[0].cut()
        await until { list.fails == [.offline] }
        XCTAssertEqual(calls.count, 1)
        list.online = true
        talk.again()
        await until { calls.count == 2 }
        calls[1].add("Call mom")
        calls[1].done()
        await until { list.titles == "Call mom" }
    }

    func testAServerThatHasGoneQuietIsGivenUpOn() async {
        talk = makeTalk { $0.firstByte = .milliseconds(30); $0.nextLine = .milliseconds(30) }
        talk.hear(piece("one"))
        await until { calls.count == 1 }
        // Not a word from it: the recording goes again.
        await until { calls.count == 2 }
        XCTAssertTrue(calls[0].cancelled)
        XCTAssertEqual(calls[1].audio, "one")
        // The words, and then nothing more: they go again without the recording.
        calls[1].text("call mom")
        await until { calls.count == 3 }
        XCTAssertTrue(calls[1].cancelled)
        XCTAssertEqual(calls[2].ask.words, "call mom")
    }

    func testAPhraseThatCouldntBeWrittenDownIsAskedAgainOnceTheOneBeforeGetsThrough() async {
        list.online = false
        talk.hear(piece("one"))
        talk.hear(piece("two"), last: true)
        talk.finish()
        await until { calls.count == 2 }
        calls[1].cut()
        await until { talk.stuck == .offline }
        calls[0].text("call mom")
        calls[0].add("Call mom")
        calls[0].done()
        await until { calls.count == 3 }
        XCTAssertNil(talk.stuck)
        XCTAssertEqual(calls[2].audio, "two")
        XCTAssertTrue(calls[2].ask.last)
        calls[2].text("buy bread")
        calls[2].add("Buy bread")
        calls[2].done()
        await until { list.ends == 1 }
        XCTAssertEqual(list.titles, "Call mom, Buy bread")
        XCTAssertEqual(list.fails, [.offline, nil])
    }

    func testTokensUsedUpWhatTheServerHasTakenAlreadyStillComesThenItIsSaid() async {
        talk.hear(piece("one"))
        talk.hear(piece("two"))
        await until { calls.count == 2 }
        calls[1].refuse(.limit)
        try? await Task.sleep(for: .milliseconds(5))
        XCTAssertEqual(list.fails, [])
        calls[0].text("call mom")
        calls[0].add("Call mom")
        calls[0].done()
        await until { !list.made.isEmpty && calls.count >= 3 }
        calls.last?.refuse(.limit)
        await until { list.fails.count == 1 }
        XCTAssertEqual(list.titles, "Call mom")
        XCTAssertEqual(list.fails, [.limit])
    }

    func testARecordingTheServerCanMakeNothingOfNoLongerHoldsUpTheRest() async {
        talk.hear(piece("one"))
        talk.hear(piece("two"), last: true)
        talk.finish()
        await until { calls.count == 2 }
        calls[1].text("buy bread")
        calls[1].done()
        for n in [0, 2, 3] {
            await until { calls.count > n }
            XCTAssertEqual(calls[n].audio, "one")
            calls[n].error(.failed)
        }
        await until { calls.count == 5 }
        XCTAssertNil(calls[4].audio)
        XCTAssertEqual(calls[4].ask.words, "buy bread")
        XCTAssertTrue(calls[4].ask.last)
        calls[4].add("Buy bread")
        calls[4].done()
        await until { list.ends == 1 }
        XCTAssertEqual(list.titles, "Buy bread")
        XCTAssertTrue(talk.refused)
        XCTAssertEqual(list.fails, [])
    }

    func testARecordingTheServerCantMakeOutIsSortedByTheWordsThisDeviceHeard() async {
        talk.hear(piece("one"), guess: "call mom", last: true)
        talk.finish()
        await until { calls.count == 1 }
        calls[0].error(.failed)
        await until { calls.count == 2 }
        XCTAssertNil(calls[1].audio)
        XCTAssertEqual(calls[1].ask.words, "call mom")
        XCTAssertEqual(list.heard, ["0 call mom"])
        calls[1].add("Call mom")
        calls[1].done()
        await until { list.ends == 1 }
        XCTAssertEqual(list.titles, "Call mom")
        XCTAssertFalse(talk.refused)
    }

    func testAThoughtLeftInTheMiddleWaitsOnPastARecordingNobodyCouldHear() async {
        talk.say("call mom and tomorrow")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done(open: "and tomorrow")
        await until { list.sorted.count == 1 }
        talk.hear(piece("two"), last: true)
        talk.finish()
        for n in 1...3 {
            await until { calls.count > n }
            XCTAssertEqual(calls[n].audio, "two")
            XCTAssertEqual(calls[n].ask.open, "and tomorrow")
            calls[n].error(.failed)
        }
        // It is asked about by itself, and doesn't hold up the end either.
        for n in 4...6 {
            await until { calls.count > n }
            XCTAssertNil(calls[n].audio)
            XCTAssertEqual([calls[n].ask.words, calls[n].ask.open], ["", "and tomorrow"])
            calls[n].error(.failed)
        }
        await until { list.ends == 1 }
        XCTAssertEqual(list.titles, "Call mom")
        XCTAssertTrue(talk.refused)
    }

    func testWhatAnAnswerCutOffHadAddedIsntAddedAgainThoughThePersonHasDeletedIt() async {
        talk.say("call mom and buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].cut()
        await until { list.titles == "Call mom" }
        list.remove(list.made[0].id)
        await until { calls.count == 2 }
        calls[1].add("Call mom")
        calls[1].add("Buy bread")
        calls[1].done()
        await until { !talk.pending }
        XCTAssertEqual(list.titles, "Buy bread")
        talk.say("call mom after all")
        await until { calls.count == 3 }
        calls[2].add("Call mom")
        await until { list.titles == "Buy bread, Call mom" }
    }

    func testWordsThatWaitTogetherGoInAsManyRequestsAsTheyNeed() async {
        talk.say("call mom")
        await until { calls.count == 1 }
        let (first, second) = (String(repeating: "a", count: 4000), String(repeating: "b", count: 3000))
        talk.say(first)
        talk.say(second)
        calls[0].done()
        await until { calls.count == 2 }
        XCTAssertEqual(calls[1].ask.words, first)
        calls[1].done()
        await until { calls.count == 3 }
        XCTAssertEqual(calls[2].ask.words, second)
    }

    func testWhatClaudeWontSortIsPassedOver() async {
        talk.say("something")
        await until { calls.count == 1 }
        calls[0].error(.refused)
        await until { !talk.pending }
        XCTAssertTrue(talk.refused)
        talk.say("call mom")
        talk.finish()
        await until { calls.count == 2 }
        calls[1].add("Call mom")
        calls[1].done()
        await until { list.ends == 1 }
        XCTAssertEqual(list.titles, "Call mom")
    }

    func testSpeakingAgainBeforeTheLastTasksHaveComeGoesOnWithTheSameTalk() async {
        talk.say("call mom")
        talk.finish()
        await until { calls.count == 1 }
        talk.goOn()
        calls[0].add("Call mom")
        calls[0].done()
        await until { !talk.pending }
        XCTAssertEqual(list.ends, 0)
        talk.say("tomorrow", last: true)
        talk.finish()
        await until { calls.count == 2 }
        XCTAssertEqual(calls[1].ask.earlier, "call mom")
        calls[1].change(1, "Call mom", tomorrow)
        calls[1].done()
        await until { list.ends == 1 }
        XCTAssertEqual(list.made[0].draft.date, tomorrow)
    }

    func testNothingInAPhraseIsNothingToSort() async {
        talk.hear(piece("one"))
        await until { calls.count == 1 }
        calls[0].text("")
        calls[0].done()
        await until { !talk.pending }
        XCTAssertTrue(talk.empty)
        talk.finish()
        XCTAssertEqual([calls.count, list.ends], [1, 1])
    }

    func testATalkThatIsDroppedChangesNothingMore() async {
        talk.say("call mom")
        await until { calls.count == 1 }
        talk.drop()
        await until { calls[0].cancelled }
        calls[0].add("Call mom")
        calls[0].done()
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(list.made.isEmpty)
        XCTAssertEqual(list.ends, 0)
        XCTAssertFalse(talk.pending)
    }

    func testSignedOutGoesBackToSigningIn() async {
        talk.say("call mom")
        await until { calls.count == 1 }
        calls[0].refuse(APIError.unauthorized)
        await until { list.out == 1 }
        XCTAssertEqual(list.fails, [])
    }

    /// Nothing holds on to a talk that is over with its screen.
    func testATalkLetsGo() async {
        weak var gone: Talk?
        do {
            let talk = makeTalk()
            gone = talk
            talk.say("call mom")
            await until { calls.count == 1 }
            calls[0].add("Call mom")
            calls[0].done()
            await until { !talk.pending }
            talk.finish()
        }
        await until { gone == nil }
    }
}

/// The server, played by the test: each request waits in `calls` until the test answers it line by line (`text`, `add`, …,
/// `done`; `last`: the end, with the answer still open), refuses it or cuts it off.
@MainActor
final class TalkServer {
    @MainActor
    final class Call {
        let ask: SpeakAsk
        let audio: String?
        private(set) var cancelled = false
        private let today: DayKey
        private let events = AsyncThrowingStream<SpeakEvent, Error>.makeStream()
        private let opening = AsyncThrowingStream<Void, Error>.makeStream()

        fileprivate init(_ ask: SpeakAsk, _ audio: Recording?, today: DayKey) {
            self.ask = ask
            self.audio = audio.map { String(decoding: $0.data, as: UTF8.self) }
            self.today = today
            events.continuation.onTermination = { [weak self] end in
                guard case .cancelled = end else { return }
                Task { @MainActor in self?.cancelled = true }
            }
        }

        fileprivate func answer() async throws -> AsyncThrowingStream<SpeakEvent, Error> {
            for try await _ in opening.stream { return events.stream }
            cancelled = true
            throw CancellationError()
        }

        private func line(_ event: SpeakEvent) {
            opening.continuation.yield()
            events.continuation.yield(event)
        }

        func text(_ text: String) { line(.text(text)) }
        func add(_ title: String, _ date: DayKey? = nil) { line(.add(TaskDraft(title: title, date: date ?? today))) }
        func change(_ n: Int, _ title: String, _ date: DayKey) { line(.change(n: n, TaskDraft(title: title, date: date))) }
        func remove(_ n: Int) { line(.remove(n: n)) }
        func last(open: String = "") { line(.done(left: 9000, open: open)) }
        func done(open: String = "") {
            last(open: open)
            events.continuation.finish()
        }
        func cut() {
            opening.continuation.yield()
            events.continuation.finish()
        }
        func error(_ why: AIFailure) {
            opening.continuation.yield()
            events.continuation.finish(throwing: why)
        }
        func refuse(_ why: AIFailure) { refuse(why as Error) }
        func refuse(_ why: Error) { opening.continuation.finish(throwing: why) }
    }

    private let today: DayKey
    private(set) var calls: [Call] = []

    init(today: DayKey) { self.today = today }

    func send(_ ask: SpeakAsk, _ audio: Recording?) async throws -> AsyncThrowingStream<SpeakEvent, Error> {
        let call = Call(ask, audio, today: today)
        calls.append(call)
        return try await call.answer()
    }
}

/// A list a talk writes into, and everything it was told.
@MainActor
private final class TalkList: TalkHost {
    private let today: DayKey
    private(set) var made: [Made] = []
    private(set) var tokens: [Int] = []
    private(set) var waits: [Bool] = []
    private(set) var fails: [AIFailure?] = []
    private(set) var ends = 0
    private(set) var out = 0
    private(set) var heard: [String] = []
    private(set) var sorted: [String] = []
    var online = true
    var titles: String { made.map(\.draft.title).joined(separator: ", ") }

    init(today: DayKey) { self.today = today }

    func about() -> SpeakAsk { SpeakAsk(today: today, weekStart: 1, day: today) }
    func list() -> [Made] { made }
    func add(_ task: TaskDraft) { made.append(Made(id: UUID().uuidString, draft: task)) }
    func change(_ id: String, to task: TaskDraft) { made[made.firstIndex { $0.id == id }!].draft = task }
    func remove(_ id: String) { made.removeAll { $0.id == id } }
    func left(_ tokens: Int) { self.tokens.append(tokens) }
    func waiting(_ yes: Bool) { waits.append(yes) }
    func fail(_ why: AIFailure?) { fails.append(why) }
    func end() { ends += 1 }
    func signedOut() { out += 1 }
    func heard(_ n: Int, _ text: String) { heard.append("\(n) \(text)") }
    func sorted(_ n: Int, open: Bool) { sorted.append(open ? "\(n) open" : "\(n)") }
}
