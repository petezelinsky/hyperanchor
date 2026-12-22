import SwiftUI
import XCTest
@testable import Hyperanchor

/// Speak your tasks: the language guess, when listening ends by itself, the meter, the drafts and the screen's steps.
final class VoiceTests: XCTestCase {
    // MARK: Spoken language

    /// The expected values are what the web's `guessLanguage` (src/components/voice/dictation.ts) answers for the same
    /// samples and languages.
    func testLanguageIsGuessedLikeTheWeb() {
        let cases: [([String], [String], String)] = [
            (["Call the bank", "Buy oat milk", "Book the flights"], ["en-US"], "en-US"),
            (["Позвонить в банк", "Купить молоко"], ["en-US", "ru-RU"], "ru-RU"),
            (["Позвонить в банк", "Купить молоко"], ["en-US"], "ru-RU"),
            (["Зустріч із лікарем", "Купити хліб"], ["en-US"], "uk-UA"),
            (["Зустріч із лікарем", "Купити хліб", "Съесть ещё"], ["en-US"], "ru-RU"),
            (["銀行に電話する", "牛乳を買う", "友達にメールを送る"], ["en-US"], "en-US"),
            (["東京駅で会議資料を印刷", "新幹線予約"], ["en-US"], "ja-JP"),
            (["给银行打电话", "买牛奶和面包"], ["en-US"], "zh-CN"),
            (["Hi"], ["ru"], "ru-RU"),
            (["Позвонить", "Call the bank today"], ["de-DE"], "de-DE"),
            ([], [], "en-US"),
            (["Позвонить в банк", "Купить молоко"], ["uk-UA", "en-US"], "uk-UA"),
            (["Kup mleko i chleb", "Zadzwoń do banku"], ["pl-PL", "ru-RU"], "pl-PL"),
            (["Позвонить в банк", "Купить молоко"], ["en-GB", "ru-US"], "ru-US"),
            (["Позвонить в банк", "Купить молоко"], ["en", "ru"], "ru-RU"),
        ]
        for (sample, preferred, expected) in cases {
            XCTAssertEqual(SpokenLanguage.guess(sample: sample, preferred: preferred), expected, "\(sample) \(preferred)")
        }
    }

    func testAPickedLanguageIsABareCodeForTheDevice() {
        XCTAssertNil(SpokenLanguage.picked(nil))
        XCTAssertNil(SpokenLanguage.picked(""))
        XCTAssertEqual(SpokenLanguage.picked("ru"), "ru")
        XCTAssertEqual(SpokenLanguage.picked("ru-RU"), "ru")
        XCTAssertEqual(SpokenLanguage.picked("zh-Hans-CN"), "zh")
        XCTAssertNil(SpokenLanguage.picked("auto-detect"))
        XCTAssertEqual(SpokenLanguage.withRegion("uk"), "uk-UA")
        XCTAssertEqual(SpokenLanguage.withRegion("pt-PT"), "pt-PT")
        XCTAssertEqual(SpokenLanguage.withRegion("xx"), "xx")
    }

    /// The server hears the language itself; what it gets is the latest task titles (the web's `X-Transcribe-Context`).
    func testTheSpeechModelGetsTheLatestTitlesNotALanguage() {
        let titles = (1...20).map { "Task \($0)" }
        XCTAssertEqual(SpokenLanguage.context(titles), (1...12).map { "Task \($0)" }.joined(separator: ". "))
        XCTAssertEqual(SpokenLanguage.context([]), "")
        XCTAssertEqual(SpokenLanguage.context([String(repeating: "a", count: 500)]).count, 400)
        // As encodeURIComponent writes it, so the header stays ASCII and the server's decodeURIComponent reads it back.
        XCTAssertEqual("Купить milk, 2×".addingPercentEncoding(withAllowedCharacters: .uriComponent),
                       "%D0%9A%D1%83%D0%BF%D0%B8%D1%82%D1%8C%20milk%2C%202%C3%97")
        XCTAssertEqual("a-b_c.d!e~f*g'h(i)".addingPercentEncoding(withAllowedCharacters: .uriComponent), "a-b_c.d!e~f*g'h(i)")
    }

    // MARK: When listening ends by itself

    func testARecordingWaitsWhileNoSoundComesThrough() {
        var watch = SilenceWatch(started: 0)
        for t in stride(from: 0.1, through: 59.9, by: 0.1) {
            XCTAssertNil(watch.update(level: 0, live: false, now: t).stop, "no telling a pause from a voice: wait for Done")
        }
        XCTAssertEqual(watch.update(level: 0, live: false, now: 60).stop, .limit, "a minute in any case")
    }

