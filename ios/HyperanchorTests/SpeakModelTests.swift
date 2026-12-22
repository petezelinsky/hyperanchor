import XCTest
@testable import Hyperanchor

/// Speak, as the app holds it (`SpeakModel`; the web's useSpeak.ts): what is said goes into the list while the person
/// talks, behind a screen that stands still; after Done the list comes on with all of it at its top, in the order it was
/// said; what takes longer comes by itself; one Undo takes back everything, and Cancel adds nothing.
@MainActor
final class SpeakModelTests: XCTestCase {
    private let today = DayKey("2026-12-21")!
    private var tomorrow: DayKey { today.adding(days: 1) }
    private var server: TalkServer!
    private var store: TaskStore!
    private var router: Router!
    private var toaster: Toaster!
    private var speak: SpeakModel!

    override func setUp() async throws {
        make()
    }

    override func tearDown() async throws {
        speak.stop()
    }

    /// (Waiting for the last tasks ends by itself only in the tests about that.)
    private func make(tab: Router.Tab = .day, _ change: (inout SpeakModel.Pace) -> Void = { _ in }) {
        speak?.stop()
        let backend = DemoBackend(today: today, seed: false, latency: .zero)
        server = TalkServer(today: today)
        store = TaskStore(backend: backend, cache: nil)
        router = Router(today: today, tab: tab)
        toaster = Toaster()
        var pace = SpeakModel.Pace()
        pace.talk.againAfter = [.milliseconds(10)]
        pace.least = .milliseconds(20)
        pace.leastTyped = .milliseconds(20)
        pace.most = .seconds(30)
        pace.mostEmpty = .seconds(30)
        pace.sortingAfter = .milliseconds(20)
        pace.leastSorting = .milliseconds(30)
        pace.leastNote = .milliseconds(30)
        pace.landing = .milliseconds(20)
        pace.leaving = .milliseconds(20)
        pace.reduced = .milliseconds(20)
        change(&pace)
        speak = SpeakModel(backend: backend, store: store, router: router, toaster: toaster, clock: TodayClock(fixed: today),
                           prefs: Preferences(defaults: UserDefaults(suiteName: "SpeakModelTests")!), simulated: true, pace: pace) { [server] ask, audio in
            try await server!.send(ask, audio)
        }
    }

    /// Waits until something is so (or gives up after a few seconds).
    private func until(_ what: String = "", line: UInt = #line, _ isSo: () -> Bool) async {
        for _ in 0..<1000 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(isSo(), "waited in vain \(what)", line: line)
    }

    private var calls: [TalkServer.Call] { server.calls }
    private var titles: [String] { store.openInOrder(on: today).map(\.title) }
    private var leading: [String]? { speak.spoken?.ids.compactMap { store.task($0)?.title } }

    /// Speak opens, and these words are its first phrase, or all there is (`last`).
    private func say(_ words: String, last: Bool = false) -> Said {
        speak.open()
        let it = speak.start()
        it.talk.say(words, last: last)
        return it
    }

    /// Done, with nothing more to come from the microphone.
    private func done(_ it: Said) {
        speak.done()
        speak.finish(it)
    }

    /// A whole talk that comes to these tasks, and its screen gone.
    private func talk(_ tasks: [(title: String, day: DayKey)], line: UInt = #line) async {
        let n = calls.count
        done(say(tasks.map(\.title).joined(separator: ", "), last: true))
        await until(line: line) { calls.count == n + 1 }
        for task in tasks { calls[n].add(task.title, task.day) }
        calls[n].done()
        await until(line: line) { speak.stage == .off }
    }

    // MARK: While the person talks

    func testWhatIsSaidGoesIntoTheListBehindTheScreen() async {
        let it = say("call mom, buy bread")
        XCTAssertEqual(speak.stage, .sky)
        XCTAssertTrue(router.showSpeak)
        XCTAssertTrue(speak.covers)
        await until { calls.count == 1 }
        XCTAssertEqual(speak.screen?.line, "")
        calls[0].add("Call mom")
        await until { titles == ["Call mom"] }
        XCTAssertEqual(speak.screen?.line, "1 task in your list")
        calls[0].add("Buy bread")
        calls[0].done()
        await until { speak.count == 2 }
        XCTAssertEqual(titles, ["Call mom", "Buy bread"])
        XCTAssertEqual(speak.screen?.line, "2 tasks in your list")
        XCTAssertEqual(speak.stage, .sky, "the screen stands still")
        XCTAssertNil(speak.spoken, "the list is theirs until Done")
        // Taken back by the talk itself.
        it.talk.say("not the bread")
        await until { calls.count == 2 }
        calls[1].remove(2)
        calls[1].done()
        await until { speak.count == 1 }
        XCTAssertEqual(titles, ["Call mom"])
    }

