import QuartzCore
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

    func testOnlyAPickedLanguageGoesToTheServer() {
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

    // MARK: When listening ends by itself

    func testARecordingWaitsWhileNoSoundComesThrough() {
        var watch = SilenceWatch(started: 0)
        for t in stride(from: 0.1, through: 59.9, by: 0.1) {
            XCTAssertNil(watch.update(level: 0, live: false, now: t).stop, "no telling a pause from a voice: wait for Done")
        }
        XCTAssertEqual(watch.update(level: 0, live: false, now: 60.1).stop, .limit)
    }

    func testNothingSaidEndsListeningAfterFifteenSeconds() {
        var watch = SilenceWatch(started: 0)
        XCTAssertNil(watch.update(level: 0.1, live: true, now: 14.9).stop, "0.1 is under the voice threshold")
        XCTAssertEqual(watch.update(level: 0.1, live: true, now: 15.1).stop, .silence)
    }

    func testAPauseAfterWordsEndsListeningAfterTenSeconds() {
        var watch = SilenceWatch(started: 0)
        XCTAssertEqual(watch.update(level: 0.2, live: true, now: 1).speaking, true)
        // Once speaking, a voice only has to stay over the lower threshold.
        XCTAssertNil(watch.update(level: 0.1, live: true, now: 1.5).speaking)
        XCTAssertNil(watch.update(level: 0.05, live: true, now: 1.6).speaking, "held for a moment after the voice")
        XCTAssertEqual(watch.update(level: 0.05, live: true, now: 2.2).speaking, false)
        XCTAssertNil(watch.update(level: 0, live: true, now: 8).stop, "a pause to think goes on listening")
        XCTAssertNil(watch.update(level: 0, live: true, now: 11.4).stop)
        XCTAssertEqual(watch.update(level: 0, live: true, now: 11.6).stop, .silence)
        XCTAssertTrue(watch.spoke)
    }

    func testListeningStopsAtAMinute() {
        var watch = SilenceWatch(started: 10)
        var t = 10.0
        while t < 69 {
            t += 1
            XCTAssertNil(watch.update(level: 0.5, live: true, now: t).stop)
        }
        XCTAssertEqual(watch.update(level: 0.5, live: true, now: 70.1).stop, .limit)
    }

    func testListeningEndsSoonerWhenFewTokensAreLeft() {
        var watch = SilenceWatch(started: 0, longest: 12)
        XCTAssertNil(watch.update(level: 0.5, live: true, now: 11.9).stop)
        XCTAssertEqual(watch.update(level: 0.5, live: true, now: 12).stop, .limit)

        // Today's tokens heard again while listening: the end moves.
        var later = SilenceWatch(started: 0)
        XCTAssertNil(later.update(level: 0.5, live: true, now: 20).stop)
        later.longest = 20
        XCTAssertEqual(later.update(level: 0.5, live: true, now: 20.1).stop, .limit)
    }

    func testWhatIsWorthSending() {
        XCTAssertTrue(SilenceWatch.worthSending(reason: .stopped, seconds: 3, bytes: 900, live: true, spoke: false), "Done: a quiet voice may be there")
        XCTAssertFalse(SilenceWatch.worthSending(reason: .silence, seconds: 12, bytes: 900, live: true, spoke: false), "only silence")
        XCTAssertTrue(SilenceWatch.worthSending(reason: .silence, seconds: 9, bytes: 900, live: true, spoke: true))
        XCTAssertTrue(SilenceWatch.worthSending(reason: .limit, seconds: 60, bytes: 900, live: false, spoke: false), "no meter to go by")
        XCTAssertFalse(SilenceWatch.worthSending(reason: .stopped, seconds: 0.5, bytes: 900, live: true, spoke: true), "too short")
        XCTAssertFalse(SilenceWatch.worthSending(reason: .stopped, seconds: 3, bytes: 0, live: true, spoke: true), "nothing recorded")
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
        watch.heard(at: 55)
        XCTAssertNil(watch.stop(at: 59.9, anything: true))
        XCTAssertEqual(watch.stop(at: 60.1, anything: true), .limit)

        var low = WordsWatch(started: 0, longest: 12)
        low.heard(at: 11)
        XCTAssertEqual(low.stop(at: 12, anything: true), .limit)
    }

    // MARK: What today's tokens allow

    func testHowLongSomeoneCanSpeakOnWhatIsLeft() {
        XCTAssertEqual(Speaking.seconds(left: 15_000), 60)
        XCTAssertEqual(Speaking.seconds(left: 3_900), 60)
        XCTAssertEqual(Speaking.seconds(left: 3_899), 59)
        XCTAssertEqual(Speaking.seconds(left: 2_460), 12)
        XCTAssertEqual(Speaking.seconds(left: 2_250), 5)
        XCTAssertEqual(Speaking.seconds(left: 2_249), 4, "under the least worth starting")
        XCTAssertLessThan(Speaking.seconds(left: 2_249), Speaking.least)
        XCTAssertEqual(Speaking.seconds(left: 1_000), 0)
        XCTAssertEqual(Speaking.seconds(left: 0), 0)
    }

    func testTodaysTokensStartOverAtMidnightUTC() {
        let iso = ISO8601DateFormatter()
        func at(_ s: String) -> Date { iso.date(from: s)! }
        XCTAssertEqual(Speaking.resets(after: at("2026-12-10T15:30:00Z")), at("2026-12-11T00:00:00Z"))
        XCTAssertEqual(Speaking.resets(after: at("2026-12-10T23:59:59Z")), at("2026-12-11T00:00:00Z"))
        XCTAssertEqual(Speaking.resets(after: at("2026-12-11T00:00:00Z")), at("2026-12-12T00:00:00Z"))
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

    func testDraftsAreEditedInPlace() throws {
        var list = DraftList()
        list.append([
            TaskDraft(title: "Call the dentist", notes: "About the crown", date: today.adding(days: 1)),
            TaskDraft(title: "Buy oat milk", date: today.adding(days: 1)),
            TaskDraft(title: "Book the flights", notes: "Window seat", date: today),
        ])
        let ids = list.items.map(\.id)
        XCTAssertEqual(list.count, 3)

        list.setTitle(ids[0], "Call the\ndentist  again")
        XCTAssertEqual(list.items[0].title, "Call the dentist  again", "a title is one line")
        list.setTitle(ids[1], String(repeating: "a", count: 600))
        XCTAssertEqual(list.items[1].title.count, TaskItem.titleMax)
        list.setNotes(ids[2], "Window seat\nNo red-eye")
        XCTAssertEqual(list.items[2].notes, "Window seat\nNo red-eye")
        list.move(ids[2], to: today.adding(days: 3))
        XCTAssertEqual(list.items[2].date, today.adding(days: 3))

        list.leaveOut(ids[1])
        XCTAssertEqual(list.items.map(\.id), [ids[0], ids[2]])

        // Speaking more adds to the ones already there.
        list.append([TaskDraft(title: "Water the plants", date: today)])
        XCTAssertEqual(list.items.count, 3)
        XCTAssertEqual(list.items.last?.title, "Water the plants")
    }

    func testAddSavesTidyTitlesAndSkipsClearedOnes() {
        var list = DraftList()
        list.append([
            TaskDraft(title: "  Call   the bank ", notes: " Before 6 pm \n", date: today),
            TaskDraft(title: "Clear me", date: today),
        ])
        list.setTitle(list.items[1].id, "   ")
        XCTAssertEqual(list.count, 1)
        let ready = list.ready
        XCTAssertEqual(ready.map(\.title), ["Call the bank"])
        XCTAssertEqual(ready.map(\.notes), ["Before 6 pm"])
        XCTAssertEqual(ready.map(\.date), [today])
    }

    func testTheDayMenuOffersTheWeekAheadAndNextWeek() {
        let saved = DayKey.weekStart
        defer { DayKey.weekStart = saved }

        DayKey.weekStart = 1
        XCTAssertEqual(DraftDays.choices(for: today.adding(days: 1), today: today).map(\.label), [
            "Today", "Tomorrow", "Sun, Nov 15", "Mon, Nov 16 · next week", "Tue, Nov 17", "Wed, Nov 18", "Thu, Nov 19",
        ])
        // A day further out is offered too, in its place.
        XCTAssertEqual(DraftDays.choices(for: DayKey("2026-12-03")!, today: today).map(\.label).last, "Thu, Dec 3")

        DayKey.weekStart = 0
        XCTAssertEqual(DraftDays.choices(for: today, today: today).map(\.label)[2], "Sun, Nov 15 · next week")

        // On a Monday, next week's Monday is past the week ahead: it comes last.
        DayKey.weekStart = 1
        let monday = DayKey("2026-11-16")!
        XCTAssertEqual(DraftDays.choices(for: monday, today: monday).map(\.label).last, "Mon, Nov 23 · next week")
        XCTAssertEqual(DraftDays.label(today.adding(days: 2), today: today), "Sun, Nov 15")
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
    }
}

// MARK: - The screen's steps

/// A server for the voice screen: what it answers can be set per test, and how long it takes (it answers even when the
/// screen has stopped waiting, as a server would).
private actor VoiceBackend: Backend {
    var drafts: [TaskDraft] = []
    var failure: AIFailure?
    var left = 10_000
    var heard = "Tomorrow call the bank"
    var delay = Duration.zero
    private(set) var sorted: [String] = []

    func set(drafts: [TaskDraft]) { self.drafts = drafts }
    func set(failure: AIFailure?) { self.failure = failure }
    func set(left: Int) { self.left = left }
    func set(delay: Duration) { self.delay = delay }

    nonisolated func setToken(_ token: String?) {}
    func fetchTasks(from: DayKey, to: DayKey) async throws -> [TaskItem] { [] }
    func createTask(_ task: TaskItem) async throws {}
    func updateTask(id: String, patch: TaskPatch) async throws {}
    func deleteTask(id: String) async throws {}
    func signIn(provider: SignInProvider, idToken: String, nonce: String?, name: String?) async throws -> (token: String, user: AppUser) {
        ("t", AppUser(name: "", email: "", image: nil))
    }
    func deleteAccount(appleAuthorizationCode: String?) async throws {}

    func usage() async throws -> Usage {
        Usage(today: .init(used: 10_000 - left, left: left, limit: 10_000), features: .init(voice: true, transcribe: true, summary: true))
    }

    func transcribe(audio: Data, mimeType: String, seconds: Double, language: String?) async throws -> (text: String, left: Int) {
        await wait()
        return (heard, 9500)
    }

    func parseTasks(text: String, today: DayKey, weekStart: Int) async throws -> (tasks: [TaskDraft], left: Int) {
        sorted.append(text)
        let answer = drafts
        await wait()
        if let failure { throw failure }
        return (answer, 9000)
    }

    /// The time it takes: a request that was dropped meanwhile still gets its answer (the sleep ends early when the
    /// request is cancelled, and the answer comes back regardless).
    private func wait() async {
        if delay > .zero { try? await Task.sleep(for: delay) }
    }
}

@MainActor
final class SpeakModelTests: XCTestCase {
    private let today = DayKey("2026-11-13")!
    private var backend: VoiceBackend!
    private var closed = 0

    override func setUp() async throws {
        backend = VoiceBackend()
        closed = 0
    }

    /// The screen, opened for typing (so nothing listens).
    private func typingModel() -> SpeakModel {
        let model = SpeakModel()
        model.open(SpeakModel.Context(
            backend: backend, today: { [today] in today }, weekStart: { 1 }, language: nil, sample: [],
            simulated: true, onDevice: false, unauthorized: {}, close: { [weak self] in self?.closed += 1 }))
        model.type(true)
        return model
    }

    func testTypedWordsComeBackAsTasksAndJoinTheOnesThere() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        let model = typingModel()
        model.text = "Tomorrow call the bank"
        await model.sort(model.text)
        XCTAssertEqual(model.phase, .idle)
        XCTAssertTrue(model.review, "the window is up from the moment sorting starts")
        XCTAssertEqual(model.count, 1)
        XCTAssertEqual(model.text, "", "the box is emptied for more")

        await backend.set(drafts: [TaskDraft(title: "Buy oat milk", date: today.adding(days: 1))])
        model.more()
        XCTAssertFalse(model.review)
        await model.sort("And buy oat milk tomorrow")
        XCTAssertEqual(model.drafts.items.map(\.title), ["Call the bank", "Buy oat milk"])
        XCTAssertEqual(model.add()?.map(\.title), ["Call the bank", "Buy oat milk"])
    }

    func testNothingToSortSaysSo() async {
        let model = typingModel()
        await model.sort("I had a long day")
        XCTAssertEqual(model.problem?.message, VoiceCopy.noTasks)
        XCTAssertNil(model.add(), "nothing to add")
    }

    func testABusySorterCanBeAskedAgain() async {
        await backend.set(failure: .busy)
        let model = typingModel()
        await model.sort("Call the bank")
        XCTAssertEqual(model.problem?.message, "The sorter is busy right now.")
        XCTAssertEqual(model.problem?.again, "Call the bank")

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

    func testLeavingWithTasksInHandAsksFirst() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        let model = typingModel()
        await model.sort("Call the bank")
        model.discard()
        XCTAssertTrue(model.confirming)
        XCTAssertEqual(closed, 0)
        model.discard()
        XCTAssertEqual(closed, 1)
    }

    func testLeavingTheStageShowsTheTasksFirst() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        let model = typingModel()
        model.leave()
        XCTAssertEqual(closed, 1, "nothing in hand: the screen closes")

        let other = typingModel()
        await other.sort("Call the bank")
        other.review = false
        other.leave()
        XCTAssertTrue(other.review, "the tasks are shown instead of lost")
        XCTAssertEqual(closed, 1)
    }

    func testWithTodaysTokensUsedUpTheMicrophoneStaysShut() async {
        await backend.set(left: 1_000)
        AIOffer.shared.reset()
        await AIOffer.shared.refresh(backend)
        defer { AIOffer.shared.reset() }

        let model = SpeakModel()
        model.open(SpeakModel.Context(
            backend: backend, today: { [today] in today }, weekStart: { 1 }, language: nil, sample: [],
            simulated: true, onDevice: false, unauthorized: {}, close: {}))
        XCTAssertTrue(model.out)
        XCTAssertTrue(model.resting, "the sphere rests and the screen says when speaking is back")
        XCTAssertEqual(model.phase, .idle, "nothing listens")
        XCTAssertEqual(model.status, VoiceCopy.usedUp)
        model.end()
    }

    /// Waits (a little) until `condition` holds.
    private func until(_ condition: () -> Bool) async {
        let end = CACurrentMediaTime() + 3
        while !condition(), CACurrentMediaTime() < end { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func testCancelDropsWhatIsOnItsWay() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        let model = typingModel()
        await model.sort("Call the bank")
        XCTAssertEqual(model.count, 1)

        // Cancel while sorting: back to the tasks in hand, and the answer, when it comes, changes nothing
        await backend.set(drafts: [TaskDraft(title: "Buy oat milk", date: today)])
        await backend.set(delay: .milliseconds(300))
        model.more()
        let sorting = Task { await model.sort("Buy oat milk") }
        await until { model.busy }
        XCTAssertTrue(model.busy)
        model.back()
        XCTAssertFalse(model.busy, "the request is dropped")
        XCTAssertTrue(model.review, "back to the tasks in hand")
        await sorting.value
        XCTAssertEqual(model.drafts.items.map(\.title), ["Call the bank"], "its answer changes nothing")
        XCTAssertNil(model.problem)
        XCTAssertEqual(closed, 0)

        // with nothing in hand, Cancel closes the screen
        let other = typingModel()
        let job = Task { await other.sort("Buy oat milk") }
        await until { other.busy }
        other.back()
        XCTAssertEqual(closed, 1)
        await job.value
        XCTAssertEqual(other.count, 0)
    }

    func testLeavingAsksEvenWhileMoreIsSorted() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        let model = typingModel()
        await model.sort("Call the bank")

        await backend.set(drafts: [TaskDraft(title: "Buy oat milk", date: today)])
        await backend.set(delay: .milliseconds(200))
        let sorting = Task { await model.sort("Buy oat milk") }
        await until { model.busy }
        model.discard()
        XCTAssertTrue(model.confirming, "with tasks in hand it asks first, even while sorting")
        await sorting.value
        XCTAssertEqual(model.count, 2)
        XCTAssertTrue(model.confirming, "the answer doesn't take the question away")

        model.back()
        XCTAssertFalse(model.confirming, "one step back: the question goes")
        model.back()
        XCTAssertTrue(model.confirming, "at the tasks, Cancel asks before leaving")
        model.discard()
        XCTAssertEqual(closed, 1)
    }

    func testWhatItIsDoingIsSaidInTheSameWordsEverywhere() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today)])
        await backend.set(delay: .milliseconds(200))
        let model = typingModel()
        let sorting = Task { await model.sort("Call the bank") }
        await until { model.busy }
        XCTAssertEqual(model.doing, "Sorting into tasks…")
        XCTAssertEqual(model.status, model.doing, "VoiceOver hears what the screen says")
        XCTAssertEqual(model.caption, model.doing)
        model.sky = true
        XCTAssertEqual(model.status, "Finding tasks…", "under the sky it finds the tasks")
        await sorting.value
        XCTAssertEqual(model.status, "1 task ready to add")
    }

    func testUnderTheSkyTheWordsStayAndTheTasksComeNew() async {
        await backend.set(drafts: [TaskDraft(title: "Call the bank", date: today.adding(days: 1))])
        let model = typingModel()
        model.sky = true
        model.type(false)
        XCTAssertEqual(model.phase, .listening)
        XCTAssertEqual(model.skyMode, .voice)
        XCTAssertEqual(model.hint, "Say what you’re going to do, and when.")

        let began = CACurrentMediaTime()
        let hearing = Task { await model.hear(Recording(data: Data(count: 2048), seconds: 3)) }
        await until { model.busy }
        XCTAssertEqual(model.skyMode, .think, "the sky thinks while the tasks are found")
        XCTAssertFalse(model.review, "no window: the tasks come under the sky")
        await hearing.value
        XCTAssertGreaterThan(CACurrentMediaTime() - began, SpeakModel.thinking - 0.1, "it thinks for a moment first")
        XCTAssertEqual(model.said, "Tomorrow call the bank", "the words stay where they were said, to become the tasks")
        XCTAssertTrue(model.review)
        XCTAssertTrue(model.lifted)
        XCTAssertEqual(model.skyMode, .found, "the stars flare as the tasks come")
        XCTAssertEqual(model.fresh, Set(model.drafts.items.map(\.id)))

        // a moment later they're no longer new: they never land again, and the sky rests
        await until { model.fresh.isEmpty }
        XCTAssertTrue(model.fresh.isEmpty)
        XCTAssertEqual(model.skyMode, .rest)
        model.review = false
        model.review = true
        XCTAssertEqual(model.skyMode, .rest, "Review brings the tasks back without a new flare")
        model.end()
    }

    func testFewTokensLeftShortenListening() async {
        await backend.set(left: 2_460)
        AIOffer.shared.reset()
        await AIOffer.shared.refresh(backend)
        defer { AIOffer.shared.reset() }

        let model = SpeakModel()
        model.open(SpeakModel.Context(
            backend: backend, today: { [today] in today }, weekStart: { 1 }, language: nil, sample: [],
            simulated: true, onDevice: false, unauthorized: {}, close: {}))
        XCTAssertFalse(model.out)
        XCTAssertEqual(model.phase, .listening)
        XCTAssertEqual(model.cap, 12)
        XCTAssertTrue(model.hint.contains("up to 12 seconds"))
        XCTAssertEqual(model.note, "Few AI tokens left today: up to 12 seconds this time.", "under the sky, too")
        model.end()
    }
}