    func testNothingSaidEndsListeningAfterFifteenSeconds() {
        var watch = SilenceWatch(started: 0)
        XCTAssertNil(watch.update(level: 0.1, live: true, now: 14.9).stop, "0.1 is under the voice threshold")
        XCTAssertEqual(watch.update(level: 0.1, live: true, now: 15.1).stop, .silence)
    }

    func testTenSecondsOfSilenceAfterWordsEndListening() {
        var watch = SilenceWatch(started: 0)
        XCTAssertEqual(watch.update(level: 0.2, live: true, now: 1).speaking, true)
        // Once speaking, a voice only has to stay over the lower threshold.
        XCTAssertNil(watch.update(level: 0.1, live: true, now: 1.5).speaking)
        XCTAssertNil(watch.update(level: 0.05, live: true, now: 1.6).speaking, "held for a moment after the voice")
        XCTAssertEqual(watch.update(level: 0.05, live: true, now: 2.2).speaking, false)
        XCTAssertNil(watch.update(level: 0, live: true, now: 6).stop, "a pause to think never ends it")
        XCTAssertNil(watch.update(level: 0, live: true, now: 11.4).stop)
        XCTAssertEqual(watch.update(level: 0, live: true, now: 11.6).stop, .silence)
        XCTAssertTrue(watch.spoke)
    }

    func testListeningStopsAtAMinuteOrWhatTodaysTokensPayFor() {
        var watch = SilenceWatch(started: 10)
        var t = 10.0
        while t < 69 {
            t += 1
            XCTAssertNil(watch.update(level: 0.5, live: true, now: t).stop)
        }
        XCTAssertEqual(watch.update(level: 0.5, live: true, now: 70).stop, .limit)
        // Few tokens left: it ends sooner, and the limit can change while it listens.
        var short = SilenceWatch(started: 0, longest: 20)
        XCTAssertNil(short.update(level: 0.5, live: true, now: 19.9).stop)
        short.longest = 30
        XCTAssertNil(short.update(level: 0.5, live: true, now: 25).stop)
        XCTAssertEqual(short.update(level: 0.5, live: true, now: 30).stop, .limit)
    }

    /// src/lib/allowance.ts: 2,100 tokens and 30 a second; a minute at most; under five seconds nothing starts.
    func testHowLongTodaysTokensLetSomeoneSpeak() {
        XCTAssertEqual(Speaking.seconds(left: 15_000), 60)
        XCTAssertEqual(Speaking.seconds(left: 2_100 + 30 * 20), 20)
        XCTAssertEqual(Speaking.seconds(left: 2_100 + 29), 0)
        XCTAssertEqual(Speaking.seconds(left: 0), 0)
        XCTAssertEqual(Speaking.seconds(left: -500), 0)
        XCTAssertLessThan(Speaking.seconds(left: 2_100 + 30 * 4), Speaking.least)
        XCTAssertEqual(Speaking.remaining(cap: 60, elapsed: 50.2), 10)
        XCTAssertTrue(Speaking.countingDown(cap: 60, elapsed: 50.2))
        XCTAssertFalse(Speaking.countingDown(cap: 60, elapsed: 49))
        XCTAssertEqual(Speaking.remaining(cap: 60, elapsed: 60), 1, "never under one while it listens")
    }

    /// The day's tokens start over at midnight UTC.
    func testSpeakingIsBackAtMidnightUTC() {
        let now = ISO8601DateFormatter().date(from: "2026-12-16T22:30:00Z")!
        XCTAssertEqual(Speaking.resets(after: now), ISO8601DateFormatter().date(from: "2026-12-17T00:00:00Z")!)
    }

    /// VoiceScreen.tsx: the sky at the top on any screen 500 points tall, an iPhone's too.
    func testWhereSpeaksPiecesGo() {
        XCTAssertTrue(SpeakLayout.holdsSky(height: 1024))
        XCTAssertTrue(SpeakLayout.holdsSky(height: 852), "an iPhone upright has the sky")
        XCTAssertFalse(SpeakLayout.holdsSky(height: 430), "an iPhone on its side keeps the sky in the middle")
        let pad = SpeakLayout.sky(screen: 1366)
        XCTAssertEqual(pad.side, 400, "400 points at most")
        XCTAssertEqual(SpeakLayout.sky(screen: 700).side, 700 * 0.445, accuracy: 0.001, "under half the screen")
        let short = SpeakLayout.sky(screen: 540)
        XCTAssertEqual(short.side, (540 - 540 * 0.138 - 222) / 1.07, accuracy: 0.001, "room for three lines of words")
        XCTAssertEqual(SpeakLayout.sky(screen: 852, width: 320).side, 280, "20 points clear of a narrow screen's sides")
    }