    func testTasksSaidWithoutADayAreForTheDayOnScreenUnlessItIsGone() async {
        router.selected = tomorrow
        _ = say("call mom")
        await until { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.day, tomorrow)
        XCTAssertEqual(calls[0].ask.today, today)
        make()
        router.selected = today.adding(days: -1)
        _ = say("call mom")
        await until { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.day, today)
        make(tab: .week)
        router.selected = tomorrow
        _ = say("call mom")
        await until { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.day, today, "today, from a page that is no day")
    }

    // MARK: From Done to the list

    func testAfterDoneTheListComesOnWithAllOfItAtItsTop() async {
        store.create(title: "Water the plants", date: today)
        let it = say("tomorrow call mom, buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom", tomorrow)
        calls[0].add("Buy bread")
        calls[0].done()
        await until { speak.count == 2 }
        it.talk.say("and milk", last: true)
        speak.done()
        XCTAssertEqual(speak.stage, .settling)
        XCTAssertTrue(router.showSpeak, "the screen has the window until all of it is there")
        XCTAssertEqual(leading, ["Call mom", "Buy bread"])
        speak.finish(it)
        await until { calls.count == 2 }
        XCTAssertTrue(calls[1].ask.last)
        await until("for the screen to say so") { speak.sorting }
        calls[1].add("Buy milk")
        calls[1].done()
        await until { speak.stage != .settling }
        XCTAssertFalse(router.showSpeak, "the list is theirs again")
        XCTAssertFalse(speak.sorting)
        XCTAssertEqual(leading, ["Call mom", "Buy bread", "Buy milk"], "in the order it was said, whatever its day")
        XCTAssertEqual(titles, ["Buy bread", "Buy milk", "Water the plants"])
        await until { speak.stage == .off }
        XCTAssertNil(speak.screen)
        XCTAssertFalse(speak.busy)
        XCTAssertEqual(speak.spoken?.ids.count, 3, "it stays there for as long as they look at it")
        XCTAssertEqual(toaster.current?.message, "Added 3 tasks")
        XCTAssertEqual(toaster.current?.actionLabel, "Undo")
    }

    func testTheMessageNamesTheDayWhenThereIsJustOne() async {
        await talk([("Call mom", tomorrow)])
        XCTAssertEqual(toaster.current?.message, "Added 1 task for tomorrow")
    }