    func testWhatIsWorthSending() {
        XCTAssertTrue(SilenceWatch.worthSending(reason: .stopped, seconds: 3, bytes: 900, live: true, spoke: false), "Done: a quiet voice may be there")
        XCTAssertFalse(SilenceWatch.worthSending(reason: .silence, seconds: 12, bytes: 900, live: true, spoke: false), "only silence")
        XCTAssertTrue(SilenceWatch.worthSending(reason: .silence, seconds: 9, bytes: 900, live: true, spoke: true))
        XCTAssertTrue(SilenceWatch.worthSending(reason: .limit, seconds: 270, bytes: 900, live: false, spoke: false), "no meter to go by")
        XCTAssertFalse(SilenceWatch.worthSending(reason: .stopped, seconds: 0.5, bytes: 900, live: true, spoke: true), "too short")
        XCTAssertFalse(SilenceWatch.worthSending(reason: .stopped, seconds: 3, bytes: 0, live: true, spoke: true), "nothing recorded")
    }

    // MARK: The sky

    /// Draws `seconds` of the sky at 30 frames a second into a small canvas; whether it ended still.
    @MainActor
    private func run(_ sky: SkyEngine, from start: Date, seconds: Double) -> Date {
        var now = start
        for _ in 0..<Int(seconds * 30) {
            now += 1.0 / 30
            let at = now
            _ = ImageRenderer(content: Canvas { context, size in sky.frame(at: at, size: size, in: &context) }
                .frame(width: 96, height: 96)).cgImage
        }
        return now
    }

    /// The web's engine sleeps at rest: once it has opened and nothing new comes for a while, the twinkle slows to a stop
    /// and no frame needs drawing; a voice wakes it, and it never sleeps while it listens.
    @MainActor
    func testTheSkySleepsAtRestAndWakesForAVoice() {
        let sky = SkyEngine()
        var now = Date(timeIntervalSinceReferenceDate: 0)
        var twinkled = false
        for _ in 0..<15 {
            XCTAssertFalse(sky.settled && !twinkled, "it twinkles before it sleeps")
            now = run(sky, from: now, seconds: 1)
            twinkled = twinkled || sky.twinkling
        }
        XCTAssertTrue(twinkled, "at rest the stars twinkle for a while")
        XCTAssertTrue(sky.settled, "after a while at rest with nothing new it holds still")
        sky.listen = { SkyMath.murmur(0.1) }
        sky.set(mode: .voice)
        now = run(sky, from: now, seconds: 15)
        XCTAssertFalse(sky.settled, "listening, it never sleeps")
        sky.set(mode: .off)
        _ = run(sky, from: now, seconds: 3)
        XCTAssertTrue(sky.settled, "off: gray and still")
    }

    /// With Reduce Motion nothing twinkles: at rest it is still as soon as it has opened.
    @MainActor
    func testWithReduceMotionTheSkyIsStillAtRest() {
        let sky = SkyEngine()
        sky.slow = true
        _ = run(sky, from: Date(timeIntervalSinceReferenceDate: 0), seconds: 1.5)
        XCTAssertTrue(sky.settled)
        XCTAssertFalse(sky.twinkling)
    }

    func testListeningOnTheDeviceGoesByTheWords() {
        var watch = WordsWatch(started: 0)
        XCTAssertNil(watch.stop(at: 14.9, anything: false))
        XCTAssertEqual(watch.stop(at: 15.1, anything: false), .silence)
        watch.heard(at: 3)
        XCTAssertTrue(watch.speaking(at: 3.6))
        XCTAssertFalse(watch.speaking(at: 3.8))
        XCTAssertNil(watch.stop(at: 12.9, anything: true))
        XCTAssertEqual(watch.stop(at: 13.1, anything: true), .silence)
        watch.heard(at: 50)
        XCTAssertEqual(watch.stop(at: 60, anything: true), .limit)
        XCTAssertEqual(WordsWatch(started: 0, longest: 20).stop(at: 20, anything: true), .limit)
    }

    func testListeningClock() {
        XCTAssertEqual(listeningClock(0), "0:00")
        XCTAssertEqual(listeningClock(12.9), "0:12")
        XCTAssertEqual(listeningClock(65.7), "1:05")
        XCTAssertEqual(listeningClock(270), "4:30")
    }

    // MARK: The meter

    func testSilenceMovesNothingAndAVoiceFillsTheRange() {
        var meter = LevelNormalizer()
        let quiet = meter.read(rms: 0, raw: SIMD16(repeating: 0.3), dt: 1 / 60)
        XCTAssertEqual(quiet.level, 0)
        XCTAssertEqual(quiet.bands, .zero, "the hiss of an open microphone moves nothing")
        XCTAssertFalse(meter.live)
        var loud = Heard.silence
        for _ in 0..<30 { loud = meter.read(rms: 0.2, raw: SIMD16(repeating: 0.5), dt: 1 / 60) }
        XCTAssertTrue(meter.live)
        XCTAssertGreaterThan(loud.level, 0.9)
        XCTAssertEqual(loud.bands[0], 1, accuracy: 0.001, "the loudest band so far is the top")
    }

    func testTheMeterHearsWhereASoundIs() throws {
        let rate = 48_000.0
        let analyzer = try XCTUnwrap(SpectrumAnalyzer(sampleRate: rate))
        let edges = SpectrumAnalyzer.bandEdges(sampleRate: rate)
        XCTAssertEqual(edges.count, 17)
        XCTAssertEqual(edges.first, 4)
        XCTAssertEqual(edges.last, 213)
        XCTAssertEqual(edges, edges.sorted())

        // A 1 kHz tone lands in the band that covers 1 kHz (FFT bin 42.7 at 48 kHz).
        let tone = (0..<9600).map { Float(0.5 * sin(2 * .pi * 1000 * Double($0) / rate)) }
        var last = Heard.silence
        var readings = 0
        tone.withUnsafeBufferPointer { samples in
            analyzer.feed(samples.baseAddress!, count: samples.count) { _, heard in
                last = heard
                readings += 1
            }
        }
        XCTAssertEqual(readings, 9600 / SpectrumAnalyzer.hop)
        let band = try XCTUnwrap(edges.indices.dropLast().first { edges[$0] <= 42 && 42 < edges[$0 + 1] })
        let loudest = (0..<16).max { last.bands[$0] < last.bands[$1] }
        XCTAssertEqual(loudest, band)
        XCTAssertGreaterThan(last.level, 0.5)
        XCTAssertTrue(analyzer.live)
    }

    // MARK: Drafts

    private let today = DayKey("2026-11-13")! // a Friday

    func testWhatIsFoundIsSavedTidy() {
        let found = TaskDraft.tidy([
            TaskDraft(title: "  Call   the\nbank ", notes: " Before 6 pm \n", date: today),
            TaskDraft(title: "   ", date: today),
            TaskDraft(title: String(repeating: "a", count: 600), date: today.adding(days: 1)),
        ])
        XCTAssertEqual(found.count, 2, "a draft with no title is skipped")
        XCTAssertEqual(found[0].title, "Call the bank", "a title is one line, its spaces tidied")
        XCTAssertEqual(found[0].notes, "Before 6 pm")
        XCTAssertEqual(found[1].title.count, TaskItem.titleMax)
        XCTAssertEqual(found.map(\.date), [today, today.adding(days: 1)], "in the order it was said, each on its day")
    }

    func testTheDayATaskWentToIsSaidInWords() {
        XCTAssertEqual(DraftDays.label(today, today: today), "Today")
        XCTAssertEqual(DraftDays.label(today.adding(days: 1), today: today), "Tomorrow")
        XCTAssertEqual(DraftDays.label(today.adding(days: 2), today: today), "Sun, Nov 15")
    }

    /// The words shown while the server listens: the language the tasks are written in, as the device reads them.
    func testTheWordsShowInTheLanguageTheTasksAreWrittenIn() {
        let polish = ["Zadzwonić do banku w sprawie kredytu", "Kupić mleko owsiane i chleb", "Umówić wizytę u dentysty na piątek"]
        XCTAssertEqual(SpokenLanguage.shown(sample: polish, preferred: ["en-US"], guess: "en-US"), "pl-PL",
                       "Polish tasks on an English phone: the script alone can't tell")
        XCTAssertEqual(SpokenLanguage.shown(sample: polish, preferred: ["en-GB", "pl"], guess: "en-GB"), "pl-PL")
        let english = ["Call the bank about the mortgage", "Buy oat milk and bread", "Book the dentist for Friday"]
        XCTAssertEqual(SpokenLanguage.shown(sample: english, preferred: ["en-GB", "ru-RU"], guess: "en-GB"), "en-GB",
                       "the device's own variant of the language")
        XCTAssertEqual(SpokenLanguage.shown(sample: ["Ok"], preferred: ["ru-RU"], guess: "ru-RU"), "ru-RU", "too little to go by")
        XCTAssertEqual(SpokenLanguage.shown(sample: [], preferred: ["en-US"], guess: "en-US"), "en-US")
    }