    func testWhatTakesTooLongComesByItself() async {
        make { $0.most = .milliseconds(60) }
        let it = say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.count == 1 }
        it.talk.say("and buy bread", last: true)
        done(it)
        await until { speak.stage == .off }
        XCTAssertEqual(toaster.current?.message, "Sorting the rest…")
        XCTAssertNil(toaster.current?.actionLabel)
        XCTAssertTrue(speak.busy)
        XCTAssertTrue(speak.unfinished)
        await until { calls.count == 2 }
        calls[1].add("Buy bread")
        await until { leading == ["Call mom", "Buy bread"] }
        let bread = speak.spoken!.ids[1]
        XCTAssertEqual(speak.arrivals.tasks[bread]?.way, .comes, "it comes into focus in its place")
        calls[1].done()
        await until { toaster.current?.message == "Added 2 tasks for today" }
        XCTAssertFalse(speak.unfinished)
        XCTAssertEqual(store.undoLast(), "2 tasks removed")
    }

    func testWithNothingThereYetItIsWaitedForLonger() async {
        make {
            $0.most = .milliseconds(10)
            $0.mostEmpty = .seconds(1)
        }
        done(say("call mom", last: true))
        await until { calls.count == 1 }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(speak.stage, .settling)
        await until { speak.stage == .off }
        XCTAssertEqual(toaster.current?.message, "Sorting what you said…")
        calls[0].add("Call mom")
        calls[0].done()
        await until { toaster.current?.message == "Added 1 task for today" }
        XCTAssertEqual(leading, ["Call mom"])
    }

    func testEnoughWaitingGoesOnToTheList() async {
        let it = say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.count == 1 }
        it.talk.say("and buy bread", last: true)
        done(it)
        speak.hurry()
        await until { speak.stage == .off }
        XCTAssertEqual(toaster.current?.message, "Sorting the rest…")
    }

    func testFromAnotherPageTheDayComesOnAndBackWhenNothingCameOfIt() async {
        make(tab: .week)
        router.selected = tomorrow
        let it = say("well", last: true)
        XCTAssertEqual(router.tab, .week, "not before there is something to show")
        done(it)
        XCTAssertEqual(router.tab, .day)
        XCTAssertEqual(router.selected, today)
        await until { calls.count == 1 }
        calls[0].text("well")
        calls[0].done()
        await until { speak.stage == .sky }
        XCTAssertEqual(speak.nothing, .noTasks)
        XCTAssertEqual(speak.screen?.message, "No tasks in that. Say what you need to do, and when.")
        XCTAssertEqual(router.tab, .week)
        XCTAssertEqual(router.selected, tomorrow)
        XCTAssertNil(speak.spoken)
        XCTAssertNil(toaster.current, "the screen says it itself")
        // Speak again: a talk of its own.
        XCTAssertFalse(speak.start() === it)
        XCTAssertNil(speak.nothing)
    }

    func testFromFocusBackToFocus() async {
        store.create(title: "Water the plants", date: today)
        router.focus = true
        done(say("call mom", last: true))
        XCTAssertTrue(speak.inFocus)
        XCTAssertNil(speak.spoken, "there is no list to show it in")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.stage == .off }
        XCTAssertTrue(router.focus, "the timer runs on")
        XCTAssertNil(speak.spoken)
        XCTAssertEqual(titles, ["Water the plants", "Call mom"], "it waits at the end of its day")
        XCTAssertEqual(toaster.current?.message, "Added 1 task for today")
    }

    // MARK: Cancel, and taking it back

    func testCancelAddsNothing() async {
        store.create(title: "Water the plants", date: today)
        let it = say("tomorrow call mom, buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom", tomorrow)
        calls[0].add("Buy bread")
        calls[0].done()
        await until { speak.count == 2 }
        it.talk.say("and milk")
        await until { calls.count == 2 }
        speak.cancel()
        XCTAssertEqual(speak.stage, .leaving)
        XCTAssertFalse(router.showSpeak)
        XCTAssertEqual(titles, ["Water the plants"])
        XCTAssertTrue(store.openInOrder(on: tomorrow).isEmpty)
        await until { speak.stage == .off }
        XCTAssertEqual(toaster.current?.message, "Canceled. Nothing was added.")
        XCTAssertEqual(toaster.current?.actionLabel, "Add 2 tasks")
        // (what was on its way doesn't come after it)
        calls[1].add("Buy milk")
        calls[1].done()
        toaster.runAction()
        XCTAssertEqual(leading, ["Call mom", "Buy bread"])
        XCTAssertEqual(titles, ["Buy bread", "Water the plants"])
        XCTAssertEqual(toaster.current?.message, "Added 2 tasks")
        toaster.runAction()
        XCTAssertEqual(titles, ["Water the plants"])
        XCTAssertNil(speak.spoken)
    }

    func testCanceledBeforeAnythingWasThereItJustGoes() async {
        speak.open()
        speak.cancel()
        await until { speak.stage == .off }
        XCTAssertNil(toaster.current)
        XCTAssertNil(speak.screen)
    }

    func testOneUndoTakesBackEverythingWithWhatIsStillOnItsWay() async {
        make { $0.most = .milliseconds(20) }
        let it = say("call mom, buy bread")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Buy bread")
        calls[0].done()
        await until { speak.count == 2 }
        it.talk.say("and milk", last: true)
        done(it)
        await until { speak.stage == .off && calls.count == 2 }
        XCTAssertEqual(store.undoLast(), "2 tasks removed")
        XCTAssertTrue(titles.isEmpty)
        XCTAssertNil(speak.spoken)
        XCTAssertNil(toaster.current, "nothing more is being sorted")
        calls[1].add("Buy milk")
        calls[1].done()
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(titles.isEmpty, "what was on its way doesn't come after it")
        XCTAssertNil(toaster.current)
        XCTAssertFalse(speak.busy)
    }

    // MARK: What the person does with it

    func testACorrectionChangesTheTaskAndAChangeByHandWinsOverIt() async {
        let it = say("call mom and the dentist")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].add("Call the dentist")
        calls[0].done()
        await until { speak.count == 2 }
        let (mom, dentist) = (store.openInOrder(on: today)[0].id, store.openInOrder(on: today)[1].id)
        it.talk.say("no, both tomorrow")
        await until { calls.count == 2 }
        store.edit(mom, TaskPatch(title: "Call Mom at noon"))
        calls[1].change(1, "Call mom", tomorrow)
        calls[1].change(2, "Call the dentist", tomorrow)
        calls[1].done()
        await until { store.task(dentist)?.date == tomorrow }
        XCTAssertEqual(store.task(mom)?.title, "Call Mom at noon")
        XCTAssertEqual(store.task(mom)?.date, today)
        // The next request knows of the change.
        it.talk.say("forget mom")
        await until { calls.count == 3 }
        XCTAssertEqual(calls[2].ask.list.map(\.title), ["Call Mom at noon", "Call the dentist"])
        // Its words are being changed by hand right now: they are left alone.
        speak.editing = dentist
        calls[2].change(2, "Call the vet", tomorrow)
        calls[2].remove(1)
        calls[2].done()
        await until { store.task(mom) == nil }
        XCTAssertEqual(store.task(dentist)?.title, "Call the dentist")
        XCTAssertEqual(speak.count, 1)
    }

    func testATaskMovedByHandGoesWhereItIsPut() async {
        store.create(title: "Water the plants", date: today)
        await talk([("Call mom", tomorrow), ("Buy bread", today)])
        let (mom, bread, plants) = (speak.spoken!.ids[0], speak.spoken!.ids[1], store.openInOrder(on: today)[1].id)
        XCTAssertTrue(speak.put(store.task(mom)!))
        // Put before another one said, it stands among them; under them all, in its own day.
        speak.moved(plants, before: bread)
        XCTAssertEqual(speak.spoken?.ids, [mom, plants, bread])
        speak.moved(mom, before: nil)
        XCTAssertEqual(speak.spoken?.ids, [plants, bread, mom])
        // Sent to another day by hand, it is there already.
        store.edit(mom, TaskPatch(date: tomorrow.adding(days: 3)))
        XCTAssertFalse(speak.put(store.task(mom)!))
    }

    func testWhatWasSaidStandsWhereItBelongsOnceTheyGoOn() async {
        await talk([("Call mom", tomorrow)])
        speak.pageChanged()
        XCTAssertEqual(leading, ["Call mom"], "still the page it was said into")
        router.selected = tomorrow
        speak.pageChanged()
        XCTAssertNil(speak.spoken)
        router.selected = today
        await talk([("Buy bread", tomorrow)])
        XCTAssertEqual(leading, ["Buy bread"], "of the last talk only")
        router.tab = .goals
        speak.pageChanged()
        XCTAssertNil(speak.spoken)
    }

    func testAfterAWhileAwayWhatWasSaidStandsWhereItBelongs() async {
        await talk([("Call mom", tomorrow)])
        XCTAssertFalse(speak.movedToBackground())
        speak.becameActive()
        XCTAssertEqual(leading, ["Call mom"], "just a glance at something else")
        make { $0.away = .milliseconds(10) }
        await talk([("Call mom", tomorrow)])
        _ = speak.movedToBackground()
        try? await Task.sleep(for: .milliseconds(30))
        speak.becameActive()
        XCTAssertNil(speak.spoken)
    }

    // MARK: What stands in the way

    func testWhatCantGetThroughIsKeptAndSaidByTheScreenThenByTheList() async {
        make { $0.most = .milliseconds(20) }
        let it = say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.count == 1 }
        it.talk.say("and buy bread")
        await until { calls.count == 2 }
        calls[1].refuse(.busy)
        await until { calls.count == 3 }
        calls[2].refuse(.busy)
        await until { speak.trouble == .busy }
        XCTAssertEqual(speak.screen?.line, "The sorter is busy right now.")
        XCTAssertNil(toaster.current, "the screen says it itself")
        done(it)
        await until { calls.count == 4 }
        calls[3].refuse(.busy)
        await until { calls.count == 5 }
        calls[4].refuse(.busy)
        await until { toaster.current?.actionLabel == "Try again" }
        XCTAssertEqual(toaster.current?.message, "The sorter is busy right now.")
        XCTAssertEqual(leading, ["Call mom"])
        toaster.runAction()
        await until { calls.count == 6 }
        calls[5].add("Buy bread")
        calls[5].done()
        await until { toaster.current?.message == "Added 2 tasks for today" }
        XCTAssertEqual(leading, ["Call mom", "Buy bread"])
    }

    func testWithNothingInTheListTheScreenStaysAndSaysWhy() async {
        speak.networkChanged(available: false)
        done(say("call mom", last: true))
        await until { calls.count == 1 }
        calls[0].refuse(APIError.offline)
        await until { speak.stage == .sky }
        XCTAssertEqual(speak.trouble, .offline)
        XCTAssertEqual(speak.screen?.step, .held)
        XCTAssertEqual(speak.screen?.message, "You’re offline. What you said is kept: try again when you’re back.")
        // Back on the network it goes on by itself.
        speak.networkChanged(available: true)
        XCTAssertEqual(speak.stage, .settling)
        await until { calls.count == 2 }
        XCTAssertEqual(calls[1].ask.words, "call mom")
        calls[1].add("Call mom")
        calls[1].done()
        await until { toaster.current?.message == "Added 1 task for today" }
    }

    func testWithTodaysTokensUsedUpTheListComesOnWithWhatThereIs() async {
        let it = say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.count == 1 }
        it.talk.say("and buy bread")
        await until { calls.count == 2 }
        calls[1].refuse(.limit)
        await until { speak.stage == .off }
        XCTAssertEqual(toaster.current?.message, "Added 1 task for today. \(VoiceCopy.limit)")
        XCTAssertEqual(leading, ["Call mom"])
    }

    func testWithTodaysTokensUsedUpBeforeAnythingIsThereTheScreenSaysSo() async {
        _ = say("call mom")
        await until { calls.count == 1 }
        calls[0].refuse(.limit)
        await until { speak.trouble == .limit }
        XCTAssertEqual(speak.stage, .sky)
        XCTAssertEqual(speak.screen?.step, .rest)
        XCTAssertFalse(speak.pending)
        speak.cancel()
        await until { speak.stage == .off }
        XCTAssertNil(toaster.current)
    }

    func testWhatCouldntBeSortedIsSaidWithTheRest() async {
        let it = say("call mom")
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.count == 1 }
        it.talk.say("something else", last: true)
        done(it)
        await until { calls.count == 2 }
        calls[1].error(.refused)
        await until { speak.stage == .off }
        XCTAssertEqual(toaster.current?.message, "Added 1 task for today. Part of what you said couldn’t be sorted.")
    }

    // MARK: Opened again, and leaving the app

    func testTheNextTalkBeginsWhileTheLastTasksAreStillComing() async {
        make { $0.mostEmpty = .milliseconds(20) }
        let first = say("call mom", last: true)
        done(first)
        await until { speak.stage == .off && calls.count == 1 }
        XCTAssertEqual(toaster.current?.message, "Sorting what you said…")
        let second = say("buy bread")
        XCTAssertFalse(second === first)
        await until { calls.count == 2 }
        XCTAssertEqual(speak.count, 0)
        calls[0].add("Call mom")
        calls[0].done()
        await until { titles == ["Call mom"] }
        XCTAssertEqual(speak.count, 0, "the screen counts what is said to it")
        XCTAssertEqual(speak.stage, .sky)
        calls[1].add("Buy bread")
        calls[1].done()
        await until { speak.count == 1 }
        done(second)
        await until { speak.stage == .off }
        XCTAssertEqual(leading, ["Buy bread"])
        XCTAssertEqual(toaster.current?.message, "Added 1 task for today", "its own message comes last, and stays")
        // Each talk has an Undo of its own.
        XCTAssertEqual(store.undoLast(), "Task removed")
        XCTAssertEqual(titles, ["Call mom"])
        XCTAssertEqual(store.undoLast(), "Task removed")
        XCTAssertTrue(titles.isEmpty)
    }

    func testTheAppGoingToTheBackgroundEndsListeningAsDoneWould() async {
        speak.open()
        let screen = speak.screen!
        await screen.start()
        await until("for the first words") { !screen.words.isEmpty }
        XCTAssertTrue(speak.movedToBackground())
        XCTAssertEqual(speak.stage, .settling)
        await until("for the phrase") { calls.count == 1 }
        XCTAssertTrue(calls[0].ask.last)
        XCTAssertTrue(speak.unfinished)
        calls[0].text("tomorrow")
        calls[0].done()
        await until { !speak.unfinished }
    }

    // MARK: The screen's own steps

    func testTheScreenListensAPhraseAtATimeAndTheWordsStay() async {
        speak.open()
        let screen = speak.screen!
        XCTAssertEqual(screen.step, .listen)
        await screen.start()
        await until("for the first phrase") { calls.count == 1 }
        XCTAssertEqual(calls[0].ask.guess, SimulatedVoice.phrases[0])
        XCTAssertEqual(screen.words.map(\.text).joined(separator: " "), SimulatedVoice.phrases[0])
        calls[0].text(SimulatedVoice.phrases[0])
        calls[0].add("Call the dentist about the crown", tomorrow)
        calls[0].done()
        await until("for the next phrase") { calls.count == 2 }
        XCTAssertEqual(screen.words.first?.text, "Tomorrow", "nothing said is taken away again")
        speak.open()
        XCTAssertEqual(speak.stage, .settling, "pressed again, it is done")
        XCTAssertEqual(screen.step, .listen, "it stays as it is while it goes")
        XCTAssertEqual(screen.stops, 1)
        calls[1].text(SimulatedVoice.phrases[1])
        calls[1].add("Buy oat milk", tomorrow)
        calls[1].done()
        await until { toaster.current?.message == "Added 2 tasks for tomorrow" }
    }

    func testDoneBeforeAnythingWasSaidSaysSoAndCanGoOn() async {
        speak.open()
        let screen = speak.screen!
        await screen.start()
        screen.done()
        await until { screen.problem != nil }
        XCTAssertEqual(speak.stage, .sky)
        XCTAssertEqual(screen.message, "Nothing was heard. Try again a little closer to the microphone.")
        XCTAssertEqual(screen.step, .idle)
        screen.listen()
        XCTAssertNil(screen.problem)
        XCTAssertEqual(screen.step, .listen)
        speak.cancel()
        await until { speak.stage == .off }
        XCTAssertTrue(calls.isEmpty)
    }

    func testWhatIsTypedGoesTheSameWay() async {
        speak.open(typing: true)
        let screen = speak.screen!
        XCTAssertEqual(screen.step, .type)
        screen.send()
        XCTAssertEqual(speak.stage, .sky, "an empty box is nothing to sort")
        speak.typed = " call mom \n"
        screen.send()
        XCTAssertEqual(speak.stage, .settling)
        await until { calls.count == 1 }
        XCTAssertNil(calls[0].audio)
        XCTAssertEqual(calls[0].ask.words, "call mom")
        XCTAssertTrue(calls[0].ask.last)
        calls[0].done()
        await until { speak.stage == .sky }
        XCTAssertEqual(screen.step, .type)
        XCTAssertEqual(screen.message, "No tasks in that. Say what you need to do, and when.")
        XCTAssertEqual(speak.typed, " call mom \n", "there to say another way")
        speak.typed = "call mom today"
        screen.send()
        await until { calls.count == 2 }
        calls[1].add("Call mom")
        calls[1].done()
        await until { speak.stage == .off }
        XCTAssertEqual(titles, ["Call mom"])
        XCTAssertEqual(speak.typed, "", "it is in the list now")
    }

    /// Nothing holds on to a talk or its screen once they are over and can't be taken back any more.
    func testItLetsGo() async {
        weak var screen: SpeakScreen?
        weak var it: Said?
        do {
            let said = say("call mom", last: true)
            it = said
            screen = speak.screen
            done(said)
        }
        await until { calls.count == 1 }
        calls[0].add("Call mom")
        calls[0].done()
        await until { speak.stage == .off }
        await until("for the screen to go") { screen == nil }
        XCTAssertNotNil(it, "its Undo is still there")
        speak.stop()
        toaster.dismiss()
        _ = store.undoLast()
        await until("for the talk to go") { it == nil }
    }
}