    /// A recognizer that starts its text over after a pause loses nothing that was shown.
    func testARecognizerStartingOverIsToldFromACorrection() {
        let before = "Tomorrow call the dentist about the crown"
        XCTAssertTrue(LiveWords.startedOver(before: before, now: "And"))
        XCTAssertTrue(LiveWords.startedOver(before: before, now: "And buy oat milk"))
        XCTAssertFalse(LiveWords.startedOver(before: before, now: "Tomorrow call the dentist about the crown and"), "more words")
        XCTAssertFalse(LiveWords.startedOver(before: before, now: "Tomorrow call the dentist about the crowd"), "a correction")
        XCTAssertFalse(LiveWords.startedOver(before: before, now: "Tomorrow call"), "how it began")
        XCTAssertFalse(LiveWords.startedOver(before: "Call", now: "A"), "too little was there")
    }

    func testSpokenWordsAreSplitOnAnySpace() {
        XCTAssertEqual(SpokenWords.words("  Call the\nbank,  tomorrow "), ["Call", "the", "bank,", "tomorrow"])
        XCTAssertEqual(SpokenWords.words(""), [])
    }

    // MARK: What is offered and said

    func testSpeakingIsOfferedUnlessTheServerSaysNo() {
        let features = { (voice: Bool) in Usage(today: .init(used: 0, left: 10_000, limit: 10_000), features: .init(voice: voice, transcribe: true, summary: true)) }
        XCTAssertTrue(SpeakButton.isOffered(usage: nil))
        XCTAssertTrue(SpeakButton.isOffered(usage: Usage(today: .init(used: 0, left: 1, limit: 1), features: nil)))
        XCTAssertTrue(SpeakButton.isOffered(usage: features(true)))
        XCTAssertFalse(SpeakButton.isOffered(usage: features(false)))
    }

    func testEachStepWordsItsFailures() {
        XCTAssertEqual(VoiceCopy.hearing(.busy), "Couldn’t write that down right now. Try again in a moment.")
        XCTAssertEqual(VoiceCopy.sorting(.busy), "The sorter is busy right now.")
        XCTAssertEqual(VoiceCopy.hearing(.limit), VoiceCopy.sorting(.limit))
        XCTAssertEqual(VoiceCopy.sorting(.offline), "You’re offline. What you said is kept: try again when you’re back.")
        XCTAssertEqual(VoiceCopy.stopped(.silence), "Nothing was heard. Try again a little closer to the microphone.")
        XCTAssertEqual(VoiceCopy.tasks(1), "1 task")
        XCTAssertEqual(VoiceCopy.tasks(3), "3 tasks")
        XCTAssertEqual(VoiceCopy.added(1), "1 task added")
        XCTAssertEqual(VoiceCopy.added(3), "3 tasks added")
    }
}

// MARK: - The screen's steps

/// A server for the voice screen: what it answers can be set per test.
private actor VoiceBackend: Backend {
    var drafts: [TaskDraft] = []
    var failure: AIFailure?
    private(set) var sorted: [String] = []

    func set(drafts: [TaskDraft]) { self.drafts = drafts }
    func set(failure: AIFailure?) { self.failure = failure }

    nonisolated func setToken(_ token: String?) {}
    func fetchTasks(from: DayKey, to: DayKey) async throws -> (tasks: [TaskItem], first: DayKey?) { ([], nil) }
    func createTask(_ task: TaskItem, stepId: String?) async throws {}
    func updateTask(id: String, patch: TaskPatch) async throws {}
    func deleteTask(id: String, stepBack: Bool) async throws {}
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        ("t", AppUser(name: "", email: "", image: nil))
    }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}

    func usage() async throws -> Usage {
        Usage(today: .init(used: 0, left: 10_000, limit: 10_000), features: .init(voice: true, transcribe: true, summary: true))
    }

    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) {
        sorted.append(text)
        if let failure { throw failure }
        return (drafts, 9000)
    }
}

@MainActor
final class SpeakModelTests: XCTestCase {
    private let today = DayKey("2026-11-13")!
    private var backend: VoiceBackend!
    private var closed = 0
    /// What the screen made tasks of, each time it did.
    private var added: [[TaskDraft]] = []

    override func setUp() async throws {
        backend = VoiceBackend()
        closed = 0
        added = []
    }

    /// The screen, opened for typing (so nothing listens).
    private func typingModel() -> SpeakModel {
        let model = SpeakModel()
        model.open(SpeakModel.Context(
            backend: backend, today: { [today] in today }, weekStart: { 1 }, language: nil, sample: [],
            simulated: true, onDevice: false, unauthorized: {},
            add: { [weak self] in self?.added.append($0) },
            close: { [weak self] in self?.closed += 1 }))
        model.type(true)
        return model
    }

    /// No second step: what is found is added the moment it is found, and the screen closes by itself.
    func testWhatIsFoundIsAddedAtOnceAndTheScreenCloses() async throws {
        await backend.set(drafts: [
            TaskDraft(title: " Call  the bank ", date: today),
            TaskDraft(title: "Buy oat milk", notes: "The barista one", date: today.adding(days: 1)),
        ])
        let model = typingModel()
        model.text = "Call the bank, and tomorrow buy oat milk"
        await model.sort(model.text)
        XCTAssertEqual(model.phase, .idle)
        XCTAssertEqual(added.count, 1, "added once, with nothing to approve")
        XCTAssertEqual(added.first?.map(\.title), ["Call the bank", "Buy oat milk"])
        XCTAssertEqual(added.first?.map(\.date), [today, today.adding(days: 1)])
        XCTAssertTrue(model.tasksUp, "they show as the cards they now are")
        XCTAssertEqual(model.count, 2)
        XCTAssertEqual(model.status, "2 tasks added")
        XCTAssertEqual(Set(model.fresh.values), [0, 1], "they come in one after another")
        XCTAssertEqual(model.text, "")
        XCTAssertEqual(closed, 0, "they are seen first")

        try await Task.sleep(for: SpeakModel.shown(2) + .milliseconds(400))
        XCTAssertEqual(closed, 1, "then the screen closes by itself")
        XCTAssertEqual(added.count, 1)
    }

    func testClosingSoonerKeepsWhatWasAdded() async throws {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        let model = typingModel()
        await model.sort("Call the bank")
        model.close()
        XCTAssertEqual(closed, 1)
        try await Task.sleep(for: SpeakModel.shown(1) + .milliseconds(400))
        XCTAssertEqual(closed, 1, "it doesn't close twice")
        XCTAssertEqual(added.count, 1)
    }

    func testTheMoreTasksTheLongerTheyShow() {
        XCTAssertEqual(SpeakModel.shown(1), .milliseconds(1950))
        XCTAssertEqual(SpeakModel.shown(3), .milliseconds(2450))
        XCTAssertEqual(SpeakModel.shown(20), .milliseconds(3200), "but never long")
    }

    func testNothingToSortSaysSo() async {
        let model = typingModel()
        await model.sort("I had a long day")
        XCTAssertEqual(model.problem?.message, VoiceCopy.noTasks)
        XCTAssertTrue(added.isEmpty, "nothing to add")
        XCTAssertFalse(model.tasksUp)
    }

    func testABusySorterCanBeAskedAgain() async {
        await backend.set(failure: .busy)
        let model = typingModel()
        await model.sort("Call the bank")
        XCTAssertEqual(model.problem?.message, "The sorter is busy right now.")
        XCTAssertEqual(model.problem?.again, "Call the bank")
        XCTAssertTrue(added.isEmpty)

        await backend.set(failure: .limit)
        await model.sort("Call the bank")
        XCTAssertNil(model.problem?.again, "no point asking again today")
        XCTAssertTrue(model.spent)
    }

    func testTooMuchAtOnceIsNotSent() async {
        let model = typingModel()
        await model.sort(String(repeating: "Call the bank. ", count: 500))
        XCTAssertEqual(model.problem?.message, VoiceCopy.tooMuch)
        let sent = await backend.sorted
        XCTAssertTrue(sent.isEmpty)
    }

    /// Cancel leaves at once: nothing is in hand to lose, since nothing waits to be approved.
    func testCancelLeavesAndDropsWhatWasOnItsWay() async {
        let model = typingModel()
        model.close()
        XCTAssertEqual(closed, 1)
        XCTAssertTrue(added.isEmpty)
    }
}
